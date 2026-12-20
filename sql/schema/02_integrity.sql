CREATE FUNCTION reject_reference_change() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE check_violation USING CONSTRAINT = TG_NAME,
        MESSAGE = 'Изменение учётного атрибута запрещено';
END;
$$;

CREATE TRIGGER currency_minor_units_fixed
BEFORE UPDATE OF minor_units ON currencies
FOR EACH ROW WHEN (OLD.minor_units IS DISTINCT FROM NEW.minor_units)
EXECUTE FUNCTION reject_reference_change();

CREATE TRIGGER category_kind_fixed
BEFORE UPDATE OF kind ON categories
FOR EACH ROW WHEN (OLD.kind IS DISTINCT FROM NEW.kind)
EXECUTE FUNCTION reject_reference_change();

CREATE TRIGGER account_currency_fixed
BEFORE UPDATE OF currency_code ON accounts
FOR EACH ROW WHEN (OLD.currency_code IS DISTINCT FROM NEW.currency_code)
EXECUTE FUNCTION reject_reference_change();

CREATE FUNCTION check_money_scale(value numeric, code char(3)) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    digits integer;
BEGIN
    SELECT minor_units INTO digits FROM currencies WHERE currency_code = code FOR SHARE;
    IF NOT FOUND THEN
        RAISE foreign_key_violation USING MESSAGE = 'Валюта отсутствует';
    END IF;
    IF value = 'NaN'::numeric OR value <> trunc(value, digits) THEN
        RAISE check_violation USING CONSTRAINT = 'money_scale',
            MESSAGE = 'Сумма не соответствует точности валюты';
    END IF;
END;
$$;

CREATE FUNCTION check_account() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM check_money_scale(NEW.opening_balance, NEW.currency_code);
    IF TG_OP = 'UPDATE' AND
        (OLD.opened_on, OLD.closed_on) IS DISTINCT FROM (NEW.opened_on, NEW.closed_on)
        AND EXISTS (
            SELECT FROM transactions
            WHERE user_id = OLD.user_id
                AND (account_id = OLD.account_id OR destination_account_id = OLD.account_id)
                AND (occurred_on < NEW.opened_on OR occurred_on >= NEW.closed_on)
        )
    THEN
        RAISE check_violation USING CONSTRAINT = 'account_history_dates',
            MESSAGE = 'История содержит операции за пределами нового периода счёта';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER account_rules
BEFORE INSERT OR UPDATE OF opening_balance, opened_on, closed_on ON accounts
FOR EACH ROW EXECUTE FUNCTION check_account();

CREATE FUNCTION check_category(owner_id bigint, item_id bigint, expected category_kind)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    actual category_kind;
BEGIN
    SELECT kind INTO actual FROM categories WHERE user_id = owner_id AND category_id = item_id FOR SHARE;
    IF item_id IS NULL THEN
        RETURN;
    END IF;
    IF NOT FOUND THEN
        RAISE foreign_key_violation USING MESSAGE = 'Категория владельца отсутствует';
    END IF;
    IF actual <> expected THEN
        RAISE check_violation USING CONSTRAINT = 'category_matches_kind',
            MESSAGE = 'Вид категории не соответствует назначению записи';
    END IF;
END;
$$;

CREATE FUNCTION check_transaction() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    account_row accounts%ROWTYPE;
    source_currency char(3);
    destination_currency char(3);
BEGIN
    -- Запись новой версии счёта сериализует проверку с изменением его дат.
    FOR account_row IN
        SELECT * FROM accounts
        WHERE user_id = NEW.user_id AND account_id IN (NEW.account_id, NEW.destination_account_id)
        ORDER BY account_id FOR NO KEY UPDATE
    LOOP
        UPDATE accounts SET name = name
        WHERE user_id = account_row.user_id AND account_id = account_row.account_id;

        IF NEW.occurred_on < account_row.opened_on OR NEW.occurred_on >= account_row.closed_on THEN
            RAISE check_violation USING CONSTRAINT = 'transaction_account_dates',
                MESSAGE = 'Операция находится за пределами периода счёта';
        END IF;
        IF account_row.account_id = NEW.account_id THEN
            source_currency := account_row.currency_code;
            PERFORM check_money_scale(NEW.amount, source_currency);
        ELSE
            destination_currency := account_row.currency_code;
            PERFORM check_money_scale(NEW.destination_amount, destination_currency);
        END IF;
    END LOOP;

    IF (NEW.account_id IS NOT NULL AND source_currency IS NULL)
        OR (NEW.destination_account_id IS NOT NULL AND NEW.destination_account_id <> NEW.account_id
            AND destination_currency IS NULL) THEN
        RAISE foreign_key_violation USING MESSAGE = 'Счёт владельца отсутствует';
    END IF;
    IF NEW.kind = 'transfer' AND source_currency = destination_currency
        AND NEW.amount <> NEW.destination_amount THEN
        RAISE check_violation USING CONSTRAINT = 'transfer_equal_amounts',
            MESSAGE = 'Суммы одновалютного перевода должны совпадать';
    END IF;
    IF NEW.kind IN ('income', 'expense') THEN
        PERFORM check_category(NEW.user_id, NEW.category_id, NEW.kind::text::category_kind);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER transaction_rules
BEFORE INSERT OR UPDATE OF user_id, kind, occurred_on, account_id, destination_account_id,
    category_id, amount, destination_amount ON transactions
FOR EACH ROW EXECUTE FUNCTION check_transaction();

CREATE FUNCTION check_budget() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM check_category(NEW.user_id, NEW.category_id, 'expense');
    PERFORM check_money_scale(NEW.limit_amount, NEW.currency_code);
    RETURN NEW;
END;
$$;

CREATE TRIGGER budget_rules
BEFORE INSERT OR UPDATE OF user_id, category_id, currency_code, limit_amount ON budgets
FOR EACH ROW EXECUTE FUNCTION check_budget();

CREATE FUNCTION check_goal() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    code char(3);
BEGIN
    SELECT currency_code INTO code FROM accounts
    WHERE user_id = NEW.user_id AND account_id = NEW.account_id FOR SHARE;
    PERFORM check_money_scale(NEW.target_amount, code);
    RETURN NEW;
END;
$$;

CREATE TRIGGER goal_rules
BEFORE INSERT OR UPDATE OF user_id, account_id, target_amount ON financial_goals
FOR EACH ROW EXECUTE FUNCTION check_goal();

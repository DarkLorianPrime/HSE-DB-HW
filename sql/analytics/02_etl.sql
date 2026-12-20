\set ON_ERROR_STOP on

BEGIN ISOLATION LEVEL REPEATABLE READ;
-- До первого чтения фиксируем порядок загрузок. Обычные SELECT могут идти параллельно.
LOCK TABLE analytics.fact_transactions IN SHARE ROW EXCLUSIVE MODE;

CREATE OR REPLACE PROCEDURE analytics.reload_warehouse()
LANGUAGE plpgsql AS $$
DECLARE
    loaded bigint;
    expected bigint;
BEGIN
    IF current_setting('transaction_isolation') NOT IN ('repeatable read', 'serializable')
        OR NOT EXISTS (
            SELECT FROM pg_catalog.pg_locks
            WHERE pid = pg_backend_pid() AND relation = 'analytics.fact_transactions'::regclass
                AND mode = 'ShareRowExclusiveLock' AND granted
        )
    THEN
        RAISE EXCEPTION 'Запустите ETL в REPEATABLE READ с блокировкой таблицы фактов до первого чтения';
    END IF;

    -- DELETE сохраняет старую версию набора для читателей со старым снимком.
    DELETE FROM analytics.fact_transactions;
    DELETE FROM analytics.dim_date;
    DELETE FROM analytics.dim_user;
    DELETE FROM analytics.dim_account;
    DELETE FROM analytics.dim_category;
    DELETE FROM analytics.dim_merchant;
    DELETE FROM analytics.dim_currency;

    INSERT INTO analytics.dim_date
    SELECT d, extract(year FROM d), extract(quarter FROM d), extract(month FROM d),
        extract(isodow FROM d), d - (extract(day FROM d)::integer - 1),
        make_date(extract(year FROM d)::integer, 3 * (extract(quarter FROM d)::integer - 1) + 1, 1)
    FROM (SELECT DISTINCT occurred_on AS d FROM public.transactions) AS dates;

    INSERT INTO analytics.dim_user (user_id, display_name)
    SELECT user_id, display_name FROM public.users;

    INSERT INTO analytics.dim_account
    SELECT a.user_id, a.account_id, a.name, b.name, k.name, a.currency_code, a.opened_on, a.closed_on
    FROM public.accounts AS a
    INNER JOIN public.account_types AS k USING (account_type_code)
    LEFT JOIN public.banks AS b USING (bank_id);

    INSERT INTO analytics.dim_category
    SELECT user_id, category_id, name, kind::text FROM public.categories;

    INSERT INTO analytics.dim_merchant
    SELECT user_id, merchant_id, name FROM public.merchants;

    INSERT INTO analytics.dim_currency
    SELECT currency_code, name, minor_units FROM public.currencies;

    WITH movements AS (
        SELECT user_id, transaction_id, occurred_on, account_id, category_id, merchant_id,
            CASE WHEN kind = 'transfer' THEN 'transfer_out' ELSE kind::text END AS movement_kind,
            CASE WHEN kind = 'income' THEN amount ELSE -amount END AS signed_amount
        FROM public.transactions

        UNION ALL

        SELECT user_id, transaction_id, occurred_on, destination_account_id, NULL, NULL,
            'transfer_in', destination_amount
        FROM public.transactions
        WHERE kind = 'transfer'
    )
    INSERT INTO analytics.fact_transactions (user_id, source_transaction_id, movement_kind,
        movement_date, account_id, category_id, merchant_id, currency_code, signed_amount)
    SELECT m.user_id, m.transaction_id, m.movement_kind::analytics.movement_kind,
        m.occurred_on, m.account_id, m.category_id, m.merchant_id, a.currency_code, m.signed_amount
    FROM movements AS m
    INNER JOIN analytics.dim_account AS a USING (user_id, account_id);

    GET DIAGNOSTICS loaded = ROW_COUNT;
    SELECT count(*) + count(*) FILTER (WHERE kind = 'transfer') INTO expected FROM public.transactions;
    IF loaded <> expected THEN
        RAISE EXCEPTION 'Число фактов: получено %, ожидалось %', loaded, expected;
    END IF;
END;
$$;

CALL analytics.reload_warehouse();
COMMIT;

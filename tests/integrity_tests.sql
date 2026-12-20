BEGIN;

CREATE TEMP TABLE test_session (id integer);

CREATE FUNCTION pg_temp.expect_error(statement text, expected_state text, expected_constraint text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    actual_state text;
    actual_constraint text;
BEGIN
    BEGIN
        EXECUTE statement;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE, actual_constraint = CONSTRAINT_NAME;
        IF actual_state = expected_state
            AND (expected_constraint IS NULL OR actual_constraint = expected_constraint) THEN
            RETURN;
        END IF;
        RAISE;
    END;
    RAISE EXCEPTION 'Ожидалось нарушение % (%): %', expected_state, expected_constraint, statement;
END;
$$;

DO $$
DECLARE
    anna bigint;
    lev bigint;
BEGIN
    SELECT user_id INTO STRICT anna FROM users WHERE email = 'anna@example.test';
    SELECT user_id INTO STRICT lev FROM users WHERE email = 'lev@example.test';

    IF EXISTS (
        SELECT FROM (VALUES (anna, -1, 1650), (anna, -2, 500), (anna, -3, 20), (lev, -1, 500))
            AS expected (user_id, account_id, balance)
        LEFT JOIN current_account_balances AS actual USING (user_id, account_id)
        WHERE actual.current_balance IS DISTINCT FROM expected.balance
    ) THEN
        RAISE EXCEPTION 'Демонстрационные остатки отличаются от ожидаемых';
    END IF;

    INSERT INTO budgets (user_id, budget_id, category_id, currency_code, starts_on, ends_on, limit_amount)
    VALUES (anna, -100, -2, 'RUB', '2025-02-01', '2025-03-01', 200);

    INSERT INTO transactions (user_id, transaction_id, kind, occurred_on, account_id, category_id, amount)
    VALUES (anna, -100, 'income', CURRENT_DATE + 1, -1, -1, 100);
    IF (SELECT current_balance FROM current_account_balances WHERE user_id = anna AND account_id = -1)
        IS DISTINCT FROM 1650 THEN
        RAISE EXCEPTION 'Будущая операция попала в текущий остаток';
    END IF;
    UPDATE transactions SET occurred_on = CURRENT_DATE
    WHERE user_id = anna AND transaction_id = -100;
    IF (SELECT current_balance FROM current_account_balances WHERE user_id = anna AND account_id = -1)
        IS DISTINCT FROM 1750 THEN
        RAISE EXCEPTION 'Сегодняшняя операция не попала в текущий остаток';
    END IF;

    UPDATE transactions SET amount = 901 WHERE user_id = anna AND transaction_id = -4;

    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET amount = 0 WHERE user_id = %s AND transaction_id = -2', anna),
        '23514', 'transaction_amount_positive');
    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET kind = ''expense'' WHERE user_id = %s AND transaction_id = -3', anna),
        '23514', 'transaction_shape');
    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET destination_account_id = account_id WHERE user_id = %s AND transaction_id = -3', anna),
        '23514', 'transfer_distinct_accounts');
    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET category_id = -1 WHERE user_id = %s AND transaction_id = -2', anna),
        '23514', 'category_matches_kind');
    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET destination_amount = 299 WHERE user_id = %s AND transaction_id = -3', anna),
        '23514', 'transfer_equal_amounts');
    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET amount = 1.001 WHERE user_id = %s AND transaction_id = -2', anna),
        '23514', 'money_scale');
    PERFORM pg_temp.expect_error(format(
        'UPDATE transactions SET occurred_on = ''2024-12-31'' WHERE user_id = %s AND transaction_id = -2', anna),
        '23514', 'transaction_account_dates');
    PERFORM pg_temp.expect_error(format(
        'INSERT INTO transactions (user_id, transaction_id, kind, occurred_on, account_id, category_id, amount)
         VALUES (%s, -102, ''expense'', ''2025-01-03'', -3, -1, 10)', lev),
        '23503');
    PERFORM pg_temp.expect_error(format(
        'INSERT INTO transactions (user_id, transaction_id, kind, occurred_on, account_id, category_id, merchant_id, amount)
         VALUES (%s, -101, ''expense'', ''2025-01-03'', -1, -1, -1, 10)', lev),
        '23503', 'transactions_user_id_merchant_id_fkey');

    PERFORM pg_temp.expect_error(format(
        'UPDATE budgets SET category_id = -1 WHERE user_id = %s AND budget_id = -1', anna),
        '23514', 'category_matches_kind');
    PERFORM pg_temp.expect_error(format(
        'UPDATE budgets SET ends_on = starts_on WHERE user_id = %s AND budget_id = -1', anna),
        '23514', 'budget_period');
    PERFORM pg_temp.expect_error(format(
        'UPDATE budgets SET ends_on = ''2025-02-02'' WHERE user_id = %s AND budget_id = -1', anna),
        '23P01', 'budget_no_overlap');
    PERFORM pg_temp.expect_error(format(
        'UPDATE financial_goals SET target_amount = 0 WHERE user_id = %s', anna),
        '23514', 'goal_target_positive');
    PERFORM pg_temp.expect_error(format(
        'UPDATE financial_goals SET target_amount = ''NaN'' WHERE user_id = %s', anna),
        '23514', 'money_scale');

    PERFORM pg_temp.expect_error(format(
        'UPDATE categories SET kind = ''income'' WHERE user_id = %s AND category_id = -2', anna),
        '23514', 'category_kind_fixed');
    PERFORM pg_temp.expect_error(format(
        'UPDATE accounts SET currency_code = ''JPY'' WHERE user_id = %s AND account_id = -1', anna),
        '23514', 'account_currency_fixed');
    PERFORM pg_temp.expect_error(
        'UPDATE currencies SET minor_units = 0 WHERE currency_code = ''RUB''',
        '23514', 'currency_minor_units_fixed');
    PERFORM pg_temp.expect_error(format(
        'UPDATE accounts SET closed_on = ''2025-01-04'' WHERE user_id = %s AND account_id = -2', anna),
        '23514', 'account_history_dates');
    PERFORM pg_temp.expect_error(format(
        'DELETE FROM categories WHERE user_id = %s AND category_id = -1', anna),
        '23503', 'transactions_user_id_category_id_fkey');

    UPDATE accounts SET closed_on = '2025-01-05' WHERE user_id = anna AND account_id = -2;
    RAISE NOTICE 'Пройдены 19 отрицательных сценариев, проверки допустимых изменений и остатков';
END;
$$;

ROLLBACK;

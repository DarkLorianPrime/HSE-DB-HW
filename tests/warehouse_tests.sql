\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL REPEATABLE READ;
LOCK TABLE analytics.fact_transactions IN SHARE ROW EXCLUSIVE MODE;

CREATE TEMP TABLE warehouse_before_repeat AS TABLE analytics.fact_transactions;

CREATE FUNCTION pg_temp.assert_warehouse_matches() RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    expected_count bigint;
BEGIN
    SELECT count(*) + count(*) FILTER (WHERE kind = 'transfer') INTO expected_count
    FROM public.transactions;
    IF (SELECT count(*) FROM analytics.fact_transactions) <> expected_count
        OR EXISTS (
            SELECT FROM analytics.fact_transactions
            GROUP BY user_id, source_transaction_id, movement_kind HAVING count(*) > 1
        )
    THEN
        RAISE EXCEPTION 'Число или ключи фактов не соответствуют исходным операциям';
    END IF;

    IF EXISTS (
        WITH oltp AS (
            SELECT t.user_id, t.occurred_on, a.currency_code,
                sum(CASE WHEN t.kind = 'income' THEN t.amount ELSE 0 END) AS income,
                sum(CASE WHEN t.kind = 'expense' THEN t.amount ELSE 0 END) AS expense
            FROM public.transactions AS t
            INNER JOIN public.accounts AS a USING (user_id, account_id)
            WHERE t.kind IN ('income', 'expense')
            GROUP BY t.user_id, t.occurred_on, a.currency_code
        ), olap AS (
            SELECT user_id, movement_date, currency_code,
                sum(income_amount) AS income, sum(expense_amount) AS expense
            FROM analytics.transaction_measures
            WHERE movement_kind IN ('income', 'expense')
            GROUP BY user_id, movement_date, currency_code
        )
        (TABLE oltp EXCEPT ALL TABLE olap)
        UNION ALL (TABLE olap EXCEPT ALL TABLE oltp)
    ) THEN
        RAISE EXCEPTION 'Доходы или расходы OLTP и OLAP различаются';
    END IF;

    IF EXISTS (
        WITH totals AS (
            SELECT user_id, account_id,
                sum(amount) FILTER (WHERE kind = 'income') AS income,
                sum(amount) FILTER (WHERE kind IN ('expense', 'transfer')) AS outgoing
            FROM public.transactions
            GROUP BY user_id, account_id
        ), received AS (
            SELECT user_id, destination_account_id AS account_id, sum(destination_amount) AS incoming
            FROM public.transactions
            WHERE kind = 'transfer'
            GROUP BY user_id, destination_account_id
        ), oltp AS (
            SELECT a.user_id, a.account_id, a.currency_code,
                coalesce(t.income, 0) + coalesce(r.incoming, 0) AS inflow,
                coalesce(t.outgoing, 0) AS outflow
            FROM public.accounts AS a
            LEFT JOIN totals AS t USING (user_id, account_id)
            LEFT JOIN received AS r USING (user_id, account_id)
        ), olap AS (
            SELECT a.user_id, a.account_id, a.currency_code,
                coalesce(sum(f.signed_amount) FILTER (WHERE f.signed_amount > 0), 0) AS inflow,
                coalesce(-sum(f.signed_amount) FILTER (WHERE f.signed_amount < 0), 0) AS outflow
            FROM analytics.dim_account AS a
            LEFT JOIN analytics.fact_transactions AS f USING (user_id, account_id, currency_code)
            GROUP BY a.user_id, a.account_id, a.currency_code
        )
        (TABLE oltp EXCEPT ALL TABLE olap)
        UNION ALL (TABLE olap EXCEPT ALL TABLE oltp)
    ) THEN
        RAISE EXCEPTION 'Движения по счетам OLTP и OLAP различаются';
    END IF;

    IF EXISTS (
        SELECT FROM analytics.transaction_measures
        WHERE movement_kind IN ('transfer_out', 'transfer_in')
            AND (income_amount <> 0 OR expense_amount <> 0 OR category_id IS NOT NULL OR merchant_id IS NOT NULL)
    ) THEN
        RAISE EXCEPTION 'Перевод попал в доходы или расходы либо получил неприменимое измерение';
    END IF;
END;
$$;

SELECT pg_temp.assert_warehouse_matches();
CALL analytics.reload_warehouse();
SELECT pg_temp.assert_warehouse_matches();

DO $$
BEGIN
    IF EXISTS (
        (TABLE warehouse_before_repeat EXCEPT ALL TABLE analytics.fact_transactions)
        UNION ALL (TABLE analytics.fact_transactions EXCEPT ALL TABLE warehouse_before_repeat)
    ) THEN
        RAISE EXCEPTION 'Повторная загрузка изменила содержимое фактов';
    END IF;
END;
$$;

INSERT INTO public.users (user_id, email, display_name) OVERRIDING SYSTEM VALUE
VALUES (-900000001, 'warehouse-test@example.test', 'Учебный тест');

INSERT INTO public.accounts (user_id, account_id, account_type_code, currency_code, name, opened_on)
VALUES (-900000001, -1, 'checking', 'RUB', 'Основной тест', '2025-01-01'),
       (-900000001, -2, 'checking', 'RUB', 'Резерв тест', '2025-01-01'),
       (-900000001, -3, 'checking', 'USD', 'Валютный тест', '2025-01-01');

INSERT INTO public.categories (user_id, category_id, kind, name) VALUES
    (-900000001, -1, 'income', 'Выплата тест'), (-900000001, -2, 'expense', 'Продукты тест');
INSERT INTO public.merchants (user_id, merchant_id, name)
VALUES (-900000001, -1, 'Магазин тест');

INSERT INTO public.transactions (user_id, transaction_id, kind, occurred_on, account_id,
    destination_account_id, category_id, merchant_id, amount, destination_amount)
VALUES
    (-900000001, -1, 'income',   '2025-02-01', -1, NULL, -1, NULL, 100, NULL),
    (-900000001, -2, 'expense',  '2025-02-02', -1, NULL, -2, -1,    30, NULL),
    (-900000001, -3, 'transfer', '2025-02-03', -1, -2, NULL, NULL,  20, 20),
    (-900000001, -4, 'transfer', '2025-02-04', -1, -3, NULL, NULL,  45, 0.50),
    (-900000001, -5, 'expense',  '2025-02-05', -3, NULL, -2, NULL, 0.25, NULL);

CALL analytics.reload_warehouse();
SELECT pg_temp.assert_warehouse_matches();

DO $$
BEGIN
    IF EXISTS (
        WITH expected (source_transaction_id, movement_kind, account_id, currency_code,
            signed_amount, income_amount, expense_amount, category_id, merchant_id) AS (
            VALUES (-1, 'income',       -1, 'RUB', 100,   100, 0,    -1, NULL),
                   (-2, 'expense',      -1, 'RUB', -30,     0, 30,   -2, -1),
                   (-3, 'transfer_out', -1, 'RUB', -20,     0, 0,    NULL, NULL),
                   (-3, 'transfer_in',  -2, 'RUB', 20,      0, 0,    NULL, NULL),
                   (-4, 'transfer_out', -1, 'RUB', -45,     0, 0,    NULL, NULL),
                   (-4, 'transfer_in',  -3, 'USD', 0.50,    0, 0,    NULL, NULL),
                   (-5, 'expense',      -3, 'USD', -0.25,   0, 0.25, -2, NULL)
        ), actual AS (
            SELECT source_transaction_id, movement_kind::text, account_id, currency_code::text,
                signed_amount, income_amount, expense_amount, category_id, merchant_id
            FROM analytics.transaction_measures
            WHERE user_id = -900000001
        )
        (TABLE expected EXCEPT ALL TABLE actual)
        UNION ALL (TABLE actual EXCEPT ALL TABLE expected)
    ) OR NOT EXISTS (
        SELECT FROM analytics.dim_account
        WHERE user_id = -900000001 AND account_id = -1 AND bank_name IS NULL
    ) THEN
        RAISE EXCEPTION 'Факты тестового примера отличаются по стороне, сумме, валюте или измерению';
    END IF;
END;
$$;

UPDATE public.transactions SET occurred_on = '2025-02-12', amount = 35
WHERE user_id = -900000001 AND transaction_id = -2;
DELETE FROM public.transactions WHERE user_id = -900000001 AND transaction_id = -3;

UPDATE public.accounts SET name = 'Текущий тест'
WHERE user_id = -900000001 AND account_id = -1;
UPDATE public.categories SET name = 'Супермаркет тест'
WHERE user_id = -900000001 AND category_id = -2;
UPDATE public.merchants SET name = 'Контрагент тест'
WHERE user_id = -900000001 AND merchant_id = -1;

CALL analytics.reload_warehouse();
SELECT pg_temp.assert_warehouse_matches();

DO $$
BEGIN
    IF EXISTS (
        SELECT FROM analytics.fact_transactions WHERE user_id = -900000001 AND source_transaction_id = -3
    ) OR NOT EXISTS (
        SELECT FROM analytics.fact_transactions AS f
        INNER JOIN analytics.dim_category AS c USING (user_id, category_id)
        INNER JOIN analytics.dim_merchant AS m USING (user_id, merchant_id)
        INNER JOIN analytics.dim_account AS a USING (user_id, account_id, currency_code)
        WHERE f.user_id = -900000001 AND f.source_transaction_id = -2
            AND f.signed_amount = -35 AND f.movement_date = DATE '2025-02-12'
            AND a.account_name = 'Текущий тест' AND c.category_name = 'Супермаркет тест'
            AND m.merchant_name = 'Контрагент тест'
    ) THEN
        RAISE EXCEPTION 'Изменения SCD Type 1 или удалённая операция обработаны неверно';
    END IF;
    RAISE NOTICE 'Проверки ETL пройдены: повторная загрузка, переводы, агрегаты, изменения и удаления';
END;
$$;

ROLLBACK;

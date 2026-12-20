\set ON_ERROR_STOP on

\if :{?scale}
\else
    \set scale small
\endif

SELECT :'scale' IN ('small', 'medium', 'large')
    AND current_database() = 'vixenfinances_analytics_' || :'scale' AS allowed,
    CASE :'scale' WHEN 'small' THEN 10000 WHEN 'medium' THEN 100000 ELSE 1000000 END AS operation_count,
    CASE :'scale' WHEN 'small' THEN 100 WHEN 'medium' THEN 400 ELSE 1000 END AS user_count
\gset

\if :allowed
\else
    DO $$ BEGIN
        RAISE EXCEPTION 'Укажите scale=small, medium или large и соответствующую базу vixenfinances_analytics_<scale>';
    END $$;
\endif

BEGIN;

-- Два запуска в одной базе не должны одновременно заполнять один набор.
SELECT pg_advisory_xact_lock(313, 1);
DO $$
BEGIN
    IF EXISTS (SELECT FROM users WHERE email !~ '^synthetic-[1-9][0-9]*@example\.test$') THEN
        RAISE EXCEPTION 'База содержит пользователей вне синтетического набора';
    END IF;
END;
$$;

INSERT INTO currencies (currency_code, name, minor_units) VALUES
    ('RUB', 'Рубль', 2), ('USD', 'Доллар США', 2)
ON CONFLICT (currency_code) DO NOTHING;

INSERT INTO account_types (account_type_code, name) VALUES
    ('checking', 'Текущий'), ('cash', 'Наличные'), ('savings', 'Накопительный')
ON CONFLICT (account_type_code) DO NOTHING;

INSERT INTO banks (bank_id, name) OVERRIDING SYSTEM VALUE VALUES
    (-1, 'Учебный банк Север'), (-2, 'Учебный банк Восток')
ON CONFLICT (bank_id) DO NOTHING;

INSERT INTO users (user_id, email, display_name) OVERRIDING SYSTEM VALUE
SELECT -i, format('synthetic-%s@example.test', i), format('Учебный пользователь %s', i)
FROM generate_series(1, :user_count) AS s(i)
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO accounts (user_id, account_id, account_type_code, bank_id, currency_code, name,
    opening_balance, opened_on)
SELECT -i, a.id, a.type, a.bank_id, a.currency, a.name, a.opening_balance, DATE '2025-01-01'
FROM generate_series(1, :user_count) AS s(i)
CROSS JOIN (VALUES
    (-1, 'checking', -1, 'RUB', 'Основной', 15000),
    (-2, 'cash', NULL, 'RUB', 'Наличные', 500),
    (-3, 'checking', -2, 'USD', 'Валютный', 100),
    (-4, 'savings', -1, 'RUB', 'Резерв', 3000)
) AS a(id, type, bank_id, currency, name, opening_balance)
ON CONFLICT (user_id, account_id) DO NOTHING;

INSERT INTO categories (user_id, category_id, kind, name)
SELECT -i, c.id, c.kind::category_kind, c.name
FROM generate_series(1, :user_count) AS s(i)
CROSS JOIN (VALUES
    (-1, 'income', 'Зарплата'), (-2, 'income', 'Подработка'),
    (-3, 'expense', 'Продукты'), (-4, 'expense', 'Транспорт'),
    (-5, 'expense', 'Досуг'), (-6, 'expense', 'Обучение')
) AS c(id, kind, name)
ON CONFLICT (user_id, category_id) DO NOTHING;

INSERT INTO merchants (user_id, merchant_id, name)
SELECT -i, m.id, m.name
FROM generate_series(1, :user_count) AS s(i)
CROSS JOIN (VALUES (-1, 'Учебный магазин'), (-2, 'Учебный перевозчик'), (-3, 'Учебный кинотеатр')) AS m(id, name)
ON CONFLICT (user_id, merchant_id) DO NOTHING;

INSERT INTO budgets (user_id, budget_id, category_id, currency_code, starts_on, ends_on, limit_amount)
SELECT -i, -(3 * m + b.id), b.category, b.currency,
    (DATE '2025-01-01' + make_interval(months => m))::date,
    (DATE '2025-01-01' + make_interval(months => m + 1))::date,
    CASE WHEN i = 1 AND m = 0 AND b.id = 1 THEN 0.01 ELSE b.limit_amount END
FROM generate_series(1, :user_count) AS s(i)
CROSS JOIN generate_series(0, 11) AS months(m)
CROSS JOIN (VALUES
    (1, -3, 'RUB', 14000), (2, -4, 'RUB', 3500), (3, -6, 'USD', 50)
) AS b(id, category, currency, limit_amount)
ON CONFLICT (user_id, budget_id) DO NOTHING;

INSERT INTO financial_goals (user_id, account_id, name, target_amount, target_on)
SELECT -i, -4, 'Резерв', 30000 + (i % 20) * 1000, DATE '2026-06-01'
FROM generate_series(1, :user_count) AS s(i)
ON CONFLICT (user_id, account_id) DO NOTHING;

WITH draws AS (
    SELECT n, (hashint8extended(n, 31) & 2147483647) AS activity,
        (hashint8extended(n, 37) & 2147483647) AS timing,
        (hashint8extended(n, 41) & 2147483647) AS choice,
        (hashint8extended(n, 43) & 2147483647) AS details,
        (hashint8extended(n, 47) & 2147483647) AS money
    FROM generate_series(1::bigint, :operation_count) AS s(n)
    WHERE n > 12 * :user_count
), profiles AS (
    SELECT n,
        CASE WHEN n = 12 * :user_count + 1 THEN -1
             WHEN activity % 5 = 0 THEN -(1 + choice % :user_count)
             ELSE -(1 + choice % (:user_count / 4)) END AS user_id,
        CASE WHEN n = 12 * :user_count + 1 THEN DATE '2025-01-03'
             ELSE DATE '2025-01-01' + (timing % 365)::integer END AS occurred_on,
        CASE WHEN n = 12 * :user_count + 1 THEN 'expense'
             WHEN choice / 100 % 100 < 8 THEN 'transfer'
             WHEN choice / 100 % 100 < 13 THEN 'income'
             ELSE 'expense' END::transaction_kind AS kind,
        CASE WHEN n = 12 * :user_count + 1 OR details % 100 < 60 THEN -3
             WHEN details % 100 < 87 THEN -4 ELSE -5 END AS expense_category,
        CASE WHEN n = 12 * :user_count + 1 THEN -1
             WHEN details / 100 % 20 = 0 THEN -3
             WHEN details / 100 % 20 < 4 THEN -2 ELSE -1 END AS expense_account,
        CASE WHEN details % 10 < 3 THEN -3
             WHEN details % 10 < 5 THEN -2 ELSE -4 END AS transfer_destination,
        details / 2000 % 5 = 0 AS anonymous_merchant,
        (300 + money % 1200)::numeric + (money / 1200 % 100)::numeric / 100 AS rub_amount
    FROM draws
), generated AS (
    SELECT -(i::bigint) AS user_id, -(12 * (i - 1) + m + 1)::bigint AS transaction_id,
        'income'::transaction_kind AS kind,
        (DATE '2025-01-01' + make_interval(months => m) + interval '4 days')::date AS occurred_on,
        -1 AS account_id, NULL::integer AS destination_account_id,
        -1 AS category_id, NULL::integer AS merchant_id,
        (45000 + (i % 50) * 800)::numeric AS amount, NULL::numeric AS destination_amount
    FROM generate_series(1, :user_count) AS s(i)
    CROSS JOIN generate_series(0, 11) AS months(m)

    UNION ALL

    SELECT user_id, -n, kind, occurred_on,
        CASE WHEN kind = 'expense' THEN expense_account ELSE -1 END,
        CASE WHEN kind = 'transfer' THEN transfer_destination END,
        CASE WHEN kind = 'income' THEN -2 WHEN kind = 'expense' THEN expense_category END,
        CASE WHEN kind = 'expense' AND NOT anonymous_merchant THEN expense_category + 2 END,
        CASE WHEN kind = 'expense' AND expense_account = -3 THEN round(rub_amount / 90, 2)
             WHEN kind = 'income' THEN rub_amount * 3 ELSE rub_amount END,
        CASE WHEN kind = 'transfer' THEN
            CASE WHEN transfer_destination = -3 THEN round(rub_amount / 90, 2) ELSE rub_amount END
        END
    FROM profiles
)
INSERT INTO transactions (user_id, transaction_id, kind, occurred_on, account_id,
    destination_account_id, category_id, merchant_id, amount, destination_amount)
SELECT g.*
FROM generated AS g
WHERE NOT EXISTS (
    SELECT FROM transactions AS existing
    WHERE (existing.user_id, existing.transaction_id) = (g.user_id, g.transaction_id)
);

SELECT count(*) = :operation_count AS expected_count FROM transactions
\gset
\if :expected_count
\else
    DO $$ BEGIN RAISE EXCEPTION 'Число операций не соответствует выбранному масштабу'; END $$;
\endif

COMMIT;

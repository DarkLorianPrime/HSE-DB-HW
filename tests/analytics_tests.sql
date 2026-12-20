\set ON_ERROR_STOP on
BEGIN;

DO $$
DECLARE
    anna bigint;
    lev bigint;
BEGIN
    SELECT user_id INTO STRICT anna FROM users WHERE email = 'anna@example.test';

    SELECT user_id INTO STRICT lev FROM users WHERE email = 'lev@example.test';

    INSERT INTO categories (user_id, category_id, kind, name) VALUES
        (anna, -101, 'expense', 'Книги'), (anna, -102, 'expense', 'Транспорт');

    -- Две новые категории делят второе место в RUB; расход в USD имеет свой рейтинг.
    INSERT INTO transactions (user_id, transaction_id, kind, occurred_on, account_id,
        category_id, amount) VALUES
        (anna, -104, 'expense', '2025-01-06', -3, -2, 30),
        (anna, -103, 'expense', '2025-03-01', -1, -2, 20),
        (anna, -102, 'expense', '2025-03-01', -1, -102, 50),
        (anna, -101, 'expense', '2025-03-01', -1, -101, 50),
        (lev, -101, 'expense', '2025-01-06', -1, -1, 25);

    UPDATE budgets SET limit_amount = 100 WHERE user_id = anna AND budget_id = -1;
    INSERT INTO budgets (user_id, budget_id, category_id, currency_code, starts_on, ends_on, limit_amount)
    VALUES
        (anna, -101, -2, 'RUB', '2025-02-01', '2025-03-01', 80),
        (anna, -102, -2, 'USD', '2025-01-01', '2025-02-01', 50);
END;
$$;

-- Запускается из корня проекта. Сохраняем результаты исходных запросов.

SET LOCAL vixen.ranking_from = '2025-01-01';
SET LOCAL vixen.ranking_to = '2025-04-01';
SET LOCAL vixen.ranking_user = '';

\set query `cat sql/queries/01_budget_analysis.sql`
SELECT 'CREATE TEMP TABLE tested_budgets AS ' || :'query' \gexec

\set query `cat sql/queries/02_transaction_details.sql`
SELECT 'CREATE TEMP TABLE tested_details AS ' || :'query' \gexec

\set query `cat sql/queries/03_monthly_expense_dynamics.sql`
SELECT 'CREATE TEMP TABLE tested_months AS ' || :'query' \gexec

\set query `cat sql/queries/04_running_balance.sql`
SELECT 'CREATE TEMP TABLE tested_balances AS ' || :'query' \gexec

\set query `cat sql/queries/05_financial_goals.sql`
SELECT 'CREATE TEMP TABLE tested_goals AS ' || :'query' \gexec

\set query `cat sql/queries/06_category_ranking.sql`
SELECT 'CREATE TEMP TABLE tested_ranking AS ' || :'query' \gexec
SELECT set_config('vixen.ranking_user', user_id::text, true)
FROM users WHERE email = 'anna@example.test';
SET LOCAL vixen.ranking_to = '2025-03-01';
SELECT 'CREATE TEMP TABLE tested_filtered_ranking AS ' || :'query' \gexec

DO $$
DECLARE
    anna bigint;
    lev bigint;
BEGIN
    SELECT user_id INTO STRICT anna FROM users WHERE email = 'anna@example.test';
    SELECT user_id INTO STRICT lev FROM users WHERE email = 'lev@example.test';

    IF EXISTS (
        SELECT budget_id, spent, remaining, usage_pct, status
        FROM (VALUES (-1, 150, -50, 150, 'превышен'), (-101, 0, 80, 0, 'без расходов'),
                     (-102, 30, 20, 60, 'в пределах лимита')) AS e(budget_id, spent, remaining, usage_pct, status)
        EXCEPT
        SELECT budget_id, spent, remaining, usage_pct, status FROM tested_budgets WHERE user_id = anna
    ) THEN
        RAISE EXCEPTION 'Неверный бюджет: пустой период, превышение, границы или разделение валют';
    END IF;

    IF (SELECT count(*) FROM tested_details) <> (SELECT count(*) FROM transactions)
        OR NOT EXISTS (SELECT FROM tested_details WHERE user_id = anna AND transaction_id = -4
            AND category IS NULL AND merchant IS NULL AND destination_currency_code = 'USD'
            AND destination_amount = 10)
        OR NOT EXISTS (SELECT FROM tested_details WHERE user_id = anna AND transaction_id = -104
            AND category = 'Продукты' AND merchant IS NULL)
        OR NOT EXISTS (SELECT FROM tested_details WHERE user_id = lev AND transaction_id = -101
            AND bank IS NULL AND merchant IS NULL AND currency_code = 'JPY' AND category = 'Транспорт') THEN
        RAISE EXCEPTION 'История потеряла операции или неверно присоединила необязательные атрибуты';
    END IF;

    IF EXISTS (
        SELECT * FROM (VALUES
            (DATE '2025-01-01', 150, NULL::integer, 150, 150, NULL::integer),
            (DATE '2025-02-01', 0, 150, 150, 75, -100),
            (DATE '2025-03-01', 120, 0, 270, 90, NULL)
        ) AS expected(month, spent, previous_spent, cumulative_spent, moving_average_3m, change_pct)
        EXCEPT
        SELECT month, spent, previous_spent, cumulative_spent, moving_average_3m, change_pct
        FROM tested_months WHERE user_id = anna AND currency_code = 'RUB'
    ) OR NOT EXISTS (
        SELECT FROM tested_months WHERE user_id = anna AND currency_code = 'USD'
            AND month = DATE '2025-01-01' AND spent = 30
    ) THEN
        RAISE EXCEPTION 'Неверные календарные месяцы, оконные суммы или проценты';
    END IF;

    IF EXISTS (
        SELECT * FROM (VALUES
            (anna, -1, -4, 1650), (anna, -2, -3, 500), (anna, -3, -4, 20),
            (anna, -3, -104, -10), (anna, -1, -103, 1630), (anna, -1, -102, 1580),
            (anna, -1, -101, 1530), (lev, -1, NULL::integer, 500)
        ) AS expected(user_id, account_id, transaction_id, balance)
        EXCEPT
        SELECT user_id, account_id, transaction_id, balance FROM tested_balances
    ) THEN
        RAISE EXCEPTION 'Неверный начальный, промежуточный или конечный остаток';
    END IF;

    IF NOT EXISTS (
        SELECT FROM tested_goals WHERE user_id = anna AND account_id = -2
            AND target_amount = 2500 AND current_balance = 500
            AND progress_pct = 20 AND remaining_amount = 2000 AND target_on = DATE '2027-06-01'
    ) THEN
        RAISE EXCEPTION 'Неверный прогресс цели';
    END IF;

    IF EXISTS (
        SELECT * FROM (VALUES
            ('RUB', -2, 170, 1), ('RUB', -101, 50, 2), ('RUB', -102, 50, 2), ('USD', -2, 30, 1)
        ) AS expected(currency_code, category_id, spent, position)
        EXCEPT
        SELECT currency_code, category_id, spent, position FROM tested_ranking WHERE user_id = anna
    ) OR (SELECT count(*) FROM tested_ranking WHERE user_id = anna) <> 4 THEN
        RAISE EXCEPTION 'Неверные суммы или места категорий с учётом валют и равных значений';
    END IF;

    IF (SELECT count(*) FROM tested_filtered_ranking) <> 2
        OR EXISTS (SELECT FROM tested_filtered_ranking WHERE user_id <> anna OR category_id <> -2)
        OR NOT EXISTS (SELECT FROM tested_filtered_ranking WHERE currency_code = 'RUB' AND spent = 150)
    THEN
        RAISE EXCEPTION 'Рейтинг не применил фильтр пользователя или исключающую границу периода';
    END IF;

    RAISE NOTICE 'Пройдены проверки всех шести аналитических запросов';
END;
$$;

ROLLBACK;

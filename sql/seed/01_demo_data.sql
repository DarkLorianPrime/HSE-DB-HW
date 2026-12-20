BEGIN;

INSERT INTO users (email, display_name) VALUES
    ('anna@example.test', 'Анна'), ('lev@example.test', 'Лев')
ON CONFLICT (email) DO NOTHING;

INSERT INTO currencies VALUES
    ('RUB', 'Рубль', 2), ('USD', 'Доллар США', 2), ('JPY', 'Иена', 0)
ON CONFLICT (currency_code) DO NOTHING;

INSERT INTO account_types VALUES
    ('checking', 'Текущий'), ('savings', 'Накопительный'), ('cash', 'Наличные')
ON CONFLICT (account_type_code) DO NOTHING;

INSERT INTO banks (bank_id, name) OVERRIDING SYSTEM VALUE VALUES
    (-1, 'Учебный банк Север'), (-2, 'Учебный банк Восток')
ON CONFLICT (bank_id) DO NOTHING;

DO $$
DECLARE
    anna bigint;
    lev bigint;
BEGIN
    SELECT user_id INTO STRICT anna FROM users WHERE email = 'anna@example.test';
    SELECT user_id INTO STRICT lev FROM users WHERE email = 'lev@example.test';

    -- Отрицательные идентификаторы зарезервированы за демонстрационными строками.
    INSERT INTO accounts (user_id, account_id, account_type_code, bank_id, currency_code,
        name, opening_balance, opened_on) VALUES
        (anna, -1, 'checking', -1, 'RUB', 'Основной', 1000, '2025-01-01'),
        (anna, -2, 'savings', -2, 'RUB', 'Резерв', 200, '2025-01-01'),
        (anna, -3, 'savings', -1, 'USD', 'Долларовый', 10, '2025-01-01'),
        (lev, -1, 'cash', NULL, 'JPY', 'Наличные', 500, '2025-01-01')
    ON CONFLICT (user_id, account_id) DO NOTHING;

    INSERT INTO categories (user_id, category_id, kind, name) VALUES
        (anna, -1, 'income', 'Зарплата'), (anna, -2, 'expense', 'Продукты'),
        (lev, -1, 'expense', 'Транспорт')
    ON CONFLICT (user_id, category_id) DO NOTHING;

    INSERT INTO merchants (user_id, merchant_id, name) VALUES (anna, -1, 'Учебный магазин')
    ON CONFLICT (user_id, merchant_id) DO NOTHING;

    INSERT INTO transactions (user_id, transaction_id, kind, occurred_on, account_id,
        destination_account_id, category_id, merchant_id, amount, destination_amount) VALUES
        (anna, -1, 'income',   '2025-01-02', -1, NULL, -1, NULL, 2000, NULL),
        (anna, -2, 'expense',  '2025-01-03', -1, NULL, -2, -1, 150, NULL),
        (anna, -3, 'transfer', '2025-01-04', -1, -2, NULL, NULL, 300, 300),
        (anna, -4, 'transfer', '2025-01-05', -1, -3, NULL, NULL, 900, 10)
    ON CONFLICT (user_id, transaction_id) DO NOTHING;

    INSERT INTO budgets (user_id, budget_id, category_id, currency_code, starts_on, ends_on, limit_amount)
    VALUES (anna, -1, -2, 'RUB', '2025-01-01', '2025-02-01', 500)
    ON CONFLICT (user_id, budget_id) DO NOTHING;

    INSERT INTO financial_goals (user_id, account_id, name, target_amount, target_on)
    VALUES (anna, -2, 'Резерв на отпуск', 2500, '2027-06-01')
    ON CONFLICT (user_id, account_id) DO NOTHING;
END;
$$;

COMMIT;

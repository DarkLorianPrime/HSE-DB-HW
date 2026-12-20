-- Индекс для бюджетного запроса с диапазоном дат по пользователю и категории.
CREATE INDEX IF NOT EXISTS transactions_expense_budget_idx
    ON transactions (user_id, category_id, occurred_on)
    INCLUDE (account_id, amount)
    WHERE kind = 'expense';

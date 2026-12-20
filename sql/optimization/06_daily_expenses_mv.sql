CREATE MATERIALIZED VIEW budget_daily_expenses AS
SELECT t.user_id, t.category_id, a.currency_code, t.occurred_on, sum(t.amount) AS spent
FROM transactions AS t
INNER JOIN accounts AS a USING (user_id, account_id)
WHERE t.kind = 'expense'
GROUP BY t.user_id, t.category_id, a.currency_code, t.occurred_on;

CREATE UNIQUE INDEX budget_daily_expenses_key
    ON budget_daily_expenses (user_id, category_id, currency_code, occurred_on);

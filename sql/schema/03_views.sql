CREATE VIEW current_account_balances AS
WITH movements AS (
    SELECT user_id, account_id,
        CASE WHEN kind = 'income' THEN amount ELSE -amount END AS delta
    FROM transactions
    WHERE occurred_on <= CURRENT_DATE
    UNION ALL
    SELECT user_id, destination_account_id, destination_amount
    FROM transactions
    WHERE kind = 'transfer' AND occurred_on <= CURRENT_DATE
), totals AS (
    SELECT user_id, account_id, sum(delta) AS delta
    FROM movements
    GROUP BY user_id, account_id
)
SELECT accounts.user_id, accounts.account_id, accounts.name, accounts.currency_code,
    CASE WHEN accounts.opened_on <= CURRENT_DATE
        THEN accounts.opening_balance + coalesce(totals.delta, 0)
    END AS current_balance
FROM accounts
LEFT JOIN totals USING (user_id, account_id);

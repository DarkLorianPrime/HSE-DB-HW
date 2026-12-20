WITH movements AS (
    SELECT user_id, account_id, opened_on AS movement_on, NULL::bigint AS transaction_id,
        'opening' AS movement, opening_balance AS delta
    FROM accounts
    UNION ALL
    SELECT user_id, account_id, occurred_on, transaction_id, kind::text,
        CASE WHEN kind = 'income' THEN amount ELSE -amount END
    FROM transactions
    UNION ALL
    SELECT user_id, destination_account_id, occurred_on, transaction_id, 'transfer_in', destination_amount
    FROM transactions
    WHERE kind = 'transfer'
)
SELECT m.user_id, m.account_id, a.currency_code, m.movement_on, m.transaction_id,
    m.movement, m.delta,
    sum(m.delta) OVER (
        PARTITION BY m.user_id, m.account_id
        ORDER BY m.movement_on, m.transaction_id NULLS FIRST
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS balance
FROM movements AS m
INNER JOIN accounts AS a USING (user_id, account_id)
ORDER BY m.user_id, m.account_id, m.movement_on, m.transaction_id NULLS FIRST;

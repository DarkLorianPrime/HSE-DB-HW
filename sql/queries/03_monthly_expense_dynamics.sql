WITH activity AS (
    SELECT user_id, account_id, occurred_on,
        CASE WHEN kind = 'expense' THEN amount ELSE 0 END AS spent
    FROM transactions
    UNION ALL
    SELECT user_id, destination_account_id, occurred_on, 0
    FROM transactions
    WHERE kind = 'transfer'
), monthly AS (
    SELECT t.user_id, a.currency_code, date_trunc('month', t.occurred_on)::date AS month,
        sum(t.spent) AS spent
    FROM activity AS t
    INNER JOIN accounts AS a USING (user_id, account_id)
    GROUP BY t.user_id, a.currency_code, date_trunc('month', t.occurred_on)::date
), bounds AS (
    SELECT user_id, currency_code, min(month) AS first_month, max(month) AS last_month
    FROM monthly
    GROUP BY user_id, currency_code
), calendar AS (
    SELECT b.user_id, b.currency_code, m.month::date AS month
    FROM bounds AS b
    CROSS JOIN LATERAL generate_series(b.first_month::timestamp, b.last_month::timestamp, interval '1 month') AS m(month)
), dynamics AS (
    SELECT c.user_id, c.currency_code, c.month, coalesce(m.spent, 0) AS spent,
        lag(coalesce(m.spent, 0)) OVER by_month AS previous_spent,
        sum(coalesce(m.spent, 0)) OVER (
            by_month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_spent,
        avg(coalesce(m.spent, 0)) OVER (
            by_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ) AS moving_average
    FROM calendar AS c
    LEFT JOIN monthly AS m USING (user_id, currency_code, month)
    WINDOW by_month AS (PARTITION BY c.user_id, c.currency_code ORDER BY c.month)
)
SELECT user_id, currency_code, month, spent, previous_spent, cumulative_spent,
    round(moving_average, 2) AS moving_average_3m,
    round(100 * (spent - previous_spent) / nullif(previous_spent, 0), 2) AS change_pct
FROM dynamics
ORDER BY user_id, currency_code, month;

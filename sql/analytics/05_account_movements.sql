WITH account_totals AS (
    SELECT user_id, account_id, currency_code,
        coalesce(sum(signed_amount) FILTER (WHERE signed_amount > 0), 0) AS inflow,
        coalesce(-sum(signed_amount) FILTER (WHERE signed_amount < 0), 0) AS outflow,
        sum(signed_amount) AS net_movement,
        count(*) AS movement_count
    FROM analytics.fact_transactions
    GROUP BY user_id, account_id, currency_code
)
SELECT a.user_id, a.account_id, a.account_name, a.currency_code,
    coalesce(t.inflow, 0) AS inflow, coalesce(t.outflow, 0) AS outflow,
    coalesce(t.net_movement, 0) AS net_movement, coalesce(t.movement_count, 0) AS movement_count
FROM analytics.dim_account AS a
LEFT JOIN account_totals AS t USING (user_id, account_id, currency_code)
ORDER BY a.user_id, a.account_id;

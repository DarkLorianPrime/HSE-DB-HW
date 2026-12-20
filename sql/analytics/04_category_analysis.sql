WITH category_totals AS (
    SELECT f.user_id, f.currency_code, d.month_start, f.category_id, c.category_name,
        sum(f.expense_amount) AS expense
    FROM analytics.transaction_measures AS f
    INNER JOIN analytics.dim_date AS d ON d.calendar_date = f.movement_date
    INNER JOIN analytics.dim_category AS c USING (user_id, category_id)
    WHERE f.movement_kind = 'expense'
    GROUP BY f.user_id, f.currency_code, d.month_start, f.category_id, c.category_name
)
SELECT *, round(100 * expense / sum(expense) OVER (
    PARTITION BY user_id, currency_code, month_start
), 2) AS share_pct
FROM category_totals
ORDER BY user_id, currency_code, month_start, category_id;

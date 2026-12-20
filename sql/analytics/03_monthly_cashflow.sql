SELECT f.user_id, f.currency_code, d.month_start,
    sum(f.income_amount) AS income, sum(f.expense_amount) AS expense,
    sum(f.income_amount) - sum(f.expense_amount) AS net_cashflow
FROM analytics.transaction_measures AS f
INNER JOIN analytics.dim_date AS d ON d.calendar_date = f.movement_date
WHERE f.movement_kind IN ('income', 'expense')
GROUP BY f.user_id, f.currency_code, d.month_start
ORDER BY f.user_id, f.currency_code, d.month_start;

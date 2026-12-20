-- Уровни итогов: пользователь и все пользователи. Квартал и валюта входят в оба.
SELECT d.quarter_start, f.currency_code, f.user_id,
    CASE WHEN grouping(f.user_id) = 1 THEN 'все пользователи' ELSE 'пользователь' END AS report_level,
    sum(f.income_amount) AS income, sum(f.expense_amount) AS expense,
    sum(f.income_amount) - sum(f.expense_amount) AS net_cashflow
FROM analytics.transaction_measures AS f
INNER JOIN analytics.dim_date AS d ON d.calendar_date = f.movement_date
WHERE f.movement_kind IN ('income', 'expense')
GROUP BY GROUPING SETS (
    (d.quarter_start, f.currency_code, f.user_id),
    (d.quarter_start, f.currency_code)
)
ORDER BY d.quarter_start, f.currency_code, grouping(f.user_id), f.user_id;

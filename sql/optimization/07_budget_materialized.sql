WITH budget_totals AS (
    -- Сопоставляем дневные суммы с периодом бюджета, сохраняя пустые бюджеты.
    SELECT b.user_id, b.budget_id, coalesce(sum(e.spent), 0) AS spent
    FROM budgets AS b
    LEFT JOIN budget_daily_expenses AS e
        ON (e.user_id, e.category_id, e.currency_code) = (b.user_id, b.category_id, b.currency_code)
        AND e.occurred_on >= b.starts_on AND e.occurred_on < b.ends_on
    /* budget_scope */
    GROUP BY b.user_id, b.budget_id
)
SELECT b.user_id, u.display_name, b.budget_id, c.name AS category, b.currency_code,
    b.starts_on, b.ends_on, b.limit_amount, totals.spent,
    b.limit_amount - totals.spent AS remaining,
    round(100 * totals.spent / b.limit_amount, 2) AS usage_pct,
    CASE WHEN totals.spent = 0 THEN 'без расходов'
         WHEN totals.spent > b.limit_amount THEN 'превышен'
         WHEN totals.spent = b.limit_amount THEN 'исчерпан'
         ELSE 'в пределах лимита' END AS status
FROM budget_totals AS totals
INNER JOIN budgets AS b USING (user_id, budget_id)
INNER JOIN users AS u ON u.user_id = b.user_id
INNER JOIN categories AS c ON (c.user_id, c.category_id) = (b.user_id, b.category_id)
ORDER BY b.user_id, b.starts_on, b.budget_id;

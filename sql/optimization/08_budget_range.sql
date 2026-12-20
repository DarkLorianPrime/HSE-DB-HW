SELECT b.user_id, u.display_name, b.budget_id, c.name AS category, b.currency_code,
    b.starts_on, b.ends_on, b.limit_amount, totals.spent,
    b.limit_amount - totals.spent AS remaining,
    round(100 * totals.spent / b.limit_amount, 2) AS usage_pct,
    CASE WHEN totals.spent = 0 THEN 'без расходов'
         WHEN totals.spent > b.limit_amount THEN 'превышен'
         WHEN totals.spent = b.limit_amount THEN 'исчерпан'
         ELSE 'в пределах лимита' END AS status
FROM budgets AS b
INNER JOIN users AS u ON u.user_id = b.user_id
INNER JOIN categories AS c ON (c.user_id, c.category_id) = (b.user_id, b.category_id)
CROSS JOIN LATERAL (
    SELECT coalesce(sum(t.amount), 0) AS spent
    FROM transactions AS t
    INNER JOIN accounts AS a USING (user_id, account_id)
    WHERE t.kind = 'expense'
        AND (t.user_id, t.category_id) = (b.user_id, b.category_id)
        AND t.occurred_on >= b.starts_on AND t.occurred_on < b.ends_on
        AND a.currency_code = b.currency_code
) AS totals
/* budget_scope */
ORDER BY b.user_id, b.starts_on, b.budget_id;

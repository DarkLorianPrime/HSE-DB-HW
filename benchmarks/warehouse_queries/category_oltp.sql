WITH category_totals AS (
    SELECT t.user_id, a.currency_code,
        t.occurred_on - (extract(day FROM t.occurred_on)::integer - 1) AS month_start,
        t.category_id, c.name AS category_name, sum(t.amount) AS expense
    FROM public.transactions AS t
    INNER JOIN public.accounts AS a USING (user_id, account_id)
    INNER JOIN public.categories AS c USING (user_id, category_id)
    WHERE t.kind = 'expense'
    GROUP BY t.user_id, a.currency_code, month_start, t.category_id, c.name
)
SELECT *, round(100 * expense / sum(expense) OVER (
    PARTITION BY user_id, currency_code, month_start
), 2) AS share_pct
FROM category_totals
ORDER BY user_id, currency_code, month_start, category_id;

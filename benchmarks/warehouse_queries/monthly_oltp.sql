WITH typed AS (
    SELECT t.user_id, a.currency_code,
        t.occurred_on - (extract(day FROM t.occurred_on)::integer - 1) AS month_start,
        CASE WHEN t.kind = 'income' THEN t.amount ELSE 0 END AS income_amount,
        CASE WHEN t.kind = 'expense' THEN t.amount ELSE 0 END AS expense_amount
    FROM public.transactions AS t
    INNER JOIN public.accounts AS a USING (user_id, account_id)
    WHERE t.kind IN ('income', 'expense')
)
SELECT user_id, currency_code, month_start,
    sum(income_amount) AS income, sum(expense_amount) AS expense,
    sum(income_amount) - sum(expense_amount) AS net_cashflow
FROM typed
GROUP BY user_id, currency_code, month_start
ORDER BY user_id, currency_code, month_start;

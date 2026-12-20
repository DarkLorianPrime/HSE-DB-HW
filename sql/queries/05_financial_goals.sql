SELECT g.user_id, g.account_id, g.name AS goal, b.currency_code, g.target_amount,
    b.current_balance, round(100 * b.current_balance / g.target_amount, 2) AS progress_pct,
    CASE WHEN b.current_balance IS NOT NULL
         THEN greatest(g.target_amount - b.current_balance, 0) END AS remaining_amount,
    g.target_on
FROM financial_goals AS g
INNER JOIN current_account_balances AS b USING (user_id, account_id)
ORDER BY g.user_id, g.account_id;

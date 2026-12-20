WITH parameters AS (
    SELECT coalesce(nullif(current_setting('vixen.ranking_from', true), '')::date, DATE '2025-01-01') AS starts_on,
        coalesce(nullif(current_setting('vixen.ranking_to', true), '')::date, DATE '2026-01-01') AS ends_on,
        nullif(current_setting('vixen.ranking_user', true), '')::bigint AS user_id
), category_totals AS (
    SELECT t.user_id, t.category_id, a.currency_code, sum(t.amount) AS spent
    FROM transactions AS t
    INNER JOIN accounts AS a USING (user_id, account_id)
    CROSS JOIN parameters AS p
    WHERE t.kind = 'expense'
        AND t.occurred_on >= p.starts_on AND t.occurred_on < p.ends_on
        AND (p.user_id IS NULL OR t.user_id = p.user_id)
    GROUP BY t.user_id, t.category_id, a.currency_code
)
SELECT totals.user_id, totals.category_id, c.name AS category, totals.currency_code, totals.spent,
    dense_rank() OVER (PARTITION BY totals.user_id, totals.currency_code ORDER BY totals.spent DESC) AS position
FROM category_totals AS totals
INNER JOIN categories AS c USING (user_id, category_id)
ORDER BY totals.user_id, totals.currency_code, position, totals.category_id;

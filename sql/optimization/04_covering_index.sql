CREATE INDEX bench_expenses_covering_idx
    ON transactions (user_id, category_id, occurred_on)
    INCLUDE (account_id, amount) WHERE kind = 'expense';

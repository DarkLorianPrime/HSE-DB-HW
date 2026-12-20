CREATE INDEX bench_expenses_owner_category_date_idx
    ON transactions (user_id, category_id, occurred_on) WHERE kind = 'expense';

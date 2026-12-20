CREATE INDEX bench_transactions_owner_kind_category_date_idx
    ON transactions (user_id, kind, category_id, occurred_on);

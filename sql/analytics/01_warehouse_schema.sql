BEGIN;

CREATE SCHEMA analytics;

CREATE TYPE analytics.movement_kind AS ENUM ('income', 'expense', 'transfer_out', 'transfer_in');

CREATE TABLE analytics.dim_date (
    calendar_date date PRIMARY KEY CHECK (isfinite(calendar_date)),
    calendar_year integer NOT NULL,
    calendar_quarter smallint NOT NULL CHECK (calendar_quarter BETWEEN 1 AND 4),
    calendar_month smallint NOT NULL CHECK (calendar_month BETWEEN 1 AND 12),
    iso_weekday smallint NOT NULL CHECK (iso_weekday BETWEEN 1 AND 7),
    month_start date NOT NULL,
    quarter_start date NOT NULL
);

CREATE TABLE analytics.dim_user (
    user_id bigint PRIMARY KEY,
    display_name text NOT NULL
);

CREATE TABLE analytics.dim_account (
    user_id bigint NOT NULL,
    account_id bigint NOT NULL,
    account_name text NOT NULL,
    bank_name text,
    account_type_name text NOT NULL,
    currency_code char(3) NOT NULL,
    opened_on date NOT NULL,
    closed_on date,
    PRIMARY KEY (user_id, account_id),
    UNIQUE (user_id, account_id, currency_code)
);

CREATE TABLE analytics.dim_category (
    user_id bigint NOT NULL,
    category_id bigint NOT NULL,
    category_name text NOT NULL,
    kind text NOT NULL CHECK (kind IN ('income', 'expense')),
    PRIMARY KEY (user_id, category_id)
);

CREATE TABLE analytics.dim_merchant (
    user_id bigint NOT NULL,
    merchant_id bigint NOT NULL,
    merchant_name text NOT NULL,
    PRIMARY KEY (user_id, merchant_id)
);

CREATE TABLE analytics.dim_currency (
    currency_code char(3) PRIMARY KEY,
    currency_name text NOT NULL,
    minor_units smallint NOT NULL CHECK (minor_units BETWEEN 0 AND 4)
);

CREATE TABLE analytics.fact_transactions (
    user_id bigint NOT NULL REFERENCES analytics.dim_user,
    source_transaction_id bigint NOT NULL,
    movement_kind analytics.movement_kind NOT NULL,
    movement_date date NOT NULL REFERENCES analytics.dim_date,
    account_id bigint NOT NULL,
    category_id bigint,
    merchant_id bigint,
    currency_code char(3) NOT NULL REFERENCES analytics.dim_currency,
    signed_amount numeric(19,4) NOT NULL CHECK (signed_amount <> 'NaN'::numeric),
    PRIMARY KEY (user_id, source_transaction_id, movement_kind),
    FOREIGN KEY (user_id, account_id, currency_code)
        REFERENCES analytics.dim_account (user_id, account_id, currency_code),
    FOREIGN KEY (user_id, category_id) REFERENCES analytics.dim_category,
    FOREIGN KEY (user_id, merchant_id) REFERENCES analytics.dim_merchant,
    CONSTRAINT movement_sign CHECK (
        (movement_kind IN ('income', 'transfer_in') AND signed_amount > 0)
        OR (movement_kind IN ('expense', 'transfer_out') AND signed_amount < 0)
    ),
    CONSTRAINT movement_dimensions CHECK (
        (movement_kind IN ('income', 'expense') AND category_id IS NOT NULL)
        OR (movement_kind IN ('transfer_out', 'transfer_in') AND category_id IS NULL AND merchant_id IS NULL)
    )
);

-- Для интервалов дат и истории конкретного счёта.
CREATE INDEX fact_transactions_date_idx ON analytics.fact_transactions (movement_date);
CREATE INDEX fact_transactions_account_date_idx ON analytics.fact_transactions (user_id, account_id, movement_date);

CREATE VIEW analytics.transaction_measures AS
SELECT f.*,
    CASE WHEN movement_kind = 'income' THEN signed_amount ELSE 0 END AS income_amount,
    CASE WHEN movement_kind = 'expense' THEN -signed_amount ELSE 0 END AS expense_amount
FROM analytics.fact_transactions AS f;

COMMIT;

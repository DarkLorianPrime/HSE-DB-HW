SELECT t.user_id, u.display_name, t.transaction_id, t.occurred_on, t.kind,
    a.name AS account, b.name AS bank, a.currency_code, c.name AS category,
    m.name AS merchant, t.amount, d.name AS destination_account,
    d.currency_code AS destination_currency_code, t.destination_amount
FROM transactions AS t
INNER JOIN users AS u ON u.user_id = t.user_id
INNER JOIN accounts AS a ON (a.user_id, a.account_id) = (t.user_id, t.account_id)
LEFT JOIN banks AS b ON b.bank_id = a.bank_id
LEFT JOIN categories AS c ON (c.user_id, c.category_id) = (t.user_id, t.category_id)
LEFT JOIN merchants AS m ON (m.user_id, m.merchant_id) = (t.user_id, t.merchant_id)
LEFT JOIN accounts AS d ON (d.user_id, d.account_id) = (t.user_id, t.destination_account_id)
ORDER BY t.user_id, t.occurred_on, t.transaction_id;

-- Перевірка підключення й даних (лише читання).
SELECT current_database() AS database_name,
       current_user AS connected_user,
       current_setting('server_version') AS postgres_version;

-- Кількість рядків у таблицях (Додайте свої)
SELECT (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines,
       (SELECT COUNT(*) FROM receipt)        AS receipts,
       (SELECT COUNT(*) FROM receipt_line)   AS receipt_lines,
       (SELECT COUNT(*) FROM invoice)        AS invoices,
       (SELECT COUNT(*) FROM invoice_line)   AS invoice_lines,
       (SELECT COUNT(*) FROM invoice_match)  AS invoice_matches;
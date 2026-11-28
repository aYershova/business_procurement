-- Перевірка підключення й даних (лише читання).
SELECT current_database() AS database_name,
       current_user AS connected_user,
       current_setting('server_version') AS postgres_version;

-- Кількість рядків у таблицях (розкоментувати, коли з'являться таблиці):
-- SELECT (SELECT COUNT(*) FROM supplier) AS suppliers,
--        (SELECT COUNT(*) FROM purchase_order) AS purchase_orders;
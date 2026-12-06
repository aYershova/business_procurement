-- =====================================================================
-- 07_indexes.sql — плани запитів і експеримент з індексом.
-- Запуск після 02_reset.sql і 02b_generate.sql:
-- =====================================================================


DROP INDEX IF EXISTS receipt_line_po_line_idx;

\echo '=== 0. Обсяг даних ==='
SELECT (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line) AS po_lines,
       (SELECT COUNT(*) FROM receipt_line) AS receipt_lines,
       (SELECT COUNT(*) FROM invoice) AS invoices;


SELECT po_line_id AS b_po_line_id
FROM receipt_line
ORDER BY receipt_line_id
LIMIT 1 OFFSET 30000
\gset

SELECT supplier_id AS a_supplier_id
FROM supplier
WHERE edrpou = '50000006'
\gset

\echo '=== Рядок PO для запиту Б, постачальник для запиту А ==='
SELECT :b_po_line_id AS b_po_line_id, :a_supplier_id AS a_supplier_id;


\echo '=== Б1. План без індексу  ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT SUM(accepted_qty) AS accepted, SUM(rejected_qty) AS rejected
FROM receipt_line
WHERE po_line_id = :b_po_line_id;

\echo '=== Б1. Результат запиту без індексу ==='
SELECT COUNT(*) AS receipt_lines,
       SUM(accepted_qty) AS accepted, SUM(rejected_qty) AS rejected
FROM receipt_line
WHERE po_line_id = :b_po_line_id;

\echo '=== Б2. Вставка 5000 рядків без індексу (потім ROLLBACK) ==='
BEGIN;
EXPLAIN (ANALYZE)
INSERT INTO receipt_line (receipt_id, po_line_id, accepted_qty, rejected_qty)
SELECT receipt_id, po_line_id, 1, 0
FROM receipt_line
ORDER BY receipt_line_id
LIMIT 5000;
ROLLBACK;

--- Додаємо індекс ---
CREATE INDEX receipt_line_po_line_idx ON receipt_line (po_line_id);
ANALYZE receipt_line;

\echo '=== Б3. План з індексом ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT SUM(accepted_qty) AS accepted, SUM(rejected_qty) AS rejected
FROM receipt_line
WHERE po_line_id = :b_po_line_id;

\echo '=== Б3. План з індексом (повторно) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT SUM(accepted_qty) AS accepted, SUM(rejected_qty) AS rejected
FROM receipt_line
WHERE po_line_id = :b_po_line_id;

\echo '=== Б3. Результат запиту з індексом ==='
SELECT COUNT(*) AS receipt_lines,
       SUM(accepted_qty) AS accepted, SUM(rejected_qty) AS rejected
FROM receipt_line
WHERE po_line_id = :b_po_line_id;

\echo '=== Б4. Вставка 5000 рядків з індексом (потім ROLLBACK) ==='
BEGIN;
EXPLAIN (ANALYZE)
INSERT INTO receipt_line (receipt_id, po_line_id, accepted_qty, rejected_qty)
SELECT receipt_id, po_line_id, 1, 0
FROM receipt_line
ORDER BY receipt_line_id
LIMIT 5000;
ROLLBACK;

\echo '=== Б5. Розмір таблиці та індексу ==='
SELECT pg_size_pretty(pg_relation_size('receipt_line')) AS table_size,
       pg_size_pretty(pg_relation_size('receipt_line_po_line_idx')) AS index_size;


-- =====================================================================
-- Запит А: рахунки постачальника, що чекають перевірки
-- =====================================================================

\echo '=== А1. План ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT invoice_number, invoice_date
FROM invoice
WHERE supplier_id = :a_supplier_id AND status = 'registered';

\echo '=== А1. План (повторно) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT invoice_number, invoice_date
FROM invoice
WHERE supplier_id = :a_supplier_id AND status = 'registered';

\echo '=== А1. Результат: усього рахунків постачальника і скільки чекають перевірки ==='
SELECT COUNT(*) AS all_invoices,
       COUNT(*) FILTER (WHERE status = 'registered') AS registered
FROM invoice
WHERE supplier_id = :a_supplier_id;
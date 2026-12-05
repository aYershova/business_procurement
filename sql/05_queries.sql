-- =====================================================================
-- 05_queries.sql — бізнес-запити
-- Запуск:
--   docker compose exec -T db sh -c "psql -X -U student -d procurement -f /project-sql/05_queries.sql 2>&1"
-- =====================================================================

-- Q1. Скільки і на яку суму ми замовили в кожного постачальника?
-- Один рядок = один постачальник. Чернетки і скасовані PO не враховуємо.
\echo '=== Q1. Обсяг замовлень по постачальниках ==='
SELECT s.name,
       COUNT(DISTINCT po.po_id) AS orders,
       SUM(pl.ordered_qty * pl.unit_price) AS amount
FROM supplier s
JOIN purchase_order po ON po.supplier_id = s.supplier_id
JOIN po_line pl ON pl.po_id = po.po_id
WHERE po.status IN ('approved', 'closed')
GROUP BY s.name
ORDER BY amount DESC;


-- Q2. Які рахунки ще чекають рішення або мають виняток, і на яку суму?
-- Один рядок = один рахунок, з яким бухгалтеру ще треба працювати.
\echo '=== Q2. Рахунки на розгляді та винятки ==='
SELECT i.invoice_number,
       i.status,
       SUM(il.billed_qty * il.unit_price) AS amount
FROM invoice i
JOIN invoice_line il ON il.invoice_id = i.invoice_id
WHERE i.status IN ('registered', 'exception')
GROUP BY i.invoice_number, i.status;


-- Q3. Наскільки точно кожен постачальник виставляє ціни?
-- Один рядок = один постачальник: скільки рядків рахунків перевірено,
-- скільки з них мають ціну, що відрізняється від PO більше ніж на 2%, і яка це частка.
\echo '=== Q3. Розходження цін рахунків з PO (понад 2%) ==='
SELECT s.name,
       COUNT(*) AS invoice_lines,
       SUM(CASE WHEN abs(il.unit_price - pl.unit_price) > pl.unit_price * 0.02
                THEN 1 ELSE 0 END) AS price_mismatches,
       ROUND(100.0 * SUM(CASE WHEN abs(il.unit_price - pl.unit_price) > pl.unit_price * 0.02
                              THEN 1 ELSE 0 END) / COUNT(*), 1) AS mismatch_pct
FROM invoice_line il
JOIN po_line pl ON pl.po_line_id = il.po_line_id
JOIN invoice i  ON i.invoice_id = il.invoice_id
JOIN supplier s ON s.supplier_id = i.supplier_id
GROUP BY s.name
ORDER BY price_mismatches DESC, s.name;


-- Q4. Скільки прийнятого товару ще не зіставлено з рахунками?
-- Один рядок = один рядок поставки.
\echo '=== Q4. Прийняте, але ще не зіставлене ==='
SELECT po.po_number,
       p.sku,
       rl.accepted_qty,
       COALESCE(SUM(m.matched_qty), 0) AS matched,
       rl.accepted_qty - COALESCE(SUM(m.matched_qty), 0) AS not_matched
FROM receipt_line rl
JOIN receipt r ON r.receipt_id = rl.receipt_id
JOIN purchase_order po ON po.po_id = r.po_id
JOIN po_line pl ON pl.po_line_id = rl.po_line_id
JOIN product p ON p.product_id = pl.product_id
LEFT JOIN invoice_match m ON m.receipt_line_id = rl.receipt_line_id
GROUP BY po.po_number, p.sku, rl.receipt_line_id, rl.accepted_qty
ORDER BY po.po_number, p.sku;


-- Q5 (додатковий). Наскрізний стан кожного рядка схваленого PO:
-- замовлено - прийнято / відхилено - виставлено в рахунках - зіставлено.
-- Один рядок = один рядок PO (включно з тими, за якими ще нічого не прийшло).
-- Кожну дочірню таблицю спершу підсумовуємо окремо (WITH): якщо одразу зʼєднати
-- рядок PO і з поставками, і з рахунками, рядки розмножаться і суми подвояться.
\echo '=== Q5. Наскрізний стан рядків PO ==='
WITH received AS (
    SELECT po_line_id,
           SUM(accepted_qty) AS accepted_qty,
           SUM(rejected_qty) AS rejected_qty
    FROM receipt_line
    GROUP BY po_line_id
),
billed AS (
    SELECT il.po_line_id,
           SUM(il.billed_qty) AS billed_qty
    FROM invoice_line il
    JOIN invoice i ON i.invoice_id = il.invoice_id
    WHERE i.status <> 'superseded'              -- замінені рахунки не рахуємо
    GROUP BY il.po_line_id
),
matched AS (
    SELECT po_line_id,
           SUM(matched_qty) AS matched_qty
    FROM invoice_match
    GROUP BY po_line_id
)
SELECT po.po_number,
       p.sku,
       pl.ordered_qty,
       COALESCE(r.accepted_qty, 0) AS accepted,
       COALESCE(r.rejected_qty, 0) AS rejected,
       COALESCE(b.billed_qty, 0) AS billed,
       COALESCE(m.matched_qty, 0) AS matched,
       COALESCE(r.accepted_qty, 0) - COALESCE(m.matched_qty, 0) AS accepted_not_matched
FROM po_line pl
JOIN purchase_order po ON po.po_id = pl.po_id
JOIN product p ON p.product_id = pl.product_id
LEFT JOIN received r ON r.po_line_id = pl.po_line_id
LEFT JOIN billed b ON b.po_line_id = pl.po_line_id
LEFT JOIN matched m ON m.po_line_id = pl.po_line_id
WHERE po.status IN ('approved', 'closed')
ORDER BY po.po_number, p.sku;
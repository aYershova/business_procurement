-- =====================================================================
-- 04_process.sql — демонстрація процесу від замовлення до схвалення.
-- Запускати після 02_reset.sql (на чистих демо-даних).
-- Етапи: 1 — замовлення (Марія), 2 — приймання (Єлизавета),
--        3 — рахунок, зіставлення, рішення (Анастасія).
-- Запуск і збереження результату в docs: docker compose exec -T db sh -c "psql -X -U student -d procurement -f /project-sql/04_process.sql 2>&1" > docs/process_output.txt
-- =====================================================================

-- === Етап 1: замовлення ============================================

\echo '=== 1.0 Стан ДО: PO-2001 ще немає (очікуємо 0 рядків) ==='
SELECT po_number, status FROM purchase_order WHERE po_number = 'PO-2001';

-- 1.1 Закупівельник створює шапку PO, але лише для активного постачальника
\echo '--- 1.1 Створюємо PO-2001 для ТОВ «Альфа Офіс» (активний) - очікуємо INSERT 0 1'
INSERT INTO purchase_order (po_number, supplier_id, status, order_date)
SELECT 'PO-2001', supplier_id, 'draft', DATE '2026-12-01'
FROM supplier
WHERE edrpou = '31732048' AND is_active;

-- 1.2 Альтернатива: неактивний постачальник - замовлення не створюється
\echo '--- 1.2 Пробуємо PO-2002 для ФОП Гамма (неактивний) - очікуємо INSERT 0 0'
INSERT INTO purchase_order (po_number, supplier_id, status, order_date)
SELECT 'PO-2002', supplier_id, 'draft', DATE '2026-12-01'
FROM supplier
WHERE edrpou = '16316960' AND is_active;

-- 1.3 Рядки замовлення: товар шукаємо за артикулом, ціна - погоджена
\echo '--- 1.3 Додаємо 2 рядки до PO-2001 - очікуємо INSERT 0 2'
INSERT INTO po_line (po_id, product_id, ordered_qty, unit_price)
SELECT po.po_id, p.product_id, v.qty, v.price
FROM (VALUES
    ('PAPER-A4', 30, 150.00),
    ('PEN-BLUE', 50, 12.00)
) AS v (sku, qty, price)
JOIN product p ON p.sku = v.sku
JOIN purchase_order po ON po.po_number = 'PO-2001'
WHERE po.status = 'draft';  -- рядки додаємо лише до чернетки

-- 1.4 Схвалення: лише чернетку, у якій є хоча б один рядок
\echo '--- 1.4 Схвалюємо PO-2001 - очікуємо UPDATE 1'
UPDATE purchase_order
SET status = 'approved'
WHERE po_number = 'PO-2001'
  AND status = 'draft'
  AND EXISTS (SELECT 1 FROM po_line l WHERE l.po_id = purchase_order.po_id);

\echo '=== 1.5 Стан ПІСЛЯ етапу 1: PO-2001 approved, 2 рядки на 5 100 грн; PO-2002 немає ==='
SELECT po.po_number, s.name AS supplier, po.status,
       COUNT(l.po_line_id) AS lines,
       SUM(l.ordered_qty * l.unit_price) AS total
FROM purchase_order po
JOIN supplier s ON s.supplier_id = po.supplier_id
LEFT JOIN po_line l ON l.po_id = po.po_id
WHERE po.po_number IN ('PO-2001', 'PO-2002')
GROUP BY po.po_number, s.name, po.status;

-- Як допишете своє - запустіть, щоб збереглись результати в докс.
-- === Етап 2: приймання (Єлизавета) =================================

\echo '=== 2.0 Стан ДО: для PO-2001 очікуємо 0 документів приймання ==='
SELECT COUNT(*) AS receipts
FROM receipt AS r
JOIN purchase_order AS po ON po.po_id = r.po_id
WHERE po.po_number = 'PO-2001';

\echo '--- 2.1 Приймаємо всі товари за схваленим PO-2001 - очікуємо INSERT 0 2'

-- Створюємо один документ приймання для всієї поставки.
WITH new_receipt AS (
    INSERT INTO receipt (po_id, received_date)
    SELECT po_id, DATE '2026-12-02'
    FROM purchase_order
    WHERE po_number = 'PO-2001'
      AND status = 'approved'
    RETURNING receipt_id, po_id
)
-- Для кожного товару записуємо, скільки прийняли та скільки відхилили.
INSERT INTO receipt_line (receipt_id, po_line_id, accepted_qty, rejected_qty)
SELECT r.receipt_id, pl.po_line_id, pl.ordered_qty, 0
FROM new_receipt AS r
JOIN po_line AS pl ON pl.po_id = r.po_id;

\echo '=== 2.2 Стан ПІСЛЯ: прийнято 30 пачок паперу і 50 ручок, браку немає ==='
SELECT po.po_number, r.receipt_id, p.sku,
       pl.ordered_qty, rl.accepted_qty, rl.rejected_qty
FROM purchase_order AS po
JOIN receipt AS r ON r.po_id = po.po_id
JOIN receipt_line AS rl ON rl.receipt_id = r.receipt_id
JOIN po_line AS pl ON pl.po_line_id = rl.po_line_id
JOIN product AS p ON p.product_id = pl.product_id
WHERE po.po_number = 'PO-2001'
ORDER BY p.sku;

-- === Етап 3: рахунок, зіставлення, рішення (Анастасія) =============
\echo '=== 3.0 Стан ДО: рахунків за PO-2001 ще немає (очікуємо 0) ==='
SELECT COUNT(*) AS invoices
FROM invoice AS i
JOIN purchase_order po ON po.po_id = i.po_id
WHERE po.po_number = 'PO-2001';

-- Рядки приймання PO-2001
SELECT
      (SELECT rl.receipt_line_id FROM receipt_line rl
      JOIN receipt r ON r.receipt_id = rl.receipt_id
      JOIN purchase_order po ON po.po_id = r.po_id
      JOIN po_line pl ON pl.po_line_id = rl.po_line_id
      JOIN product p ON p.product_id = pl.product_id
      WHERE po.po_number = 'PO-2001' AND p.sku = 'PAPER-A4') AS rl_paper,
      (SELECT rl.receipt_line_id FROM receipt_line rl
      JOIN receipt r ON r.receipt_id = rl.receipt_id
      JOIN purchase_order po ON po.po_id = r.po_id
      JOIN po_line pl ON pl.po_line_id = rl.po_line_id
      JOIN product p ON p.product_id = pl.product_id
      WHERE po.po_number = 'PO-2001' AND p.sku = 'PEN-BLUE') AS rl_pen;
\gset

-- Випадок А: виставлено більше, ніж прийнято
\echo '--- 3.1 Рахунок INV-2001: папір 30 × 150, ручки 55 × 12 (прийнято лише 50) - очікуємо INSERT 0 1, INSERT 0 2'
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date)
SELECT supplier_id, 'INV-2001', po_id, DATE '2026-12-03'
FROM purchase_order
WHERE po_number = 'PO-2001';

INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, v.billed_qty, v.unit_price
FROM (VALUES
    ('PAPER-A4', 30, 150.00),
    ('PEN-BLUE', 55,  12.00)
) AS v (sku, billed_qty, unit_price)
JOIN invoice inv ON inv.invoice_number = 'INV-2001'
JOIN po_line pl ON pl.po_id = inv.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = v.sku;

\echo '--- 3.2 Перевірка ціни INV-2001 - очікуємо 0 рядків з розбіжністю'
SELECT p.sku, pl.unit_price AS po_price, il.unit_price AS invoice_price
FROM invoice inv
JOIN invoice_line il ON il.invoice_id = inv.invoice_id
JOIN po_line pl ON pl.po_line_id = il.po_line_id
JOIN product p ON p.product_id = pl.product_id
WHERE inv.invoice_number = 'INV-2001'
  AND ABS(il.unit_price - pl.unit_price) > pl.unit_price * 0.02;

SELECT
    (SELECT il.invoice_line_id FROM invoice_line il
     JOIN invoice inv ON inv.invoice_id = il.invoice_id
     JOIN po_line pl ON pl.po_line_id = il.po_line_id
     JOIN product p ON p.product_id = pl.product_id
     WHERE inv.invoice_number = 'INV-2001' AND p.sku = 'PAPER-A4') AS il_paper,
    (SELECT il.invoice_line_id FROM invoice_line il
     JOIN invoice inv ON inv.invoice_id = il.invoice_id
     JOIN po_line pl ON pl.po_line_id = il.po_line_id
     JOIN product p ON p.product_id = pl.product_id
     WHERE inv.invoice_number = 'INV-2001' AND p.sku = 'PEN-BLUE') AS il_pen
\gset

\echo '--- 3.3 Зіставлення INV-2001: папір 30 - очікуємо 1 рядок; ручки 55 - очікуємо 0 рядків'
BEGIN;
\set m_invoice_line :il_paper
\set m_receipt_line :rl_paper
\set m_qty 30
\ir match_invoice_line.sql

\set m_invoice_line :il_pen
\set m_receipt_line :rl_pen
\set m_qty 55
\ir match_invoice_line.sql

\echo '--- 3.4 Рішення: очікуємо UPDATE 1'
UPDATE invoice
SET status = 'exception',
    exception_reason = 'Ручки сині: виставлено 55, прийнято 50',
    decided_at = TIMESTAMPTZ '2026-12-03 12:00'
WHERE invoice_number = 'INV-2001'
  AND status = 'registered'
  AND EXISTS (SELECT 1 FROM invoice_line il
              WHERE il.invoice_id = invoice.invoice_id
                AND il.billed_qty > (SELECT COALESCE(SUM(m.matched_qty), 0)
                                     FROM invoice_match m
                                     WHERE m.invoice_line_id = il.invoice_line_id));

\echo '--- 3.5 Знімаємо часткові зіставлення рахунку-винятку - очікуємо DELETE 1'
DELETE FROM invoice_match
WHERE invoice_line_id IN (SELECT il.invoice_line_id
                          FROM invoice_line il
                          JOIN invoice inv ON inv.invoice_id = il.invoice_id
                          WHERE inv.invoice_number = 'INV-2001'
                            AND inv.status = 'exception');
COMMIT;

-- Випадок Б: ціна поза допуском
\echo '--- 3.6 INV-2002 замінює INV-2001: папір 30 × 150, ручки 50 × 13,00 (у PO 12,00) - очікуємо INSERT 0 1, INSERT 0 2, UPDATE 1'
BEGIN;
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date, replaces_invoice_id)
SELECT supplier_id, 'INV-2002', po_id, DATE '2026-12-04', invoice_id
FROM invoice
WHERE invoice_number = 'INV-2001';

INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, v.billed_qty, v.unit_price
FROM (VALUES
    ('PAPER-A4', 30, 150.00),
    ('PEN-BLUE', 50,  13.00)
) AS v (sku, billed_qty, unit_price)
JOIN invoice inv ON inv.invoice_number = 'INV-2002'
JOIN po_line pl ON pl.po_id = inv.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = v.sku;

UPDATE invoice SET status = 'superseded'
WHERE invoice_number = 'INV-2001';
COMMIT;

\echo '--- 3.7 Перевірка ціни INV-2002'
SELECT p.sku, pl.unit_price AS po_price, il.unit_price AS invoice_price
FROM invoice inv
JOIN invoice_line il ON il.invoice_id = inv.invoice_id
JOIN po_line pl ON pl.po_line_id = il.po_line_id
JOIN product p ON p.product_id = pl.product_id
WHERE inv.invoice_number = 'INV-2002'
  AND ABS(il.unit_price - pl.unit_price) > pl.unit_price * 0.02;

\echo '--- 3.8 Рішення: очікуємо UPDATE 1'
UPDATE invoice
SET status = 'exception',
    exception_reason = 'Ручки сині: ціна 13,00 замість 12,00 у PO (понад 2%)',
    decided_at = TIMESTAMPTZ '2026-12-04 12:00'
WHERE invoice_number = 'INV-2002'
  AND status = 'registered'
  AND EXISTS (SELECT 1 FROM invoice_line il
              JOIN po_line pl ON pl.po_line_id = il.po_line_id
              WHERE il.invoice_id = invoice.invoice_id
                AND ABS(il.unit_price - pl.unit_price) > pl.unit_price * 0.02);

-- Успішний сценарій:
\echo '--- 3.9 INV-2003 замінює INV-2002: очікуємо INSERT 0 1, INSERT 0 2, UPDATE 1'
BEGIN;
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date, replaces_invoice_id)
SELECT supplier_id, 'INV-2003', po_id, DATE '2026-12-05', invoice_id
FROM invoice
WHERE invoice_number = 'INV-2002';


INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, v.billed_qty, v.unit_price
FROM (VALUES
    ('PAPER-A4', 30, 150.00),
    ('PEN-BLUE', 50,  12.00)
) AS v (sku, billed_qty, unit_price)
JOIN invoice inv ON inv.invoice_number = 'INV-2003'
JOIN po_line pl  ON pl.po_id = inv.po_id
JOIN product p   ON p.product_id = pl.product_id AND p.sku = v.sku;

UPDATE invoice SET status = 'superseded'
WHERE invoice_number = 'INV-2002';
COMMIT;

\echo '--- 3.10 Перевірка ціни INV-2003 - очікуємо 0 рядків'
SELECT p.sku, pl.unit_price AS po_price, il.unit_price AS invoice_price
FROM invoice inv
JOIN invoice_line il ON il.invoice_id = inv.invoice_id
JOIN po_line pl      ON pl.po_line_id = il.po_line_id
JOIN product p       ON p.product_id = pl.product_id
WHERE inv.invoice_number = 'INV-2003'
  AND ABS(il.unit_price - pl.unit_price) > pl.unit_price * 0.02;

SELECT
    (SELECT il.invoice_line_id FROM invoice_line il
     JOIN invoice inv ON inv.invoice_id = il.invoice_id
     JOIN po_line pl  ON pl.po_line_id = il.po_line_id
     JOIN product p   ON p.product_id = pl.product_id
     WHERE inv.invoice_number = 'INV-2003' AND p.sku = 'PAPER-A4') AS il_paper,
    (SELECT il.invoice_line_id FROM invoice_line il
     JOIN invoice inv ON inv.invoice_id = il.invoice_id
     JOIN po_line pl  ON pl.po_line_id = il.po_line_id
     JOIN product p   ON p.product_id = pl.product_id
     WHERE inv.invoice_number = 'INV-2003' AND p.sku = 'PEN-BLUE') AS il_pen
\gset


\echo '--- 3.11 Зіставлення INV-2003: очікуємо по 1 рядку'
BEGIN;
\set m_invoice_line :il_paper
\set m_receipt_line :rl_paper
\set m_qty 30
\ir match_invoice_line.sql

\set m_invoice_line :il_pen
\set m_receipt_line :rl_pen
\set m_qty 50
\ir match_invoice_line.sql

\echo '--- 3.12 Рішення: очікуємо UPDATE 1'
UPDATE invoice
SET status = 'approved',
    decided_at = TIMESTAMPTZ '2026-12-05 12:00'
WHERE invoice_number = 'INV-2003'
  AND status = 'registered'
  AND NOT EXISTS (SELECT 1 FROM invoice_line il
                  JOIN po_line pl ON pl.po_line_id = il.po_line_id
                  WHERE il.invoice_id = invoice.invoice_id
                    AND ABS(il.unit_price - pl.unit_price) > pl.unit_price * 0.02)
  AND NOT EXISTS (SELECT 1 FROM invoice_line il
                  WHERE il.invoice_id = invoice.invoice_id
                    AND il.billed_qty > (SELECT COALESCE(SUM(m.matched_qty), 0)
                                         FROM invoice_match m
                                         WHERE m.invoice_line_id = il.invoice_line_id));
COMMIT;

-- ---------------------------------------------------------------------

\echo '=== 3.13 Стан після ==='
SELECT i.invoice_number, i.status, r.invoice_number AS replaces,
       i.exception_reason, i.decided_at
FROM invoice i
JOIN purchase_order po ON po.po_id = i.po_id
LEFT JOIN invoice r    ON r.invoice_id = i.replaces_invoice_id
WHERE po.po_number = 'PO-2001'
ORDER BY i.invoice_id;

\echo '=== 3.14 Стан після: залишок 0 ==='
SELECT p.sku, pl.ordered_qty, rl.accepted_qty,
       COALESCE(SUM(m.matched_qty), 0) AS matched,
       rl.accepted_qty - COALESCE(SUM(m.matched_qty), 0) AS not_matched
FROM receipt_line rl
JOIN receipt r         ON r.receipt_id = rl.receipt_id
JOIN purchase_order po ON po.po_id = r.po_id
JOIN po_line pl        ON pl.po_line_id = rl.po_line_id
JOIN product p         ON p.product_id = pl.product_id
LEFT JOIN invoice_match m ON m.receipt_line_id = rl.receipt_line_id
WHERE po.po_number = 'PO-2001'
GROUP BY p.sku, pl.ordered_qty, rl.receipt_line_id, rl.accepted_qty
ORDER BY p.sku;

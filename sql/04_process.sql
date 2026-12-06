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
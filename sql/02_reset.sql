-- =====================================================================
-- 02_reset.sql — демо-дані.
-- Виконується автоматично після схеми на першому старті,
-- а також вручну, щоб повернути дані до початкового стану.
-- Перед запуском завершіть відкриті транзакції в інших підключеннях.
-- Запуск: docker compose exec -T db sh -c "psql -X -U student -d procurement -f /project-sql/02_reset.sql"
-- =====================================================================
BEGIN;
SET LOCAL lock_timeout = '3s';

-- 1. Очистити таблиці й скинути лічильники id
--(Додайте сюди свої таблиці через кому)
TRUNCATE supplier, product, purchase_order, po_line, 
         receipt, receipt_line,
         invoice, invoice_line, invoice_match 
         RESTART IDENTITY CASCADE;

-- 2. Вставити демо-дані в порядку залежностей (спочатку батьківські таблиці):
-- INSERT INTO supplier (...) VALUES (...);

-- === Етап 1: замовлення ==================================

-- Постачальники (назви й коди ЄДРПОУ вигадані)
INSERT INTO supplier (edrpou, name, is_active) VALUES
    ('31732048', 'ТОВ «Альфа Офіс»', true),
    ('20123316', 'ТОВ «Бета Постач»', true),
    ('36496156', 'ТОВ «Канцелярія Плюс»', true),
    ('13240447', 'ТОВ «Принт Сервіс»', true),
    ('14861116', 'ТОВ «Кава Трейд»', true),
    ('45962432', 'ТОВ «Чистий Офіс»', true),
    ('16316960', 'ФОП Гамма', false);  -- більше не співпрацюємо

-- Товари
INSERT INTO product (sku, name, unit) VALUES
    ('PAPER-A4', 'Папір A4, 500 арк.', 'пачка'),
    ('PAPER-A3', 'Папір A3, 500 арк.', 'пачка'),
    ('PEN-BLUE', 'Ручка синя', 'шт'),
    ('PEN-BLACK', 'Ручка чорна', 'шт'),
    ('STAPLER', 'Степлер', 'шт'),
    ('FOLDER-A4', 'Папка-реєстратор A4', 'шт'),
    ('TONER-HP', 'Картридж HP 85A', 'шт'),
    ('TONER-CAN', 'Картридж Canon 725', 'шт'),
    ('COFFEE-1', 'Кава зернова, 1 кг', 'кг'),
    ('SUGAR-1', 'Цукор, 1 кг', 'кг'),
    ('SOAP-5L', 'Рідке мило, 5 л', 'шт'),
    ('TOWEL-PK', 'Паперові рушники', 'пачка');

-- Замовлення (шапки): постачальника шукаємо за ЄДРПОУ
INSERT INTO purchase_order (po_number, supplier_id, status, order_date)
SELECT v.po_number, s.supplier_id, v.status, v.order_date::date
FROM (VALUES
    ('PO-1001', '31732048', 'approved', '2026-11-03'),  -- успішний сценарій
    ('PO-1002', '31732048', 'approved', '2026-11-10'),  -- часткова поставка, брак
    ('PO-1003', '14861116', 'approved', '2026-11-12'),  -- розходження ціни в рахунку
    ('PO-1004', '20123316', 'draft', '2026-11-20'),  -- чернетка: приймати не можна
    ('PO-1005', '36496156', 'approved', '2026-11-14'),
    ('PO-1006', '13240447', 'approved', '2026-11-17'),
    ('PO-1007', '45962432', 'approved', '2026-11-21'),
    ('PO-1008', '36496156', 'closed', '2026-10-06'),  -- завершене
    ('PO-1009', '20123316', 'cancelled', '2026-10-15'),  -- скасоване
    ('PO-1010', '16316960', 'closed', '2026-09-02')   -- старе PO неактивного постачальника
) AS v (po_number, edrpou, status, order_date)
JOIN supplier s ON s.edrpou = v.edrpou;

-- Рядки замовлень: PO шукаємо за номером, товар - за артикулом
INSERT INTO po_line (po_id, product_id, ordered_qty, unit_price)
SELECT po.po_id, p.product_id, v.qty, v.price
FROM (VALUES
    ('PO-1001', 'PAPER-A4', 20, 150.00),
    ('PO-1001', 'PEN-BLUE', 100, 12.00),
    ('PO-1002', 'STAPLER', 10, 320.00),
    ('PO-1002', 'TONER-HP', 5, 1850.00),
    ('PO-1002', 'FOLDER-A4', 30, 85.00),
    ('PO-1003', 'COFFEE-1', 8, 640.00),
    ('PO-1003', 'SUGAR-1', 10, 42.50),
    ('PO-1004', 'PAPER-A4', 50, 145.00),
    ('PO-1005', 'PEN-BLACK', 200, 11.50),
    ('PO-1005', 'PAPER-A3', 10, 310.00),
    ('PO-1005', 'FOLDER-A4', 40, 82.00),
    ('PO-1006', 'TONER-HP', 4, 1820.00),
    ('PO-1006', 'TONER-CAN', 6, 1540.00),
    ('PO-1007', 'SOAP-5L', 12, 265.00),
    ('PO-1007', 'TOWEL-PK', 60, 38.00),
    ('PO-1008', 'PAPER-A4', 40, 148.00),
    ('PO-1008', 'STAPLER', 5, 315.00),
    ('PO-1009', 'PEN-BLUE', 300, 11.00),
    ('PO-1010', 'COFFEE-1', 5, 610.00)
) AS v (po_number, sku, qty, price)
JOIN purchase_order po ON po.po_number = v.po_number
JOIN product p ON p.sku = v.sku;

-- === Етап 2: приймання (Учасник 2) ===================================
-- Документи приймання для трьох поставок.
INSERT INTO receipt (po_id, received_date)
SELECT po.po_id, v.received_date
FROM (VALUES
    ('PO-1010', DATE '2026-09-09'),
    ('PO-1008', DATE '2026-10-13'),
    ('PO-1005', DATE '2026-11-18')
) AS v (po_number, received_date)
JOIN purchase_order AS po ON po.po_number = v.po_number;

-- У цих трьох поставках склад прийняв усі замовлені одиниці.
INSERT INTO receipt_line (receipt_id, po_line_id, accepted_qty, rejected_qty)
SELECT r.receipt_id, pl.po_line_id, pl.ordered_qty, 0
FROM receipt AS r
JOIN purchase_order AS po ON po.po_id = r.po_id
JOIN po_line AS pl ON pl.po_id = r.po_id
WHERE po.po_number IN ('PO-1010', 'PO-1008', 'PO-1005');

-- === Етап 3: рахунки й зіставлення (Учасник 3) =======================
-- Рахунки (шапки). Постачальника беремо з самого PO
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date,
                     status, exception_reason, decided_at)
SELECT po.supplier_id, v.invoice_number, po.po_id, v.invoice_date::date,
       v.status, v.exception_reason, v.decided_at::timestamptz
FROM (VALUES
    ('INV-0910', 'PO-1010', '2026-09-10', 'approved',   NULL, '2026-09-12 10:00'),
    ('INV-1014', 'PO-1008', '2026-10-14', 'approved',   NULL, '2026-10-15 09:30'),
    ('INV-1119', 'PO-1005', '2026-11-19', 'superseded',
        'Ціна паперу A3 330.00 не збігається з PO (310.00)', '2026-11-19 14:00'),
    ('INV-1124', 'PO-1006', '2026-11-24', 'registered', NULL, NULL)  -- чекає перевірки
) AS v (invoice_number, po_number, invoice_date, status, exception_reason, decided_at)
JOIN purchase_order po ON po.po_number = v.po_number;

-- Виправлений рахунок INV-1121 замінює помилковий INV-1119
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date,
                     replaces_invoice_id, status, decided_at)
SELECT orig.supplier_id, 'INV-1121', orig.po_id, DATE '2026-11-21',
       orig.invoice_id, 'approved', TIMESTAMPTZ '2026-11-21 15:00'
FROM invoice orig
WHERE orig.invoice_number = 'INV-1119';

-- Рядки рахунків. Рядок PO шукаємо лише в межах PO цього рахунку + за артикулом
INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, v.billed_qty, v.unit_price
FROM (VALUES
    ('INV-0910', 'COFFEE-1',    5,  610.00),
    ('INV-1014', 'PAPER-A4',   40,  148.00),
    ('INV-1014', 'STAPLER',     5,  315.00),
    ('INV-1119', 'PEN-BLACK', 200,   11.50),
    ('INV-1119', 'PAPER-A3',   10,  330.00),  -- завищена ціна (у PO 310.00)
    ('INV-1119', 'FOLDER-A4',  40,   82.00),
    ('INV-1121', 'PEN-BLACK', 200,   11.50),
    ('INV-1121', 'PAPER-A3',   10,  310.00),  -- виправлено
    ('INV-1121', 'FOLDER-A4',  40,   82.00),
    ('INV-1124', 'TONER-HP',    4, 1820.00),
    ('INV-1124', 'TONER-CAN',   6, 1540.00)
) AS v (invoice_number, sku, billed_qty, unit_price)
JOIN invoice inv ON inv.invoice_number = v.invoice_number
JOIN po_line pl  ON pl.po_id = inv.po_id
JOIN product p   ON p.product_id = pl.product_id AND p.sku = v.sku;

-- Зіставлення для схвалених рахунків
INSERT INTO invoice_match (invoice_line_id, receipt_line_id, po_line_id, matched_qty)
SELECT inv_line.invoice_line_id, rcpt_line.receipt_line_id, inv_line.po_line_id, inv_line.billed_qty
FROM invoice inv
JOIN invoice_line inv_line  ON inv_line.invoice_id = inv.invoice_id
JOIN receipt_line rcpt_line ON rcpt_line.po_line_id = inv_line.po_line_id
WHERE inv.invoice_number IN ('INV-0910', 'INV-1014', 'INV-1121');


COMMIT;

SELECT 'reset complete' AS operation,
       (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines,
       (SELECT COUNT(*) FROM receipt)      AS receipts,
       (SELECT COUNT(*) FROM receipt_line) AS receipt_lines,
       (SELECT COUNT(*) FROM invoice)        AS invoices,
       (SELECT COUNT(*) FROM invoice_line)   AS invoice_lines,
       (SELECT COUNT(*) FROM invoice_match)  AS invoice_matches;

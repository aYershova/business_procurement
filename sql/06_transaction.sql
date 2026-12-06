-- =====================================================================
-- 06_transaction.sql — демонстрація COMMIT і ROLLBACK під час приймання товару.
--
-- Кроки 1–7 виконуються по черзі в одній вкладці Query Tool у базі procurement.
-- Перед запуском тестові ID 1001 і 1002 мають бути вільними в таблицях
-- receipt і receipt_line. Ці ID задано вручну. Лічильник identity при цьому
-- не пересувається, тому згодом може повторно видати зайнятий номер.
--
-- Кроки 1–3. COMMIT зберігає документ приймання №1001 і його позицію №1001.
-- Кроки 4–7. На кроці 6 від’ємна кількість спричиняє очікувану помилку CHECK.
-- Після неї окремо виконується ROLLBACK із кроку 7, а потім фінальний SELECT.
-- Очікуваний результат для поставки №1002 — 0 документів і 0 позицій.
--
-- Збережена позиція №1001 потрібна для тесту конкурентного доступу T1/T2.
-- Після завершення цього тесту 02_reset.sql повертає базу до початкових демо-даних.
-- =====================================================================

-- Приймання товару за схваленим замовленням PO-1002.
-- За цим замовленням замовлено 10 степлерів (STAPLER).

-- 1. Стан до тесту COMMIT: очікуємо 0 документів і 0 позицій.
SELECT
    (SELECT COUNT(*) FROM receipt WHERE receipt_id = 1001) AS receipts,
    (SELECT COUNT(*) FROM receipt_line WHERE receipt_line_id = 1001) AS lines;

-- 2. Успішне приймання. Привезли 6 одиниць:
-- 5 прийняли, 1 відхилили через пошкодження.
BEGIN;

INSERT INTO receipt (receipt_id, po_id, received_date)
VALUES (
    1001,
    (SELECT po_id FROM purchase_order
     WHERE po_number = 'PO-1002' AND status = 'approved'),
    CURRENT_DATE
);

INSERT INTO receipt_line (
    receipt_line_id, receipt_id, po_line_id,
    accepted_qty, rejected_qty, reject_reason
)
VALUES (
    1001, 1001,
    (SELECT pl.po_line_id
     FROM receipt AS r
     JOIN po_line AS pl ON pl.po_id = r.po_id
     JOIN product AS p ON p.product_id = pl.product_id
     WHERE r.receipt_id = 1001 AND p.sku = 'STAPLER'),
    5, 1, 'Пошкодження'
);

COMMIT;

-- 3. Стан після COMMIT. Очікуємо один рядок із кількостями 5 і 1.
SELECT r.receipt_id, r.po_id, rl.po_line_id,
       rl.accepted_qty, rl.rejected_qty, rl.reject_reason
FROM receipt AS r
JOIN receipt_line AS rl ON rl.receipt_id = r.receipt_id
WHERE r.receipt_id = 1001;

-- 4. Стан до тесту ROLLBACK: очікуємо 0 документів і 0 позицій.
SELECT
    (SELECT COUNT(*) FROM receipt WHERE receipt_id = 1002) AS receipts,
    (SELECT COUNT(*) FROM receipt_line WHERE receipt_line_id = 1002) AS lines;

-- 5. Починаємо інше приймання. Документ №1002 успішно створюється
-- всередині транзакції. RETURNING показує його ID.
BEGIN;

INSERT INTO receipt (receipt_id, po_id, received_date)
VALUES (
    1002,
    (SELECT po_id FROM purchase_order
     WHERE po_number = 'PO-1002' AND status = 'approved'),
    CURRENT_DATE
)
RETURNING receipt_id;

-- 6. Окремо виконуємо та вводимо -1 у прийняту кількість.
-- Очікуємо помилку CHECK.
INSERT INTO receipt_line (
    receipt_line_id, receipt_id, po_line_id, accepted_qty, rejected_qty
)
VALUES (
    1002, 1002,
    (SELECT pl.po_line_id
     FROM receipt AS r
     JOIN po_line AS pl ON pl.po_id = r.po_id
     JOIN product AS p ON p.product_id = pl.product_id
     WHERE r.receipt_id = 1002 AND p.sku = 'STAPLER'),
    -1, 0
);

-- 7. Скасовуємо транзакцію для поставки №1002.
-- Очікуємо 0 документів і 0 позицій для цієї поставки.

ROLLBACK;

SELECT
    (SELECT COUNT(*) FROM receipt WHERE receipt_id = 1002) AS receipts,
    (SELECT COUNT(*) FROM receipt_line WHERE receipt_id = 1002) AS lines;
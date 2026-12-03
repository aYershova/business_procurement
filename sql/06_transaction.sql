-- Приймання товару за схваленим замовленням №1.
-- Позиція замовлення №3: замовлено 10 одиниць.

-- 1. Стан до тесту COMMIT: очікуємо 0 документів і 0 позицій.
SELECT
    (SELECT COUNT(*) FROM receipt WHERE receipt_id = 1001) AS receipts,
    (SELECT COUNT(*) FROM receipt_line WHERE receipt_line_id = 1001) AS lines;

-- 2. Успішне приймання. Привезли 6 одиниць:
-- 5 прийняли, 1 відхилили через пошкодження.
BEGIN;

INSERT INTO receipt (receipt_id, po_id, received_date)
VALUES (1001, 1, CURRENT_DATE);

INSERT INTO receipt_line (
    receipt_line_id, receipt_id, po_line_id,
    accepted_qty, rejected_qty, reject_reason
)
VALUES (1001, 1001, 3, 5, 1, 'Пошкодження');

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
VALUES (1002, 1, CURRENT_DATE)
RETURNING receipt_id;

-- 6. Окремо виконуємо та вводимо -1 у прийняту кількість.
-- Очікуємо помилку CHECK.
INSERT INTO receipt_line (
    receipt_line_id, receipt_id, po_line_id, accepted_qty, rejected_qty
)
VALUES (1002, 1002, 3, -1, 0);

-- 7. Скасовуємо транзакцію для поставки №1002.
-- Очікуємо 0 документів і 0 позицій для цієї поставки.

ROLLBACK;

SELECT
    (SELECT COUNT(*) FROM receipt WHERE receipt_id = 1002) AS receipts,
    (SELECT COUNT(*) FROM receipt_line WHERE receipt_id = 1002) AS lines;
-- =====================================================================
-- 03_rules_checks.sql — перевірки бізнес-правил
--
-- Кожна перевірка НАВМИСНО порушує правило і показує, що база (або
-- умовна операція) його не пропускає. Жоден рядок не має додатися.
--
-- Запуск (без ON_ERROR_STOP, бо помилки тут очікувані):
--   docker compose exec -T db sh -c "psql -X -U student -d procurement -f /project-sql/03_rules_checks.sql 2>&1"
-- Запуск для збереження текстового файлу: 
-- docker compose exec -T db sh -c "psql -X -U student -d procurement -f /project-sql/03_rules_checks.sql 2>&1" > docs/rules_checks_output.txt
--
-- Перед запуском дані мають бути в початковому стані (02_reset.sql).
-- =====================================================================

\echo '=== Стан ДО перевірок (очікуємо 7 / 12 / 10 / 19 / 5 / 11 / 6) ==='
SELECT (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines,
       (SELECT COUNT(*) FROM invoice)        AS invoices,
       (SELECT COUNT(*) FROM invoice_line)   AS invoice_lines,
       (SELECT COUNT(*) FROM invoice_match)  AS invoice_matches;


-- =====================================================================
-- Етап 1: замовлення
-- =====================================================================

-- Постачальник ----------------------------------------------------

\echo '--- 1. Дубль ЄДРПОУ - очікуємо помилку supplier_edrpou_uq'
INSERT INTO supplier (edrpou, name) VALUES ('31732048', 'Дубль Альфи');

\echo '--- 2. ЄДРПОУ не з 8 цифр - очікуємо помилку supplier_edrpou_format'
INSERT INTO supplier (edrpou, name) VALUES ('12AB', 'Неправильний код');

-- Товар -----------------------------------------------------------

\echo '--- 3. Порожня одиниця виміру - очікуємо помилку product_unit_not_blank'
INSERT INTO product (sku, name, unit) VALUES ('EMPTY-UNIT', 'Без одиниці', '   ');

-- Замовлення ------------------------------------------------------

\echo '--- 4. Дубль номера PO - очікуємо помилку purchase_order_number_uq'
INSERT INTO purchase_order (po_number, supplier_id) VALUES ('PO-1001', 1);

\echo '--- 5. Невідомий статус PO - очікуємо помилку purchase_order_status_chk'
INSERT INTO purchase_order (po_number, supplier_id, status) VALUES ('PO-2001', 1, 'sent');

\echo '--- 6. Неіснуючий постачальник - очікуємо помилку purchase_order_supplier_id_fkey'
INSERT INTO purchase_order (po_number, supplier_id) VALUES ('PO-2002', 999);

-- --- Рядок замовлення ------------------------------------------------

\echo '--- 7. Кількість 0 - очікуємо помилку po_line_qty_positive'
INSERT INTO po_line (po_id, product_id, ordered_qty, unit_price) VALUES (1, 1, 0, 150.00);

\echo '--- 8. Від''ємна ціна - очікуємо помилку po_line_price_positive'
INSERT INTO po_line (po_id, product_id, ordered_qty, unit_price) VALUES (1, 1, 5, -10.00);

-- Бізнес-правило: PO лише для активного постачальника ------------
-- Забезпечується умовним INSERT (AND s.is_active), а не обмеженням бази.

\echo '--- 9а. Активний постачальник (Альфа Офіс) - очікуємо 1 рядок; потім ROLLBACK'
BEGIN;
INSERT INTO purchase_order (po_number, supplier_id)
SELECT 'PO-2004', s.supplier_id
FROM supplier s
WHERE s.edrpou = '31732048'
  AND s.is_active
RETURNING po_id, po_number, status;
ROLLBACK;

\echo '--- 9б. Неактивний постачальник (ФОП Гамма) - очікуємо 0 рядків, PO не створено'
INSERT INTO purchase_order (po_number, supplier_id)
SELECT 'PO-2003', s.supplier_id
FROM supplier s
WHERE s.edrpou = '16316960'
  AND s.is_active
RETURNING po_id, po_number, status;


-- =====================================================================
-- Етап 2: приймання (Учасник 2)
-- =====================================================================

\echo '=== Стан ДО перевірок приймання ==='
SELECT (SELECT COUNT(*) FROM receipt) AS receipts,
       (SELECT COUNT(*) FROM receipt_line) AS receipt_lines;

-- Знаходимо степлер у схваленому замовленні PO-1002.
-- Зберігаємо обидва ID для перевірок 10–13.
BEGIN;

SELECT po.po_id AS test_po_id,
       pl.po_line_id AS test_po_line_id
FROM purchase_order AS po
JOIN po_line AS pl ON pl.po_id = po.po_id
JOIN product AS p ON p.product_id = pl.product_id
WHERE po.po_number = 'PO-1002'
  AND po.status = 'approved'
  AND p.sku = 'STAPLER'
\gset

-- Створюємо один документ приймання для всіх чотирьох перевірок.
INSERT INTO receipt (po_id, received_date)
VALUES (:test_po_id, CURRENT_DATE)
RETURNING receipt_id AS test_receipt_id
\gset

\echo '--- 10. Прийнято -1. Очікуємо receipt_line_accepted_qty_nonnegative'
SAVEPOINT test_accepted_qty;

INSERT INTO receipt_line
    (receipt_id, po_line_id, accepted_qty, rejected_qty, reject_reason)
VALUES (:test_receipt_id, :test_po_line_id, -1, 1, 'Пошкодження');

ROLLBACK TO SAVEPOINT test_accepted_qty;

\echo '--- 11. Відхилено -1. Очікуємо receipt_line_rejected_qty_nonnegative'
SAVEPOINT test_rejected_qty;

INSERT INTO receipt_line
    (receipt_id, po_line_id, accepted_qty, rejected_qty)
VALUES (:test_receipt_id, :test_po_line_id, 5, -1);

ROLLBACK TO SAVEPOINT test_rejected_qty;

\echo '--- 12. Прийнято 0 і відхилено 0. Очікуємо receipt_line_has_units'
SAVEPOINT test_empty_line;

INSERT INTO receipt_line
    (receipt_id, po_line_id, accepted_qty, rejected_qty)
VALUES (:test_receipt_id, :test_po_line_id, 0, 0);

ROLLBACK TO SAVEPOINT test_empty_line;

\echo '--- 13. Є брак без причини. Очікуємо receipt_line_rejection_has_reason'
SAVEPOINT test_reject_reason;

INSERT INTO receipt_line
    (receipt_id, po_line_id, accepted_qty, rejected_qty, reject_reason)
VALUES (:test_receipt_id, :test_po_line_id, 5, 1, NULL);

ROLLBACK TO SAVEPOINT test_reject_reason;

-- Прибираємо тестовий документ приймання.
ROLLBACK;

\echo '=== Стан ПІСЛЯ перевірок приймання ==='
SELECT (SELECT COUNT(*) FROM receipt) AS receipts,
       (SELECT COUNT(*) FROM receipt_line) AS receipt_lines;

-- =====================================================================
-- Етап 3: рахунки й зіставлення (Учасник 3)
-- =====================================================================
\echo '--- 14. Дубль рахунку - очікуємо помилку invoice_supplier_number_uq'
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date)
SELECT supplier_id, invoice_number, po_id, DATE '2026-11-30'
FROM invoice
WHERE invoice_number = 'INV-1014';

\echo '--- 15. Той самий номер від іншого постачальника - очікуємо 1 рядок, потім ROLLBACK'
BEGIN;
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date)
SELECT po.supplier_id, 'INV-1014', po.po_id, DATE '2026-11-30'
FROM purchase_order po
WHERE po.po_number = 'PO-1006'
RETURNING invoice_id, invoice_number, status;
ROLLBACK;

\echo '--- 16. Невідомий статус рахунку - очікуємо помилку invoice_status_chk'
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date, status)
SELECT po.supplier_id, 'INV-TEST-14', po.po_id, DATE '2026-11-30', 'paid'
FROM purchase_order po
WHERE po.po_number = 'PO-1007';

\echo '--- 17. Виняток без причини - очікуємо помилку invoice_exception_has_reason'
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date, status, decided_at)
SELECT po.supplier_id, 'INV-TEST-15', po.po_id, DATE '2026-11-30', 
       'exception', TIMESTAMPTZ '2026-11-30 12:00'
FROM purchase_order po
WHERE po.po_number = 'PO-1007';

\echo '--- 18. Схвалено без часу рішення - очікуємо помилку invoice_decision_has_time'
INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date, status)
SELECT po.supplier_id, 'INV-TEST-16', po.po_id, DATE '2026-11-30', 'approved'
FROM purchase_order po
WHERE po.po_number = 'PO-1007';

--- Рядок рахунку ------------------------------------------------------
\echo '--- 19. Кількість 0 - очікуємо помилку invoice_line_qty_positive'
INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, 0, 1820.00
FROM invoice inv
JOIN po_line pl ON pl.po_id = inv.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = 'TONER-HP'
WHERE inv.invoice_number = 'INV-1124';

\echo '--- 20. Від''ємна ціна - очікуємо помилку invoice_line_price_positive'
INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, 1, -50.00
FROM invoice inv
JOIN po_line pl ON pl.po_id = inv.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = 'TONER-HP'
WHERE inv.invoice_number = 'INV-1124';

\echo '--- 21. Дубль рядка PO в одному рахунку - очікуємо помилку invoice_line_po_line_uq'
INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, 1, 1820.00
FROM invoice inv
JOIN po_line pl ON pl.po_id = inv.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = 'TONER-HP'
WHERE inv.invoice_number = 'INV-1124';

--- Зіставлення ---------------------------------------------------------
\echo '--- 22. Зіставлення рядків різних рядків PO - очікуємо помилку invoice_match_receipt_line_fk, потім ROLLBACK'
BEGIN;
-- тестова поставка №9001 за PO-1005 (існує лише в межах цієї транзакції)
INSERT INTO receipt (receipt_id, po_id, received_date)
SELECT 9001, po_id, DATE '2026-11-20'
FROM purchase_order
WHERE po_number = 'PO-1005';

-- рядок поставки №9001: прийнято 10 пачок паперу A3
INSERT INTO receipt_line (receipt_line_id, receipt_id, po_line_id, accepted_qty)
SELECT 9001, 9001, pl.po_line_id, 10
FROM po_line pl
JOIN purchase_order po ON po.po_id = pl.po_id
JOIN product p ON p.product_id = pl.product_id
WHERE po.po_number = 'PO-1005' AND p.sku = 'PAPER-A3';

-- рядок рахунку INV-1121 за РУЧКИ намагаємось зіставити з поставкою ПАПЕРУ №9001
INSERT INTO invoice_match (invoice_line_id, receipt_line_id, po_line_id, matched_qty)
SELECT il.invoice_line_id, 9001, il.po_line_id, 1
FROM invoice_line il
JOIN invoice i ON i.invoice_id = il.invoice_id
JOIN po_line pl ON pl.po_line_id = il.po_line_id
JOIN product p ON p.product_id = pl.product_id
WHERE i.invoice_number = 'INV-1121' AND p.sku = 'PEN-BLACK';
ROLLBACK;

-- Кількість у зіставленні: процедура match_invoice_line.sql 
\echo '=== Підготовка 23–26: тестове приймання за PO-1006 і тестовий рахунок (усе скасується ROLLBACK) ==='
BEGIN;

INSERT INTO receipt (po_id, received_date)
SELECT po_id, DATE '2026-11-22'
FROM purchase_order
WHERE po_number = 'PO-1006'
RETURNING receipt_id AS t_receipt_id
\gset

INSERT INTO receipt_line (receipt_id, po_line_id, accepted_qty, rejected_qty, reject_reason)
SELECT :t_receipt_id, pl.po_line_id, v.accepted_qty, v.rejected_qty, v.reject_reason
FROM (VALUES
     ('TONER-HP', 3, 1, 'Пошкоджено при доставці'),
     ('TONER-CAN', 6, 0, NULL)
) AS v(sku, accepted_qty, rejected_qty, reject_reason)
JOIN purchase_order po ON po.po_number = 'PO-1006'
JOIN po_line pl ON pl.po_id = po.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = v.sku;

INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date)
SELECT supplier_id, 'INV-TEST-25', po_id, DATE '2026-11-25'
FROM purchase_order
WHERE po_number = 'PO-1006';

INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id, pl.po_line_id, 2, 1540.00
FROM invoice inv
JOIN po_line pl ON pl.po_id = inv.po_id
JOIN product p ON p.product_id = pl.product_id AND p.sku = 'TONER-CAN'
WHERE inv.invoice_number = 'INV-TEST-25';

--- id потрібних рядків
SELECT
      (SELECT il.invoice_line_id FROM invoice_line il
     JOIN invoice inv ON inv.invoice_id = il.invoice_id
     JOIN po_line pl  ON pl.po_line_id = il.po_line_id
     JOIN product p   ON p.product_id = pl.product_id
     WHERE inv.invoice_number = 'INV-1124' AND p.sku = 'TONER-HP')    AS inv_hp,
    (SELECT il.invoice_line_id FROM invoice_line il
     JOIN invoice inv ON inv.invoice_id = il.invoice_id
     JOIN po_line pl  ON pl.po_line_id = il.po_line_id
     JOIN product p   ON p.product_id = pl.product_id
     WHERE inv.invoice_number = 'INV-TEST-25' AND p.sku = 'TONER-CAN') AS inv_test_can,
    (SELECT rl.receipt_line_id FROM receipt_line rl
     JOIN po_line pl ON pl.po_line_id = rl.po_line_id
     JOIN product p  ON p.product_id = pl.product_id
     WHERE rl.receipt_id = :t_receipt_id AND p.sku = 'TONER-HP')       AS rcpt_hp,
    (SELECT rl.receipt_line_id FROM receipt_line rl
     JOIN po_line pl ON pl.po_line_id = rl.po_line_id
     JOIN product p  ON p.product_id = pl.product_id
     WHERE rl.receipt_id = :t_receipt_id AND p.sku = 'TONER-CAN')      AS rcpt_can
\gset

\echo '--- 23. Зіставити 4 шт, а прийнято лише 3 - очікуємо 0 рядків'
\set m_invoice_line :inv_hp
\set m_receipt_line :rcpt_hp
\set m_qty 4
\ir match_invoice_line.sql

\echo '--- 24. Зіставити 3 шт - вміщається в обидва залишки, очікуємо 1 рядок'
\set m_qty 3
\ir match_invoice_line.sql

\echo '--- 25. Зіставити 3 шт, а виставлено лише 2 - очікуємо 0 рядків'
\set m_invoice_line :inv_test_can
\set m_receipt_line :rcpt_can
\set m_qty 3
\ir match_invoice_line.sql

\echo '--- 26. Ще 1 шт до INV-1124 HP: прийняте вже зіставлене повністю - очікуємо 0 рядків'
\set m_invoice_line :inv_hp
\set m_receipt_line :rcpt_hp
\set m_qty 1
\ir match_invoice_line.sql

ROLLBACK;


-- =====================================================================
\echo '=== Стан ПІСЛЯ перевірок (має збігатися зі станом ДО: 7 / 12 / 10 / 19 / 5 / 11 / 6) ==='
SELECT (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines,
       (SELECT COUNT(*) FROM invoice)        AS invoices,
       (SELECT COUNT(*) FROM invoice_line)   AS invoice_lines,
       (SELECT COUNT(*) FROM invoice_match)  AS invoice_matches;
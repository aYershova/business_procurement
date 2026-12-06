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

\echo '=== Стан ДО перевірок (очікуємо 7 / 12 / 10 / 19) ==='
SELECT (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines;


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

-- Треба буде ще зробити октемий текстовий файл з результатами цих перевірок для наочності 

-- =====================================================================
\echo '=== Стан ПІСЛЯ перевірок (має збігатися зі станом ДО: 7 / 12 / 10 / 19) ==='
SELECT (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines;
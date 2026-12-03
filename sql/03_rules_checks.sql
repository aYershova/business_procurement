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
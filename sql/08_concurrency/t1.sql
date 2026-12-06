-- Перед тестом має існувати позиція приймання №1001 для степлерів (STAPLER)
-- із замовлення PO-1002. Прийнято 5 одиниць, зіставлено 0.
-- Для цієї самої позиції замовлення потрібні два рядки рахунків:
-- TEST-1001-A на 4 одиниці та TEST-1001-B на 3 одиниці.

-- Крок 0. Підготувати два тестові рахунки для приймання №1001.
-- Виконати цей блок окремо, до початку тесту T1/T2.
BEGIN;

INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date)
SELECT po.supplier_id, t.invoice_number, po.po_id, CURRENT_DATE
FROM receipt_line AS rl
JOIN receipt AS r ON r.receipt_id = rl.receipt_id
JOIN purchase_order AS po ON po.po_id = r.po_id
CROSS JOIN (VALUES ('TEST-1001-A'), ('TEST-1001-B')) AS t(invoice_number)
WHERE rl.receipt_line_id = 1001
ON CONFLICT (supplier_id, invoice_number) DO NOTHING;

INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT i.invoice_id, pl.po_line_id, t.qty, pl.unit_price
FROM receipt_line AS rl
JOIN receipt AS r ON r.receipt_id = rl.receipt_id
JOIN po_line AS pl ON pl.po_line_id = rl.po_line_id AND pl.po_id = r.po_id
JOIN purchase_order AS po ON po.po_id = r.po_id
JOIN invoice AS i ON i.po_id = po.po_id AND i.supplier_id = po.supplier_id
JOIN (VALUES ('TEST-1001-A', 4), ('TEST-1001-B', 3)) AS t(invoice_number, qty)
  ON t.invoice_number = i.invoice_number
WHERE rl.receipt_line_id = 1001
ON CONFLICT (invoice_id, po_line_id) DO NOTHING;

COMMIT;

-- Крок 1. У першій вкладці виділити (Т1) й виконати від BEGIN до RETURNING.
BEGIN ISOLATION LEVEL READ COMMITTED;

SELECT receipt_line_id, accepted_qty
FROM receipt_line
WHERE receipt_line_id = 1001
FOR UPDATE;

-- Зараховуємо 4 одиниці до рахунку A, якщо залишку вистачає.
INSERT INTO invoice_match (invoice_line_id, receipt_line_id, po_line_id, matched_qty)
SELECT il.invoice_line_id, rl.receipt_line_id, il.po_line_id, il.billed_qty
FROM receipt_line AS rl
JOIN receipt AS r ON r.receipt_id = rl.receipt_id
JOIN invoice AS i ON i.po_id = r.po_id
JOIN invoice_line AS il ON il.invoice_id = i.invoice_id
                       AND il.po_line_id = rl.po_line_id
WHERE rl.receipt_line_id = 1001
  AND i.invoice_number = 'TEST-1001-A'
  AND rl.accepted_qty - (
      SELECT COALESCE(SUM(m.matched_qty), 0)
      FROM invoice_match AS m
      WHERE m.receipt_line_id = rl.receipt_line_id
  ) >= il.billed_qty
RETURNING invoice_line_id, receipt_line_id, matched_qty;

-- Очікуємо 1 рядок із matched_qty = 4.
-- Залишити транзакцію відкритою. Перейти до кроку 2 у t2.sql.

-- Крок 3. Коли T2 почне чекати, виконати лише цю команду.
COMMIT;
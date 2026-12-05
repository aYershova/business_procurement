-- Перед тестом має існувати рядок приймання №1001:
-- прийнято 5 одиниць, зіставлено 0.
-- Для замовлення №1, позиції №3 підготовлено два рахунки:
-- TEST-1001-A на 4 одиниці та TEST-1001-B на 3 одиниці.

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
-- Крок 2. У другій вкладці (Т2) виділити й виконати від BEGIN до FOR UPDATE.
BEGIN ISOLATION LEVEL READ COMMITTED;

SELECT receipt_line_id, accepted_qty
FROM receipt_line
WHERE receipt_line_id = 1001
FOR UPDATE;

-- T2 чекає. Перейти в першу вкладку й виконати крок 3.
-- Після COMMIT у T1 цей SELECT поверне 1001 і 5.
-- 5 означає, скільки прийняли на склад.

-- Крок 4. У другій вкладці спробувати зарахувати 3 одиниці до рахунку B.
INSERT INTO invoice_match (invoice_line_id, receipt_line_id, po_line_id, matched_qty)
SELECT il.invoice_line_id, rl.receipt_line_id, il.po_line_id, il.billed_qty
FROM receipt_line AS rl
JOIN receipt AS r ON r.receipt_id = rl.receipt_id
JOIN invoice AS i ON i.po_id = r.po_id
JOIN invoice_line AS il ON il.invoice_id = i.invoice_id
                       AND il.po_line_id = rl.po_line_id
WHERE rl.receipt_line_id = 1001
  AND i.invoice_number = 'TEST-1001-B'
  AND rl.accepted_qty - (
      SELECT COALESCE(SUM(m.matched_qty), 0)
      FROM invoice_match AS m
      WHERE m.receipt_line_id = rl.receipt_line_id
  ) >= il.billed_qty
RETURNING invoice_line_id, receipt_line_id, matched_qty;

-- Очікуємо 0 рядків: залишилася 1 одиниця, а потрібно 3.
COMMIT;

-- Кінцева перевірка. Очікуємо: 5 прийнято, 4 зіставлено, 1 доступна.
SELECT rl.accepted_qty AS accepted,
       COALESCE(SUM(m.matched_qty), 0) AS matched,
       rl.accepted_qty - COALESCE(SUM(m.matched_qty), 0) AS available
FROM receipt_line AS rl
LEFT JOIN invoice_match AS m ON m.receipt_line_id = rl.receipt_line_id
WHERE rl.receipt_line_id = 1001
GROUP BY rl.receipt_line_id, rl.accepted_qty;
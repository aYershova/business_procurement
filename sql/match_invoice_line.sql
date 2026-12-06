-- =====================================================================
-- match_invoice_line.sql — процедура зіставлення одного рядка рахунку
-- з одним рядком приймання (правила three-way match: кількість).
-- Параметри psql (задати через \set перед викликом):
--   :m_invoice_line  — invoice_line_id
--   :m_receipt_line  — receipt_line_id
--   :m_qty           — скільки одиниць зіставити
-- =====================================================================

SELECT receipt_line_id FROM receipt_line
WHERE receipt_line_id = :m_receipt_line
FOR UPDATE;

SELECT invoice_line_id FROM invoice_line
WHERE invoice_line_id = :m_invoice_line
FOR UPDATE;
--- 2.
SELECT il.billed_qty,
       (SELECT COALESCE(SUM(m.matched_qty), 0) FROM invoice_match m
        WHERE m.invoice_line_id = il.invoice_line_id)  AS already_matched_invoice,
       rl.accepted_qty,
       (SELECT COALESCE(SUM(m.matched_qty), 0) FROM invoice_match m
        WHERE m.receipt_line_id = rl.receipt_line_id)  AS already_matched_receipt,
       :m_qty AS requested
FROM invoice_line il, receipt_line rl
WHERE il.invoice_line_id = :m_invoice_line
  AND rl.receipt_line_id = :m_receipt_line;

--- 3.
INSERT INTO invoice_match (invoice_line_id, receipt_line_id, po_line_id, matched_qty)
SELECT il.invoice_line_id, rl.receipt_line_id, il.po_line_id, :m_qty
FROM invoice_line il
JOIN receipt_line rl ON rl.po_line_id = il.po_line_id
WHERE il.invoice_line_id = :m_invoice_line
  AND rl.receipt_line_id = :m_receipt_line
  AND :m_qty <= il.billed_qty - (SELECT COALESCE(SUM(m.matched_qty), 0)
                                 FROM invoice_match m
                                 WHERE m.invoice_line_id = il.invoice_line_id)
  AND :m_qty <= rl.accepted_qty - (SELECT COALESCE(SUM(m.matched_qty), 0)
                                   FROM invoice_match m
                                   WHERE m.receipt_line_id = rl.receipt_line_id)
RETURNING invoice_line_id, receipt_line_id, matched_qty;
-- =============================================================
-- Великий синтетичний обсяг для експерименту з індексами
-- Запуск лише після 02_reset.sql
--   docker compose exec -T db psql -X -U student -d procurement -v ON_ERROR_STOP=1 -f /project-sql/02b_generate.sql
-- Повернути демо-стан: 02_reset.sql.
-- Згенеровані записи: ЄДРПОУ 500xxxxx, GEN-SKU-, GEN-PO-, GEN-INV-.
-- =============================================================
BEGIN;

SELECT setseed(0.42);

-- Постачальники: 200 (кожен 20-й неактивний)
INSERT INTO supplier (edrpou, name, is_active)
SELECT (50000000 + g)::text,
        'ТОВ «Ген-постачальник ' || g || '»',
        g % 20 <> 0
FROM generate_series(1, 200) AS g;

-- Товари: 500
INSERT INTO product (sku, name, unit)
SELECT 'GEN-SKU-' || lpad(g::text, 4, '0'),
       'Ген-товар ' || g,
        (ARRAY['шт', 'пачка', 'кг'])[1 + (g % 3)]
FROM generate_series(1,500) AS g;

-- Замовлення: 20 000, постачальники рівномірно по колу.
-- Статуси: ~80% closed, ~15% approved, ~3% draft, ~2% cancelled.
WITH gen_supplier AS (
    SELECT supplier_id, row_number() OVER (ORDER BY supplier_id) AS rn
    FROM supplier
    WHERE edrpou LIKE '500%'
)
INSERT INTO purchase_order (po_number, supplier_id, status, order_date)
SELECT 'GEN-PO-' || lpad(s.g::text, 6, '0'),
        gs.supplier_id,
        CASE
            WHEN s.r < 0.80 THEN 'closed'
            WHEN s.r < 0.95 THEN 'approved'
            WHEN s.r < 0.98 THEN 'draft'
            ELSE 'cancelled'
        END,
        DATE '2025-01-01' + (s.g % 700)
FROM (
    SELECT g, random() AS r
    FROM generate_series(1, 20000) AS g
) AS s
JOIN gen_supplier gs ON gs.rn = 1 + (s.g % 200);

-- Рядки замовлень: по 3 різні товари на кожне PO = 60 000
WITH gen_product AS (
    SELECT product_id, row_number() OVER (ORDER BY product_id) AS rn
    FROM product
    WHERE sku LIKE 'GEN-SKU-%'
)
INSERT INTO po_line (po_id, product_id, ordered_qty, unit_price)
SELECT po.po_id,
       gp.product_id,
       1 + floor(random() * 50)::int,
       round((10 + random() * 2000)::numeric, 2)
FROM purchase_order po
CROSS JOIN generate_series(1, 3) AS k
JOIN gen_product gp ON gp.rn = 1 + ((po.po_id * 3 + k) % 500)
WHERE po.po_number LIKE 'GEN-PO-%';

-- ==== Частина 2: приймання й рахунки =====
INSERT INTO receipt (po_id, received_date)
SELECT s.po_id,
       s.order_date + 3 + (s.po_id % 8) -- 3-10 днів 
FROM (
    SELECT po_id, order_date, status, random() AS r
    FROM purchase_order
    WHERE po_number LIKE 'GEN-PO-%'
) AS s
WHERE s.status = 'closed'
   OR (s.status = 'approved' AND s.r < 0.6);

INSERT INTO receipt_line (receipt_id, po_line_id, accepted_qty, rejected_qty, reject_reason)
SELECT s.receipt_id,
       s.po_line_id,
       s.ordered_qty - s.rej,
       s.rej,
       CASE WHEN s.rej > 0 THEN 'Пошкоджено при доставці' END
FROM (
    SELECT r.receipt_id, pl.po_line_id, pl.ordered_qty,
           CASE WHEN pl.ordered_qty > 1 AND random() < 0.05 THEN 1 ELSE 0 END AS rej
    FROM receipt r
    JOIN purchase_order po ON po.po_id = r.po_id
    JOIN po_line pl ON pl.po_id = r.po_id
    WHERE po.po_number LIKE 'GEN-PO-%'
) AS s;

INSERT INTO invoice (supplier_id, invoice_number, po_id, invoice_date, status, exception_reason, decided_at)
SELECT s.supplier_id,
       'GEN-INV-' || lpad(s.po_id::text, 6, '0'),
       s.po_id,
       s.invoice_date,
       s.inv_status,
       CASE WHEN s.inv_status = 'exception' 
            THEN 'Завищена ціна' END,
       CASE WHEN s.inv_status IN ('approved', 'exception') 
            THEN s.invoice_date + TIME '12:00' + INTERVAL '1 day' END
FROM (
    SELECT t.supplier_id, t.po_id, t.invoice_date,
           CASE
                WHEN t.po_status = 'closed' THEN 'approved'
                WHEN t.r < 0.70 THEN 'registered'
                WHEN t.r < 0.90 THEN 'approved'
                ELSE 'exception'
            END AS inv_status
    FROM (
        SELECT po.supplier_id, po.po_id, po.status AS po_status,
               r.received_date + 2 AS invoice_date,
               random() AS r
        FROM receipt r
        JOIN purchase_order po ON po.po_id = r.po_id
        WHERE po.po_number LIKE 'GEN-PO-%'
    ) AS t
) AS s;

INSERT INTO invoice_line (invoice_id, po_line_id, billed_qty, unit_price)
SELECT inv.invoice_id,
       rl.po_line_id,
       rl.accepted_qty,
       CASE WHEN inv.status = 'exception'
            THEN round(pl.unit_price * 1.05, 2)
            ELSE pl.unit_price
       END
FROM invoice inv
JOIN receipt r ON r.po_id = inv.po_id
JOIN receipt_line rl ON rl.receipt_id = r.receipt_id
JOIN po_line pl ON pl.po_line_id = rl.po_line_id
WHERE inv.invoice_number LIKE 'GEN-INV-%';



COMMIT;

ANALYZE;

SELECT 'generate complete' AS operation,
       (SELECT COUNT(*) FROM supplier)       AS suppliers,
       (SELECT COUNT(*) FROM product)        AS products,
       (SELECT COUNT(*) FROM purchase_order) AS purchase_orders,
       (SELECT COUNT(*) FROM po_line)        AS po_lines,
       (SELECT COUNT(*) FROM receipt)        AS receipts,
       (SELECT COUNT(*) FROM receipt_line)   AS receipt_lines,
       (SELECT COUNT(*) FROM invoice)        AS invoices,
       (SELECT COUNT(*) FROM invoice_line)   AS invoice_lines;
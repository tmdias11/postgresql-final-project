-- Run only once in a separate fresh database bon_matin_perf after 01 and 02.
DO $$
BEGIN
    IF current_database() <> 'bon_matin_perf' THEN
        RAISE EXCEPTION 'Run only in bon_matin_perf';
    END IF;
END;
$$;
-- 20,000 extra fictional menu entries. Only 20 generated prices match query 01.
BEGIN;
INSERT INTO menu_items (category_id, name, price)
SELECT 1 + n % 10, 'Experiment item ' || n,
       CASE WHEN n % 1000 = 0 THEN 4500 + n / 100 ELSE 500 + n % 3500 END
FROM generate_series(1, 20000) AS g(n);
COMMIT;
ANALYZE menu_items;
ANALYZE orders;
SELECT COUNT(*) AS experiment_menu_count FROM menu_items;
SELECT COUNT(*) AS matching_menu_items FROM menu_items WHERE price BETWEEN 4500 AND 6000;

SELECT 'BEFORE 1' AS measurement;
EXPLAIN (ANALYZE, BUFFERS)
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

SELECT 'BEFORE 2' AS measurement;
EXPLAIN (ANALYZE, BUFFERS)
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

SELECT 'BEFORE 3' AS measurement;
EXPLAIN (ANALYZE, BUFFERS)
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

-- No row changes between the measurements.
CREATE INDEX idx_menu_items_price ON menu_items USING btree (price);
CREATE INDEX idx_orders_customer_id ON orders USING btree (customer_id);
ANALYZE menu_items;
ANALYZE orders;

SELECT 'AFTER 1' AS measurement;
EXPLAIN (ANALYZE, BUFFERS)
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

SELECT 'AFTER 2' AS measurement;
EXPLAIN (ANALYZE, BUFFERS)
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

SELECT 'AFTER 3' AS measurement;
EXPLAIN (ANALYZE, BUFFERS)
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

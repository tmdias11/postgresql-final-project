-- CRUD in a transaction, with observable intermediate results.
-- Fixed negative ID is reserved for a temporary record and does not advance the identity sequence.
SELECT 'BEFORE' AS stage, COUNT(*) AS test_rows FROM menu_items WHERE menu_item_id = -1;
BEGIN;
INSERT INTO menu_items (menu_item_id, category_id, name, price)
VALUES (-1, 3, 'Temporary test croissant', 1000);
SELECT 'AFTER INSERT' AS stage, menu_item_id, name, price FROM menu_items WHERE menu_item_id = -1;
UPDATE menu_items SET price = 1250 WHERE menu_item_id = -1;
SELECT 'AFTER UPDATE' AS stage, menu_item_id, name, price FROM menu_items WHERE menu_item_id = -1;
DELETE FROM menu_items WHERE menu_item_id = -1;
SELECT 'AFTER DELETE' AS stage, COUNT(*) AS test_rows FROM menu_items WHERE menu_item_id = -1;
-- Insert again so ROLLBACK has a visible effect.
INSERT INTO menu_items (menu_item_id, category_id, name, price)
VALUES (-1, 3, 'Temporary test croissant', 1250);
SELECT 'BEFORE ROLLBACK' AS stage, COUNT(*) AS test_rows FROM menu_items WHERE menu_item_id = -1;
ROLLBACK;
SELECT 'AFTER ROLLBACK' AS stage, COUNT(*) AS test_rows FROM menu_items WHERE menu_item_id = -1;

-- A separate valid change: enrich a missing description without changing row counts.
SELECT 'BEFORE COMMIT' AS stage, menu_item_id, description FROM menu_items WHERE menu_item_id = 13;
BEGIN;
UPDATE menu_items SET description = 'Круассан с малиновой начинкой.' WHERE menu_item_id = 13;
COMMIT;
SELECT 'AFTER COMMIT' AS stage, menu_item_id, description FROM menu_items WHERE menu_item_id = 13;

-- Run the following separately. Expected SQLSTATE 23514 (CHECK):
-- INSERT INTO menu_items (category_id, name, price) VALUES (1, 'Invalid price', -100);
-- Expected SQLSTATE 23503 (FK):
-- INSERT INTO orders (customer_id) VALUES (999999);

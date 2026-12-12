-- 01. Top five expensive dishes in a given price range.
SELECT menu_item_id, name, price
FROM menu_items
WHERE price BETWEEN 4500 AND 6000
ORDER BY price DESC, menu_item_id ASC
LIMIT 5;

-- 02. Unique croissant names in selected categories.
SELECT DISTINCT m.name AS item_name
FROM menu_items m
WHERE m.name ILIKE '%Круассан%'
  AND m.category_id IN (SELECT category_id FROM categories
                       WHERE name IN ('Круассаны', 'Выпечка и хлеб'))
ORDER BY item_name;

-- 03. Menu entries that need attention: missing description or unavailable.
SELECT menu_item_id, name,
       CASE WHEN description IS NULL THEN 'Missing description'
            ELSE 'Description filled' END AS description_status,
       is_available
FROM menu_items
WHERE description IS NULL OR is_available = false
ORDER BY menu_item_id;

-- 04. Order details: customer, dish, quantity and historical line total.
SELECT o.order_id, o.ordered_at, o.status, c.full_name AS customer_name,
       m.name AS item_name, oi.quantity, oi.unit_price,
       oi.quantity * oi.unit_price AS line_total
FROM orders o
INNER JOIN customers c ON c.customer_id = o.customer_id
INNER JOIN order_items oi ON oi.order_id = o.order_id
INNER JOIN menu_items m ON m.menu_item_id = oi.menu_item_id
ORDER BY o.order_id, m.menu_item_id;

-- 05. Customers who have never placed an order.
SELECT c.customer_id, c.full_name
FROM customers c
LEFT JOIN orders o ON o.customer_id = c.customer_id
WHERE o.order_id IS NULL
ORDER BY c.customer_id;

-- 06. Completed orders per customer: count, revenue and average order total.
SELECT c.customer_id, c.full_name,
       COUNT(t.order_id) AS completed_orders,
       COALESCE(SUM(t.order_total), 0) AS total_spent,
       ROUND(AVG(t.order_total), 2) AS average_order_total
FROM customers c
LEFT JOIN (
    SELECT o.order_id, o.customer_id, SUM(oi.quantity * oi.unit_price) AS order_total
    FROM orders o INNER JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.status = 'completed'
    GROUP BY o.order_id, o.customer_id
) t ON t.customer_id = c.customer_id
GROUP BY c.customer_id, c.full_name
ORDER BY total_spent DESC, c.customer_id;

-- 07. Customers with at least two orders (all statuses).
SELECT c.customer_id, c.full_name, COUNT(o.order_id) AS order_count
FROM customers c INNER JOIN orders o ON o.customer_id = c.customer_id
GROUP BY c.customer_id, c.full_name
HAVING COUNT(o.order_id) >= 2
ORDER BY order_count DESC, c.customer_id;

-- 08. Menu items priced above the overall average.
SELECT menu_item_id, name, price
FROM menu_items
WHERE price > (SELECT AVG(price) FROM menu_items)
ORDER BY price DESC, menu_item_id;

-- 09. Top three categories by completed-order revenue.
WITH category_revenue AS (
    SELECT c.category_id, c.name AS category_name,
           SUM(oi.quantity * oi.unit_price) AS revenue
    FROM categories c
    INNER JOIN menu_items m ON m.category_id = c.category_id
    INNER JOIN order_items oi ON oi.menu_item_id = m.menu_item_id
    INNER JOIN orders o ON o.order_id = oi.order_id
    WHERE o.status = 'completed'
    GROUP BY c.category_id, c.name
)
SELECT category_name, revenue
FROM category_revenue
ORDER BY revenue DESC, category_id
LIMIT 3;

-- 10. Rank dishes by price inside each category.
SELECT c.name AS category_name, m.name AS item_name, m.price,
       ROW_NUMBER() OVER (PARTITION BY m.category_id ORDER BY m.price DESC, m.menu_item_id) AS price_rank
FROM menu_items m INNER JOIN categories c ON c.category_id = m.category_id
ORDER BY c.category_id, price_rank;

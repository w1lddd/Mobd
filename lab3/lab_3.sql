SELECT p.id AS product_id, p.title, c.name AS category, s.name AS seller
FROM marketplace.products AS p
INNER JOIN marketplace.categories AS c ON c.id = p.category_id
INNER JOIN marketplace.sellers AS s ON s.id = p.seller_id
ORDER BY p.id;

SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
LEFT JOIN marketplace.reviews AS r ON r.product_id = p.id
WHERE r.id IS NULL
ORDER BY p.id;

SELECT c.id AS category_id, c.name AS category,
       COUNT(p.id) AS product_count, ROUND(AVG(p.price), 2) AS avg_price
FROM marketplace.categories AS c
LEFT JOIN marketplace.products AS p ON p.category_id = c.id
GROUP BY c.id, c.name
ORDER BY c.id;

SELECT s.id AS seller_id, s.name AS seller,
       SUM(oi.quantity * oi.unit_price) AS revenue
FROM marketplace.sellers AS s
JOIN marketplace.products AS p ON p.seller_id = s.id
JOIN marketplace.order_items AS oi ON oi.product_id = p.id
JOIN marketplace.orders AS o ON o.id = oi.order_id
WHERE o.status = 'completed'
GROUP BY s.id, s.name
HAVING SUM(oi.quantity * oi.unit_price) > 500000
ORDER BY revenue DESC, s.id;

SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
WHERE p.price > (SELECT AVG(price) FROM marketplace.products)
ORDER BY p.price DESC, p.id;

SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
WHERE p.category_id IN (
    SELECT c.id
    FROM marketplace.categories AS c
    WHERE c.name IN ('Смартфоны', 'Ноутбуки')
)
ORDER BY p.id;

SELECT u.id AS user_id, u.full_name
FROM marketplace.users AS u
WHERE EXISTS (
    SELECT 1
    FROM marketplace.orders AS o
    WHERE o.user_id = u.id AND o.status = 'completed'
)
ORDER BY u.id;

WITH order_totals AS (
    SELECT o.id AS order_id, o.user_id, SUM(oi.quantity * oi.unit_price) AS total
    FROM marketplace.orders AS o
    JOIN marketplace.order_items AS oi ON oi.order_id = o.id
    WHERE o.status = 'completed'
    GROUP BY o.id, o.user_id
)
SELECT u.id AS user_id, u.full_name, COUNT(*) AS order_count,
       SUM(ot.total) AS total_spent, ROUND(AVG(ot.total), 2) AS avg_order
FROM order_totals AS ot
JOIN marketplace.users AS u ON u.id = ot.user_id
GROUP BY u.id, u.full_name
ORDER BY total_spent DESC, u.id;

WITH RECURSIVE category_tree AS (
    SELECT id, name, 0 AS depth, name AS category_path, ARRAY[id] AS id_path
    FROM marketplace.categories
    WHERE parent_id IS NULL
    UNION ALL
    SELECT c.id, c.name, t.depth + 1,
           t.category_path || ' → ' || c.name, t.id_path || c.id
    FROM marketplace.categories AS c
    JOIN category_tree AS t ON c.parent_id = t.id
)
SELECT id AS category_id, name AS category, depth, category_path
FROM category_tree
ORDER BY id_path;

CREATE OR REPLACE VIEW marketplace.seller_revenue AS
SELECT s.id AS seller_id, s.name AS seller,
       COALESCE(sales.revenue, 0) AS revenue
FROM marketplace.sellers AS s
LEFT JOIN (
    SELECT p.seller_id, SUM(oi.quantity * oi.unit_price) AS revenue
    FROM marketplace.products AS p
    JOIN marketplace.order_items AS oi ON oi.product_id = p.id
    JOIN marketplace.orders AS o ON o.id = oi.order_id
    WHERE o.status = 'completed'
    GROUP BY p.seller_id
) AS sales ON sales.seller_id = s.id;

CREATE OR REPLACE VIEW marketplace.products_without_reviews AS
SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
LEFT JOIN marketplace.reviews AS r ON r.product_id = p.id
WHERE r.id IS NULL;

SELECT seller_id, seller, revenue
FROM marketplace.seller_revenue
ORDER BY revenue DESC, seller_id
LIMIT 5;

SELECT product_id, title, price
FROM marketplace.products_without_reviews
ORDER BY product_id
LIMIT 5;

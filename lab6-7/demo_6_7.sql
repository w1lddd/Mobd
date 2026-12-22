SELECT (SELECT count(*) FROM market7.products) AS products,
       (SELECT count(*) FROM market7.orders) AS orders,
       (SELECT count(*) FROM market7.order_items) AS items,
       (SELECT count(*) FROM market7.reviews) AS reviews,
       (SELECT sum(revenue) FROM market7.daily_sales) AS revenue;

SELECT o.id, u.full_name, p.title, i.quantity, i.unit_price,
       i.quantity * i.unit_price AS line_total
FROM market7.orders o
JOIN market7.users u ON u.id = o.user_id
JOIN market7.order_items i ON i.order_id = o.id
JOIN market7.products p ON p.id = i.product_id
WHERE o.id = 4 ORDER BY p.id;

SELECT seller_id, name, orders_count, units, revenue
FROM market7.seller_sales
WHERE revenue > (SELECT avg(revenue) FROM market7.seller_sales)
ORDER BY revenue DESC, seller_id LIMIT 5;

WITH days AS (
    SELECT day, orders_count, revenue
    FROM market7.daily_sales
    WHERE day >= DATE '2026-10-01' AND day < DATE '2026-11-01'
)
SELECT day, orders_count, revenue,
       sum(revenue) OVER (ORDER BY day ROWS UNBOUNDED PRECEDING) AS running_total
FROM days ORDER BY day;

SELECT id, title, specs -> 'screen' AS screen,
       specs ->> 'storage_gb' AS storage_gb
FROM market7.products
WHERE specs @> '{"storage_gb":1024}'::jsonb
ORDER BY id;

SELECT market7.seller_revenue_period(
    10, DATE '2026-10-01', DATE '2026-11-01'
) AS october_revenue;

SELECT product_id, title, reviews_count, rating
FROM market7.product_ratings WHERE reviews_count > 0
ORDER BY rating DESC, product_id LIMIT 5;

BEGIN;
SELECT market7.place_order(1, ARRAY[10,11], ARRAY[2,3]) AS new_order;
SELECT i.product_id, i.quantity AS ordered, i.unit_price, s.quantity AS remaining
FROM market7.order_items i JOIN market7.stock s USING (product_id)
WHERE i.order_id = currval(pg_get_serial_sequence('market7.orders','id'))
ORDER BY i.product_id;
ROLLBACK;

BEGIN;
CREATE TEMP TABLE m7_before ON COMMIT DROP AS
SELECT (SELECT count(*) FROM market7.orders) AS orders,
       (SELECT count(*) FROM market7.order_items) AS items,
       (SELECT quantity FROM market7.stock WHERE product_id = 10) AS stock;
DO $$
BEGIN
    PERFORM market7.place_order(1, ARRAY[10,11], ARRAY[2,999999]);
    RAISE EXCEPTION 'Ожидалась нехватка товара';
EXCEPTION WHEN SQLSTATE 'P5001' THEN
    RAISE NOTICE '%', SQLERRM;
END;
$$;
SELECT (SELECT count(*) FROM market7.orders) - orders AS added_orders,
       (SELECT count(*) FROM market7.order_items) - items AS added_items,
       (SELECT quantity FROM market7.stock WHERE product_id = 10) - stock
           AS stock_change
FROM pg_temp.m7_before;
ROLLBACK;

BEGIN;
UPDATE market7.products SET price = price + 100 WHERE id = 1;
SELECT product_id, old_price, new_price FROM market7.price_history
WHERE product_id = 1 ORDER BY id DESC LIMIT 1;
ROLLBACK;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title FROM market7.products
WHERE specs @> '{"storage_gb":1024}'::jsonb;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, price FROM market7.products
ORDER BY price, id LIMIT 10;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, user_id, status, created_at FROM market7.orders
WHERE status IN ('paid', 'shipped')
ORDER BY created_at DESC, id DESC LIMIT 20;

SELECT id, title, specs
FROM market7.products
WHERE id BETWEEN 1 AND 8
ORDER BY id;

SELECT id, specs -> 'screen' AS screen,
       specs -> 'screen' ->> 'type' AS screen_type,
       specs ->> 'storage_gb' AS storage_text
FROM market7.products
WHERE id = 1;

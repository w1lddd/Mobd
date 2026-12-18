BEGIN;
CREATE TEMP TABLE IF NOT EXISTS lab5_stores (
    warehouse text PRIMARY KEY, quantity integer NOT NULL CHECK (quantity >= 0)
);
TRUNCATE pg_temp.lab5_stores;
INSERT INTO pg_temp.lab5_stores VALUES ('A', 10), ('B', 5);
UPDATE pg_temp.lab5_stores SET quantity = quantity - 2 WHERE warehouse = 'A';
UPDATE pg_temp.lab5_stores SET quantity = quantity + 2 WHERE warehouse = 'B';
COMMIT;
SELECT * FROM pg_temp.lab5_stores ORDER BY warehouse;

BEGIN;
UPDATE pg_temp.lab5_stores SET quantity = quantity + 20 WHERE warehouse = 'B';
DO $$
BEGIN
    UPDATE pg_temp.lab5_stores SET quantity = quantity - 20 WHERE warehouse = 'A';
    RAISE EXCEPTION 'Ожидалась ошибка ограничения';
EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'Отрицательный остаток запрещён. Отменяем перевод.';
END;
$$;
SELECT * FROM pg_temp.lab5_stores ORDER BY warehouse;
ROLLBACK;
SELECT * FROM pg_temp.lab5_stores ORDER BY warehouse;

BEGIN;
SELECT marketplace.place_order(1, ARRAY[10,11], ARRAY[2,3]) AS new_order;
SELECT i.product_id, i.quantity AS ordered, i.unit_price, s.quantity AS remaining
FROM marketplace.order_items i JOIN marketplace.stock s USING (product_id)
WHERE i.order_id = currval(pg_get_serial_sequence('marketplace.orders','id'))
ORDER BY i.product_id;
ROLLBACK;

BEGIN;
CREATE TEMP TABLE lab5_before ON COMMIT DROP AS
SELECT (SELECT count(*) FROM marketplace.orders) AS orders,
       (SELECT count(*) FROM marketplace.order_items) AS items,
       (SELECT quantity FROM marketplace.stock WHERE product_id = 10) AS stock;
DO $$
BEGIN
    PERFORM marketplace.place_order(1, ARRAY[10,11], ARRAY[2,999999]);
    RAISE EXCEPTION 'Ожидалась нехватка товара';
EXCEPTION WHEN SQLSTATE 'P5001' THEN
    RAISE NOTICE '%', SQLERRM;
END;
$$;
SELECT (SELECT count(*) FROM marketplace.orders) - orders AS added_orders,
       (SELECT count(*) FROM marketplace.order_items) - items AS added_items,
       (SELECT quantity FROM marketplace.stock WHERE product_id = 10) - stock
           AS stock_change
FROM pg_temp.lab5_before;
ROLLBACK;

SELECT marketplace.seller_revenue_period(
    10, DATE '2026-10-01', DATE '2026-11-01'
) AS october_revenue;

BEGIN;
UPDATE marketplace.products SET price = price + 100 WHERE id = 1;
SELECT product_id, old_price, new_price FROM marketplace.price_history
WHERE product_id = 1 ORDER BY id DESC LIMIT 1;
ROLLBACK;

BEGIN;
INSERT INTO marketplace.reviews (user_id, product_id, score)
VALUES (1, 1, 5), (2, 1, 3);
SELECT id, rating FROM marketplace.products WHERE id = 1;
UPDATE marketplace.reviews SET score = 4 WHERE user_id = 2 AND product_id = 1;
SELECT id, rating FROM marketplace.products WHERE id = 1;
DELETE FROM marketplace.reviews WHERE product_id = 1 AND user_id IN (1, 2);
SELECT id, rating FROM marketplace.products WHERE id = 1;
ROLLBACK;

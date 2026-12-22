BEGIN;
SET LOCAL search_path TO market7, pg_catalog;
DO $check$
DECLARE
    start_qty integer;
    start_orders bigint;
    start_items bigint;
    start_history bigint;
    order_num bigint;
BEGIN
    IF EXISTS (
        SELECT FROM payments p JOIN order_items i ON i.order_id = p.order_id
        GROUP BY p.id, p.amount HAVING p.amount <> sum(i.quantity * i.unit_price)
    ) THEN RAISE EXCEPTION 'Платёж не соответствует заказу'; END IF;
    IF EXISTS (
        SELECT FROM deliveries d JOIN orders o ON o.id = d.order_id
        JOIN addresses a ON a.id = d.address_id WHERE a.user_id <> o.user_id
    ) THEN RAISE EXCEPTION 'Чужой адрес'; END IF;
    IF (SELECT sum(revenue) FROM seller_sales) IS DISTINCT FROM
       (SELECT sum(revenue) FROM daily_sales) THEN
        RAISE EXCEPTION 'Выручка не совпадает';
    END IF;
    BEGIN
        UPDATE deliveries SET address_id = 2 WHERE order_id = 1;
        RAISE EXCEPTION 'Допущена смена адреса на чужой';
    EXCEPTION WHEN SQLSTATE 'P7001' THEN NULL;
    END;
    BEGIN
        UPDATE products SET seller_id = 2 WHERE id = 1;
        RAISE EXCEPTION 'Допущена смена продавца';
    EXCEPTION WHEN SQLSTATE 'P7002' THEN NULL;
    END;
    BEGIN
        PERFORM place_order(1, ARRAY[10], ARRAY[0]);
        RAISE EXCEPTION 'Нулевое количество принято' USING ERRCODE = 'P7003';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;
    SELECT quantity INTO STRICT start_qty FROM stock WHERE product_id = 10;
    SELECT count(*) INTO start_orders FROM orders;
    SELECT count(*) INTO start_items FROM order_items;
    BEGIN
        PERFORM place_order(1, ARRAY[10,11], ARRAY[2,999999]);
        RAISE EXCEPTION 'Принят заказ без запаса';
    EXCEPTION WHEN SQLSTATE 'P5001' THEN NULL;
    END;
    IF (SELECT quantity FROM stock WHERE product_id = 10) <> start_qty
       OR (SELECT count(*) FROM orders) <> start_orders
       OR (SELECT count(*) FROM order_items) <> start_items THEN
        RAISE EXCEPTION 'Частичное изменение при ошибке';
    END IF;
    order_num := place_order(1, ARRAY[10,10], ARRAY[1,2]);
    IF (SELECT quantity FROM stock WHERE product_id = 10) <> start_qty - 3
       OR NOT EXISTS (SELECT FROM order_items WHERE order_id = order_num
                      AND product_id = 10 AND quantity = 3) THEN
        RAISE EXCEPTION 'Ошибка объединения позиций';
    END IF;
    SELECT count(*) INTO start_history FROM price_history;
    UPDATE products SET price = price WHERE id = 1;
    UPDATE products SET price = price + 100 WHERE id = 1;
    IF (SELECT count(*) FROM price_history) <> start_history + 1 THEN
        RAISE EXCEPTION 'Ошибка аудита';
    END IF;
    RAISE NOTICE 'Все проверки пройдены';
END;
$check$;
ROLLBACK;

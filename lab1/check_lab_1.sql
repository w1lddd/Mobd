-- Проверка лабораторной работы 1. Сначала выполнить lab_1.sql.
-- Тестовые строки откатываются; значения последовательностей не откатываются.
BEGIN;
SET LOCAL search_path TO marketplace, public;

CREATE TEMP TABLE lab_test_results (
    test_no INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    test_name TEXT NOT NULL,
    result TEXT NOT NULL
) ON COMMIT DROP;

CREATE FUNCTION pg_temp.expect_error(test_name TEXT, command TEXT, expected_code TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE actual_code TEXT;
BEGIN
    BEGIN
        EXECUTE command;
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_code = RETURNED_SQLSTATE;
    END;
    IF actual_code IS NULL OR NOT (actual_code = ANY(string_to_array(expected_code,','))) THEN
        RAISE EXCEPTION '%: ожидался SQLSTATE %, получен %',
            test_name, expected_code, COALESCE(actual_code, 'успех без ошибки');
    END IF;
    INSERT INTO pg_temp.lab_test_results (test_name, result) VALUES (test_name, 'OK');
END;
$$;

DO $$
DECLARE
    buyer BIGINT; other_user BIGINT; seller BIGINT; root_cat BIGINT; child_cat BIGINT;
    product_a BIGINT; product_b BIGINT; basket BIGINT; other_basket BIGINT;
    purchase BIGINT; empty_order BIGINT; address BIGINT; total NUMERIC;
BEGIN
    INSERT INTO users(full_name,email) VALUES ('Иван Иванов','lab1.buyer@example.test') RETURNING id INTO buyer;
    INSERT INTO users(full_name,email) VALUES ('Анна Петрова','lab1.other@example.test') RETURNING id INTO other_user;
    INSERT INTO sellers(user_id,name) VALUES (other_user,'Учебный магазин') RETURNING id INTO seller;
    INSERT INTO categories(name) VALUES ('Тестовая электроника') RETURNING id INTO root_cat;
    INSERT INTO categories(parent_id,name) VALUES (root_cat,'Тестовые аксессуары') RETURNING id INTO child_cat;
    INSERT INTO products(seller_id,category_id,title,price) VALUES (seller,child_cat,'Клавиатура',1000) RETURNING id INTO product_a;
    INSERT INTO products(seller_id,category_id,title,price) VALUES (seller,child_cat,'Мышь',500) RETURNING id INTO product_b;
    INSERT INTO stock(product_id,quantity) VALUES (product_a,10),(product_b,20);
    INSERT INTO carts(user_id) VALUES (buyer) RETURNING id INTO basket;
    INSERT INTO cart_items(cart_id,product_id,quantity) VALUES (basket,product_a,2),(basket,product_b,1);
    INSERT INTO orders(user_id) VALUES (buyer) RETURNING id INTO purchase;
    INSERT INTO order_items(order_id,product_id,quantity,unit_price) VALUES (purchase,product_a,2,1000),(purchase,product_b,1,500);
    INSERT INTO payments(order_id,amount) VALUES (purchase,2500);
    INSERT INTO reviews(user_id,product_id,score) VALUES (buyer,product_a,5);
    INSERT INTO addresses(user_id,city,street,house,postal_code) VALUES (buyer,'Москва','Учебная','1','123456') RETURNING id INTO address;
    INSERT INTO deliveries(order_id,address_id) VALUES (purchase,address);

    IF (SELECT count(*) FROM information_schema.tables WHERE table_schema='marketplace' AND table_type='BASE TABLE') <> 13 THEN
        RAISE EXCEPTION 'Ожидалось 13 таблиц';
    END IF;
    INSERT INTO lab_test_results(test_name,result) VALUES ('Созданы все 13 таблиц и связанный набор данных','OK');
    IF NOT (SELECT is_active FROM products WHERE id=product_a)
       OR (SELECT status FROM orders WHERE id=purchase) <> 'new'
       OR (SELECT status FROM payments WHERE order_id=purchase) <> 'pending'
       OR (SELECT status FROM deliveries WHERE order_id=purchase) <> 'pending'
       OR (SELECT created_at FROM users WHERE id=buyer) IS NULL THEN
        RAISE EXCEPTION 'Неверные значения DEFAULT';
    END IF;
    INSERT INTO lab_test_results(test_name,result) VALUES ('Значения DEFAULT выставляются автоматически','OK');

    SELECT sum(quantity*unit_price) INTO total FROM order_items WHERE order_id=purchase;
    IF total <> 2500 THEN RAISE EXCEPTION 'Неверная сумма заказа: %',total; END IF;
    UPDATE products SET price=1200 WHERE id=product_a;
    IF (SELECT unit_price FROM order_items WHERE order_id=purchase AND product_id=product_a) <> 1000 THEN
        RAISE EXCEPTION 'Изменилась историческая цена';
    END IF;
    INSERT INTO lab_test_results(test_name,result) VALUES ('Сумма заказа 2500 рублей и независимость исторической цены','OK');

    PERFORM pg_temp.expect_error('NOT NULL для имени', 'INSERT INTO users(full_name,email) VALUES (NULL,''x@example.test'')','23502');
    PERFORM pg_temp.expect_error('Запрет пустого имени', 'INSERT INTO users(full_name,email) VALUES (''  '',''x@example.test'')','23514');
    PERFORM pg_temp.expect_error('Уникальность email', 'INSERT INTO users(full_name,email) VALUES (''Дубликат'',''lab1.buyer@example.test'')','23505');
    PERFORM pg_temp.expect_error('Нормализация регистра email', 'INSERT INTO users(full_name,email) VALUES (''Регистр'',''X@example.test'')','23514');
    PERFORM pg_temp.expect_error('Положительная цена',format('UPDATE products SET price=-1 WHERE id=%s',product_a),'23514');
    PERFORM pg_temp.expect_error('Запрет NaN в цене',format('UPDATE products SET price=''NaN'' WHERE id=%s',product_a),'23514');
    PERFORM pg_temp.expect_error('Существующий продавец',format('UPDATE products SET seller_id=-1 WHERE id=%s',product_a),'23503');
    PERFORM pg_temp.expect_error('Положительное количество в корзине',format('UPDATE cart_items SET quantity=0 WHERE cart_id=%s',basket),'23514');
    PERFORM pg_temp.expect_error('Неотрицательный складской остаток',format('UPDATE stock SET quantity=-1 WHERE product_id=%s',product_a),'23514');
    PERFORM pg_temp.expect_error('Оценка от 1 до 5',format('UPDATE reviews SET score=6 WHERE user_id=%s',buyer),'23514');
    PERFORM pg_temp.expect_error('Один отзыв на пару пользователь товар',format('INSERT INTO reviews(user_id,product_id,score) VALUES (%s,%s,4)',buyer,product_a),'23505');
    PERFORM pg_temp.expect_error('Составной ключ позиции заказа',format('INSERT INTO order_items VALUES (%s,%s,1,1000)',purchase,product_a),'23505');
    PERFORM pg_temp.expect_error('Категория не родитель самой себе',format('UPDATE categories SET parent_id=id WHERE id=%s',root_cat),'23514');
    PERFORM pg_temp.expect_error('Допустимый статус заказа',format('UPDATE orders SET status=''unknown'' WHERE id=%s',purchase),'23514');
    PERFORM pg_temp.expect_error('Дата обязательна у успешного платежа',format('UPDATE payments SET status=''succeeded'' WHERE order_id=%s',purchase),'23514');
    PERFORM pg_temp.expect_error('Одна текущая корзина пользователя',format('INSERT INTO carts(user_id) VALUES (%s)',buyer),'23505');
    PERFORM pg_temp.expect_error('Одна доставка заказа',format('INSERT INTO deliveries(order_id,address_id) VALUES (%s,%s)',purchase,address),'23505');
    PERFORM pg_temp.expect_error('Дата обязательна у врученной доставки',format('UPDATE deliveries SET status=''delivered'' WHERE order_id=%s',purchase),'23514');
    PERFORM pg_temp.expect_error('Формат индекса',format('UPDATE addresses SET postal_code=''ABC'' WHERE id=%s',address),'23514');
    PERFORM pg_temp.expect_error('Запрет удаления товара из истории заказов',format('DELETE FROM products WHERE id=%s',product_a),'23503,23001');
    PERFORM pg_temp.expect_error('Запрет удаления родительской категории',format('DELETE FROM categories WHERE id=%s',root_cat),'23503,23001');
    PERFORM pg_temp.expect_error('Запрет удаления продавца с товарами',format('DELETE FROM sellers WHERE id=%s',seller),'23503,23001');
    PERFORM pg_temp.expect_error('Запрет удаления адреса доставки',format('DELETE FROM addresses WHERE id=%s',address),'23503,23001');
    PERFORM pg_temp.expect_error('Запрет удаления заказа с платежом и доставкой',format('DELETE FROM orders WHERE id=%s',purchase),'23503,23001');

    INSERT INTO carts(user_id) VALUES (other_user) RETURNING id INTO other_basket;
    INSERT INTO cart_items(cart_id,product_id) VALUES (other_basket,product_b);
    DELETE FROM carts WHERE id=other_basket;
    IF EXISTS(SELECT 1 FROM cart_items WHERE cart_id=other_basket) THEN RAISE EXCEPTION 'Нет CASCADE для корзины'; END IF;
    INSERT INTO lab_test_results(test_name,result) VALUES ('Удаление корзины каскадно удаляет её позиции','OK');

    INSERT INTO orders(user_id) VALUES (buyer) RETURNING id INTO empty_order;
    INSERT INTO order_items VALUES (empty_order,product_b,1,500);
    DELETE FROM orders WHERE id=empty_order;
    IF EXISTS(SELECT 1 FROM order_items WHERE order_id=empty_order) THEN RAISE EXCEPTION 'Нет CASCADE для заказа'; END IF;
    INSERT INTO lab_test_results(test_name,result) VALUES ('Удаление заказа без платежей и доставки удаляет позиции','OK');

    -- Переходы состояния здесь демонстрационные; автоматической синхронизации нет.
    UPDATE payments SET status='succeeded',paid_at=now() WHERE order_id=purchase;
    UPDATE orders SET status='paid' WHERE id=purchase;
    UPDATE deliveries SET status='delivered',delivery_date=now() WHERE order_id=purchase;
    INSERT INTO lab_test_results(test_name,result) VALUES ('Допустимые состояния платежа заказа и доставки принимаются','OK');
END;
$$;

-- Пример результата многотабличного запроса: сумма заказа равна 2500.00.
SELECT u.full_name, o.status,
       sum(oi.quantity * oi.unit_price) AS order_total
FROM orders o
JOIN users u ON u.id=o.user_id
JOIN order_items oi ON oi.order_id=o.id
WHERE u.email='lab1.buyer@example.test'
GROUP BY o.id,u.full_name,o.status;

SELECT test_no,test_name,result FROM lab_test_results ORDER BY test_no;
ROLLBACK;

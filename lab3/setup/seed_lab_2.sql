BEGIN;
SET LOCAL search_path TO marketplace, public;
SET LOCAL TIME ZONE 'UTC';

DO $seed$
BEGIN
    IF EXISTS (SELECT 1 FROM users)
       OR EXISTS (SELECT 1 FROM sellers)
       OR EXISTS (SELECT 1 FROM categories)
       OR EXISTS (SELECT 1 FROM products)
       OR EXISTS (SELECT 1 FROM stock)
       OR EXISTS (SELECT 1 FROM carts)
       OR EXISTS (SELECT 1 FROM cart_items)
       OR EXISTS (SELECT 1 FROM orders)
       OR EXISTS (SELECT 1 FROM order_items)
       OR EXISTS (SELECT 1 FROM payments)
       OR EXISTS (SELECT 1 FROM reviews)
       OR EXISTS (SELECT 1 FROM addresses)
       OR EXISTS (SELECT 1 FROM deliveries) THEN
        RAISE EXCEPTION 'Схема marketplace уже содержит данные. Наполнение отменено без удаления существующих строк.';
    END IF;
END
$seed$;

INSERT INTO users (full_name, email, phone, created_at)
SELECT (ARRAY['Алексей', 'Мария', 'Иван', 'Анна', 'Дмитрий', 'Елена'])[(g - 1) % 6 + 1]
           || ' ' || (ARRAY['Иванов', 'Петрова', 'Соколов', 'Смирнова', 'Кузнецов', 'Попова'])[(g - 1) % 6 + 1]
           || ' ' || g,
       'user' || lpad(g::TEXT, 4, '0') || '@example.com',
       CASE WHEN g % 4 = 0 THEN NULL ELSE '+79' || lpad(g::TEXT, 9, '0') END,
       TIMESTAMPTZ '2026-09-01 00:00:00+00' + g * INTERVAL '1 minute'
FROM generate_series(1, 1200) AS g
ORDER BY g;

CREATE TEMP TABLE lab2_users ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id
FROM users;

INSERT INTO sellers (user_id, name, description, created_at)
SELECT u.id, 'Магазин №' || lpad(u.n::TEXT, 2, '0'),
       CASE WHEN u.n % 5 = 0 THEN NULL ELSE 'Учебный магазин маркетплейса' END,
       TIMESTAMPTZ '2026-09-02 09:00:00+00'
FROM lab2_users AS u
WHERE u.n <= 30
ORDER BY u.n;

CREATE TEMP TABLE lab2_sellers ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id
FROM sellers;

INSERT INTO categories (name)
VALUES ('Электроника'), ('Книги'), ('Одежда'), ('Дом и сад');

INSERT INTO categories (parent_id, name)
SELECT c.id, v.name
FROM (VALUES
    ('Электроника', 'Смартфоны'),
    ('Электроника', 'Ноутбуки'),
    ('Книги', 'Художественная литература'),
    ('Книги', 'Учебная литература'),
    ('Одежда', 'Футболки'),
    ('Одежда', 'Куртки'),
    ('Дом и сад', 'Посуда'),
    ('Дом и сад', 'Инструменты')
) AS v(parent_name, name)
JOIN categories AS c ON c.name = v.parent_name
ORDER BY v.name;

INSERT INTO products (seller_id, category_id, title, description, price, is_active, created_at)
SELECT s.id, c.id, v.title || ' №' || lpad(g::TEXT, 4, '0'),
       CASE WHEN g % 5 = 0 THEN NULL ELSE 'Описание товара №' || g END,
       v.base_price + (((g - 1) / 8) % 20) * 150,
       g % 7 <> 0,
       TIMESTAMPTZ '2026-09-03 00:00:00+00' + g * INTERVAL '1 minute'
FROM generate_series(1, 1600) AS g
JOIN lab2_sellers AS s ON s.n = (g - 1) % 30 + 1
JOIN (VALUES
    (1, 'Смартфоны', 'Смартфон', 12000),
    (2, 'Ноутбуки', 'Ноутбук', 40000),
    (3, 'Художественная литература', 'Книга художественная', 350),
    (4, 'Учебная литература', 'Книга учебная', 900),
    (5, 'Футболки', 'Футболка', 600),
    (6, 'Куртки', 'Куртка', 4000),
    (7, 'Посуда', 'Набор посуды', 250),
    (8, 'Инструменты', 'Набор инструментов', 1500)
) AS v(n, category_name, title, base_price) ON v.n = (g - 1) % 8 + 1
JOIN categories AS c ON c.name = v.category_name
ORDER BY g;

CREATE TEMP TABLE lab2_products ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id, price, is_active
FROM products;

CREATE TEMP TABLE lab2_available_products ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id
FROM lab2_products
WHERE is_active AND n % 51 > 0;

INSERT INTO stock (product_id, quantity, updated_at)
SELECT p.id, p.n % 51, TIMESTAMPTZ '2026-10-27 09:00:00+00'
FROM lab2_products AS p
ORDER BY p.n;

INSERT INTO addresses (user_id, city, street, house, apartment, postal_code)
SELECT u.id,
       (ARRAY['Москва', 'Санкт-Петербург', 'Казань', 'Екатеринбург'])[(u.n - 1) % 4 + 1],
       'Учебная улица', (u.n % 100 + 1)::TEXT,
       CASE WHEN u.n % 3 = 0 THEN NULL ELSE (u.n % 200 + 1)::TEXT END,
       CASE WHEN u.n % 6 = 0 THEN NULL ELSE (100000 + u.n)::TEXT END
FROM lab2_users AS u
ORDER BY u.n;

INSERT INTO carts (user_id, created_at)
SELECT u.id, TIMESTAMPTZ '2026-10-27 10:00:00+00'
FROM lab2_users AS u
WHERE u.n <= 600
ORDER BY u.n;

INSERT INTO cart_items (cart_id, product_id, quantity)
SELECT c.id, p.id, (u.n + j) % 3 + 1
FROM carts AS c
JOIN lab2_users AS u ON u.id = c.user_id
CROSS JOIN generate_series(1, 3) AS j
JOIN lab2_available_products AS p
    ON p.n = (u.n * 7 + j - 2) % (SELECT count(*) FROM lab2_available_products) + 1
ORDER BY u.n, j;

INSERT INTO orders (user_id, status, created_at)
SELECT u.id,
       (ARRAY['new', 'paid', 'shipped', 'completed', 'cancelled'])[(g - 1) % 5 + 1],
       TIMESTAMPTZ '2026-10-01 00:00:00+00'
           + ((g - 1) % 25) * INTERVAL '1 day'
           + ((g - 1) % 24) * INTERVAL '1 hour'
FROM generate_series(1, 1200) AS g
JOIN lab2_users AS u ON u.n = (g - 1) % 800 + 1
ORDER BY g;

CREATE TEMP TABLE lab2_orders ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id, user_id, status, created_at
FROM orders;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT o.id, p.id, (o.n + j) % 3 + 1,
       round(p.price * CASE WHEN o.n % 4 = 0 THEN 0.95 ELSE 1 END, 2)
FROM lab2_orders AS o
CROSS JOIN generate_series(1, 3) AS j
JOIN lab2_products AS p ON p.n = (o.n * 11 + j - 2) % 1600 + 1
ORDER BY o.n, j;

INSERT INTO payments (order_id, amount, status, paid_at, created_at)
SELECT o.id, totals.amount,
       CASE WHEN o.status IN ('paid', 'shipped', 'completed') THEN 'succeeded'
            WHEN o.status = 'cancelled' THEN 'failed' ELSE 'pending' END,
       CASE WHEN o.status IN ('paid', 'shipped', 'completed')
            THEN o.created_at + INTERVAL '10 minutes' ELSE NULL END,
       o.created_at + INTERVAL '5 minutes'
FROM lab2_orders AS o
JOIN (
    SELECT order_id, sum(quantity * unit_price) AS amount
    FROM order_items
    GROUP BY order_id
) AS totals ON totals.order_id = o.id
ORDER BY o.n;

INSERT INTO deliveries (order_id, address_id, status, tracking_number, delivery_date)
SELECT o.id, a.id,
       CASE WHEN o.status = 'completed' THEN 'delivered'
            WHEN o.status = 'shipped' THEN 'shipped'
            WHEN o.status = 'cancelled' THEN 'cancelled' ELSE 'pending' END,
       CASE WHEN o.status IN ('shipped', 'completed')
            THEN 'TRK' || lpad(o.n::TEXT, 8, '0') ELSE NULL END,
       CASE WHEN o.status = 'completed' THEN o.created_at + INTERVAL '3 days' ELSE NULL END
FROM lab2_orders AS o
JOIN addresses AS a ON a.user_id = o.user_id
ORDER BY o.n;

INSERT INTO reviews (user_id, product_id, score, comment, created_at)
SELECT DISTINCT ON (o.user_id, oi.product_id)
       o.user_id, oi.product_id,
       ((o.n + p.n) % 5 + 1)::SMALLINT,
       CASE WHEN (o.n + p.n) % 3 = 0 THEN NULL ELSE 'Покупка получена, товар проверен' END,
       o.created_at + INTERVAL '4 days'
FROM lab2_orders AS o
JOIN order_items AS oi ON oi.order_id = o.id
JOIN lab2_products AS p ON p.id = oi.product_id
WHERE o.status = 'completed'
ORDER BY o.user_id, oi.product_id, o.created_at, o.id;

COMMIT;

BEGIN;
CREATE SCHEMA IF NOT EXISTS market7;
SET LOCAL search_path TO market7, pg_catalog;

CREATE TABLE IF NOT EXISTS users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name TEXT NOT NULL CHECK (btrim(full_name) <> ''),
    email TEXT NOT NULL UNIQUE
        CHECK (email = lower(btrim(email)) AND email LIKE '%_@_%._%'),
    phone TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sellers (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    name TEXT NOT NULL CHECK (btrim(name) <> ''),
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS categories (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parent_id BIGINT REFERENCES categories(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    name TEXT NOT NULL UNIQUE CHECK (btrim(name) <> ''),
    CONSTRAINT categories_not_own_parent CHECK (parent_id <> id)
);

CREATE TABLE IF NOT EXISTS products (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    seller_id BIGINT NOT NULL REFERENCES sellers(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    category_id BIGINT NOT NULL REFERENCES categories(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    title TEXT NOT NULL CHECK (btrim(title) <> ''),
    description TEXT,
    price NUMERIC(12,2) NOT NULL CHECK (price > 0 AND price <> 'NaN'::NUMERIC),
    specs JSONB NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(specs) = 'object'),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS stock (
    product_id BIGINT PRIMARY KEY REFERENCES products(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    quantity INTEGER NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS carts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL UNIQUE REFERENCES users(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS cart_items (
    cart_id BIGINT NOT NULL REFERENCES carts(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    product_id BIGINT NOT NULL REFERENCES products(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    PRIMARY KEY (cart_id, product_id)
);

CREATE TABLE IF NOT EXISTS orders (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    status TEXT NOT NULL DEFAULT 'new'
        CHECK (status IN ('new', 'paid', 'shipped', 'completed', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS order_items (
    order_id BIGINT NOT NULL REFERENCES orders(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    product_id BIGINT NOT NULL REFERENCES products(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(12,2) NOT NULL
        CHECK (unit_price > 0 AND unit_price <> 'NaN'::NUMERIC),
    PRIMARY KEY (order_id, product_id)
);

CREATE TABLE IF NOT EXISTS payments (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id BIGINT NOT NULL REFERENCES orders(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0 AND amount <> 'NaN'::NUMERIC),
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'succeeded', 'failed')),
    paid_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT payments_paid_at_matches_status CHECK (
        (status = 'succeeded' AND paid_at IS NOT NULL AND paid_at >= created_at)
        OR (status IN ('pending', 'failed') AND paid_at IS NULL)
    )
);

CREATE TABLE IF NOT EXISTS reviews (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    product_id BIGINT NOT NULL REFERENCES products(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    score SMALLINT NOT NULL CHECK (score BETWEEN 1 AND 5),
    comment TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id, product_id)
);

CREATE TABLE IF NOT EXISTS addresses (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    city TEXT NOT NULL CHECK (btrim(city) <> ''),
    street TEXT NOT NULL CHECK (btrim(street) <> ''),
    house TEXT NOT NULL CHECK (btrim(house) <> ''),
    apartment TEXT,
    postal_code VARCHAR(6) CHECK (postal_code ~ '^[0-9]{6}$')
);

CREATE TABLE IF NOT EXISTS deliveries (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id BIGINT NOT NULL UNIQUE REFERENCES orders(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    address_id BIGINT NOT NULL REFERENCES addresses(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'shipped', 'delivered', 'cancelled')),
    tracking_number TEXT UNIQUE CHECK (btrim(tracking_number) <> ''),
    delivery_date TIMESTAMPTZ,
    CONSTRAINT deliveries_date_matches_status CHECK (
        (status = 'delivered' AND delivery_date IS NOT NULL)
        OR (status IN ('pending', 'shipped', 'cancelled') AND delivery_date IS NULL)
    )
);

CREATE OR REPLACE FUNCTION market7.place_order(
    p_user bigint, p_products bigint[], p_quantities integer[]
) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    v_order bigint;
    v_price numeric(12,2);
    item record;
BEGIN
    IF coalesce(cardinality(p_products), 0) = 0
       OR cardinality(p_products) IS DISTINCT FROM cardinality(p_quantities)
       OR array_ndims(p_products) <> 1 OR array_ndims(p_quantities) <> 1
       OR EXISTS (SELECT FROM unnest(p_quantities) q WHERE q IS NULL OR q <= 0)
    THEN
        RAISE EXCEPTION 'Проверьте список товаров и количество';
    END IF;
    INSERT INTO market7.orders (user_id) VALUES (p_user)
    RETURNING id INTO v_order;
    FOR item IN
        SELECT id, sum(qty)::integer AS qty
        FROM unnest(p_products, p_quantities) AS u(id, qty)
        GROUP BY id ORDER BY id
    LOOP
        SELECT price INTO v_price FROM market7.products
        WHERE id = item.id AND is_active FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Товар % недоступен', item.id;
        END IF;
        UPDATE market7.stock
        SET quantity = quantity - item.qty, updated_at = clock_timestamp()
        WHERE product_id = item.id AND quantity >= item.qty;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Недостаточно товара %', item.id USING ERRCODE = 'P5001';
        END IF;
        INSERT INTO market7.order_items
            (order_id, product_id, quantity, unit_price)
        VALUES (v_order, item.id, item.qty, v_price);
    END LOOP;
    RETURN v_order;
END;
$$;

CREATE OR REPLACE FUNCTION market7.seller_revenue_period(
    p_seller bigint, p_from date, p_until date
) RETURNS numeric LANGUAGE plpgsql STABLE AS $$
DECLARE
    v_total numeric;
BEGIN
    IF p_from IS NULL OR p_until IS NULL OR p_from >= p_until THEN
        RAISE EXCEPTION 'Некорректный период';
    END IF;
    SELECT coalesce(sum(i.quantity * i.unit_price), 0) INTO v_total
    FROM market7.orders o
    JOIN market7.order_items i ON i.order_id = o.id
    JOIN market7.products p ON p.id = i.product_id
    WHERE p.seller_id = p_seller AND o.status = 'completed'
      AND o.created_at >= (p_from::timestamp AT TIME ZONE 'UTC')
      AND o.created_at < (p_until::timestamp AT TIME ZONE 'UTC');
    RETURN v_total;
END;
$$;

CREATE TABLE IF NOT EXISTS market7.price_history (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id bigint NOT NULL REFERENCES market7.products(id) ON DELETE RESTRICT,
    old_price numeric(12,2) NOT NULL,
    new_price numeric(12,2) NOT NULL CHECK (new_price <> old_price),
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    changed_by text NOT NULL DEFAULT current_user
);

CREATE OR REPLACE FUNCTION market7.log_price_change()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO market7.price_history (product_id, old_price, new_price)
    VALUES (NEW.id, OLD.price, NEW.price);
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_price_history
AFTER UPDATE OF price ON market7.products
FOR EACH ROW WHEN (OLD.price IS DISTINCT FROM NEW.price)
EXECUTE FUNCTION market7.log_price_change();

CREATE OR REPLACE FUNCTION market7.check_delivery_owner()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM market7.orders o
        JOIN market7.addresses a ON a.user_id = o.user_id
        WHERE o.id = NEW.order_id AND a.id = NEW.address_id
    ) THEN
        RAISE EXCEPTION 'Адрес не принадлежит покупателю' USING ERRCODE = 'P7001';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_delivery_owner
BEFORE INSERT OR UPDATE OF order_id, address_id ON market7.deliveries
FOR EACH ROW EXECUTE FUNCTION market7.check_delivery_owner();

CREATE OR REPLACE FUNCTION market7.keep_owner()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Нельзя менять владельца существующей записи'
        USING ERRCODE = 'P7002';
END;
$$;

CREATE OR REPLACE TRIGGER trg_order_owner
BEFORE UPDATE OF user_id ON market7.orders
FOR EACH ROW WHEN (OLD.user_id IS DISTINCT FROM NEW.user_id)
EXECUTE FUNCTION market7.keep_owner();

CREATE OR REPLACE TRIGGER trg_address_owner
BEFORE UPDATE OF user_id ON market7.addresses
FOR EACH ROW WHEN (OLD.user_id IS DISTINCT FROM NEW.user_id)
EXECUTE FUNCTION market7.keep_owner();

CREATE OR REPLACE TRIGGER trg_product_seller
BEFORE UPDATE OF seller_id ON market7.products
FOR EACH ROW WHEN (OLD.seller_id IS DISTINCT FROM NEW.seller_id)
EXECUTE FUNCTION market7.keep_owner();

CREATE OR REPLACE VIEW market7.seller_sales AS
SELECT s.id AS seller_id, s.name, count(DISTINCT o.id) AS orders_count,
       sum(i.quantity) AS units, sum(i.quantity * i.unit_price) AS revenue
FROM market7.orders o
JOIN market7.order_items i ON i.order_id = o.id
JOIN market7.products p ON p.id = i.product_id
JOIN market7.sellers s ON s.id = p.seller_id
WHERE o.status = 'completed'
GROUP BY s.id, s.name;

CREATE OR REPLACE VIEW market7.daily_sales AS
SELECT (o.created_at AT TIME ZONE 'UTC')::date AS day,
       count(DISTINCT o.id) AS orders_count, sum(i.quantity * i.unit_price) AS revenue
FROM market7.orders o JOIN market7.order_items i ON i.order_id = o.id
WHERE o.status = 'completed'
GROUP BY 1;

CREATE OR REPLACE VIEW market7.product_ratings AS
SELECT p.id AS product_id, p.title, count(r.id) AS reviews_count,
       round(avg(r.score), 2) AS rating
FROM market7.products p LEFT JOIN market7.reviews r ON r.product_id = p.id
GROUP BY p.id, p.title;

SET LOCAL TIME ZONE 'UTC';
DO $data$
BEGIN
    IF EXISTS (SELECT FROM market7.users) THEN
        RAISE NOTICE 'Учебные данные уже загружены. Повторная вставка пропущена.';
        RETURN;
    END IF;
    INSERT INTO users (full_name, email, phone, created_at)
    SELECT (ARRAY['Алексей', 'Мария', 'Иван', 'Анна', 'Дмитрий', 'Елена'])[(g - 1) % 6 + 1]
               || ' ' || (ARRAY['Иванов', 'Петрова', 'Соколов', 'Смирнова', 'Кузнецов', 'Попова'])[(g - 1) % 6 + 1]
               || ' ' || g,
           'user' || lpad(g::TEXT, 4, '0') || '@example.com',
           CASE WHEN g % 4 = 0 THEN NULL ELSE '+79' || lpad(g::TEXT, 9, '0') END,
           TIMESTAMPTZ '2026-09-01 00:00:00+00' + g * INTERVAL '1 minute'
    FROM generate_series(1, 1200) AS g
    ORDER BY g;

    CREATE TEMP TABLE m7_users ON COMMIT DROP AS
    SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id
    FROM users;

    INSERT INTO sellers (user_id, name, description, created_at)
    SELECT u.id, 'Магазин №' || lpad(u.n::TEXT, 2, '0'),
           CASE WHEN u.n % 5 = 0 THEN NULL ELSE 'Учебный магазин маркетплейса' END,
           TIMESTAMPTZ '2026-09-02 09:00:00+00'
    FROM m7_users AS u
    WHERE u.n <= 30
    ORDER BY u.n;

    CREATE TEMP TABLE m7_sellers ON COMMIT DROP AS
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
    JOIN m7_sellers AS s ON s.n = (g - 1) % 30 + 1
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

    CREATE TEMP TABLE m7_products ON COMMIT DROP AS
    SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id, price, is_active
    FROM products;

    CREATE TEMP TABLE m7_available_products ON COMMIT DROP AS
    SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id
    FROM m7_products
    WHERE is_active AND n % 51 > 0;

    INSERT INTO stock (product_id, quantity, updated_at)
    SELECT p.id, p.n % 51, TIMESTAMPTZ '2026-10-27 09:00:00+00'
    FROM m7_products AS p
    ORDER BY p.n;

    INSERT INTO addresses (user_id, city, street, house, apartment, postal_code)
    SELECT u.id,
           (ARRAY['Москва', 'Санкт-Петербург', 'Казань', 'Екатеринбург'])[(u.n - 1) % 4 + 1],
           'Учебная улица', (u.n % 100 + 1)::TEXT,
           CASE WHEN u.n % 3 = 0 THEN NULL ELSE (u.n % 200 + 1)::TEXT END,
           CASE WHEN u.n % 6 = 0 THEN NULL ELSE (100000 + u.n)::TEXT END
    FROM m7_users AS u
    ORDER BY u.n;

    INSERT INTO carts (user_id, created_at)
    SELECT u.id, TIMESTAMPTZ '2026-10-27 10:00:00+00'
    FROM m7_users AS u
    WHERE u.n <= 600
    ORDER BY u.n;

    INSERT INTO cart_items (cart_id, product_id, quantity)
    SELECT c.id, p.id, (u.n + j) % 3 + 1
    FROM carts AS c
    JOIN m7_users AS u ON u.id = c.user_id
    CROSS JOIN generate_series(1, 3) AS j
    JOIN m7_available_products AS p
        ON p.n = (u.n * 7 + j - 2) % (SELECT count(*) FROM m7_available_products) + 1
    ORDER BY u.n, j;

    INSERT INTO orders (user_id, status, created_at)
    SELECT u.id,
           (ARRAY['new', 'paid', 'shipped', 'completed', 'cancelled'])[(g - 1) % 5 + 1],
           TIMESTAMPTZ '2026-10-01 00:00:00+00'
               + ((g - 1) % 25) * INTERVAL '1 day'
               + ((g - 1) % 24) * INTERVAL '1 hour'
    FROM generate_series(1, 1200) AS g
    JOIN m7_users AS u ON u.n = (g - 1) % 800 + 1
    ORDER BY g;

    CREATE TEMP TABLE m7_orders ON COMMIT DROP AS
    SELECT row_number() OVER (ORDER BY id)::INTEGER AS n, id, user_id, status, created_at
    FROM orders;

    INSERT INTO order_items (order_id, product_id, quantity, unit_price)
    SELECT o.id, p.id, (o.n + j) % 3 + 1,
           round(p.price * CASE WHEN o.n % 4 = 0 THEN 0.95 ELSE 1 END, 2)
    FROM m7_orders AS o
    CROSS JOIN generate_series(1, 3) AS j
    JOIN m7_products AS p ON p.n = (o.n * 11 + j - 2) % 1600 + 1
    ORDER BY o.n, j;

    INSERT INTO payments (order_id, amount, status, paid_at, created_at)
    SELECT o.id, totals.amount,
           CASE WHEN o.status IN ('paid', 'shipped', 'completed') THEN 'succeeded'
                WHEN o.status = 'cancelled' THEN 'failed' ELSE 'pending' END,
           CASE WHEN o.status IN ('paid', 'shipped', 'completed')
                THEN o.created_at + INTERVAL '10 minutes' ELSE NULL END,
           o.created_at + INTERVAL '5 minutes'
    FROM m7_orders AS o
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
    FROM m7_orders AS o
    JOIN addresses AS a ON a.user_id = o.user_id
    ORDER BY o.n;

    INSERT INTO reviews (user_id, product_id, score, comment, created_at)
    SELECT DISTINCT ON (o.user_id, oi.product_id)
           o.user_id, oi.product_id,
           ((o.n + p.n) % 5 + 1)::SMALLINT,
           CASE WHEN (o.n + p.n) % 3 = 0 THEN NULL ELSE 'Покупка получена, товар проверен' END,
           o.created_at + INTERVAL '4 days'
    FROM m7_orders AS o
    JOIN order_items AS oi ON oi.order_id = o.id
    JOIN m7_products AS p ON p.id = oi.product_id
    WHERE o.status = 'completed'
    ORDER BY o.user_id, oi.product_id, o.created_at, o.id;

    UPDATE market7.products AS p
    SET specs = CASE c.name
        WHEN 'Смартфоны' THEN jsonb_build_object(
            'storage_gb', CASE WHEN p.id % 400 = 1 THEN 1024 ELSE 128 END,
            'screen', jsonb_build_object('type', 'OLED', 'hz', 120))
        WHEN 'Ноутбуки' THEN jsonb_build_object(
            'ram_gb', CASE WHEN p.id % 16 = 2 THEN 16 ELSE 32 END, 'ssd_gb', 512)
        WHEN 'Футболки' THEN '{"size":"M","fabric":"cotton"}'::jsonb
        WHEN 'Куртки' THEN '{"size":"L","season":"winter"}'::jsonb
        WHEN 'Инструменты' THEN jsonb_build_object('pieces', 12 + p.id % 41)
        WHEN 'Посуда' THEN '{"material":"glass","pieces":6}'::jsonb
        ELSE jsonb_build_object('pages', 150 + p.id % 400, 'language', 'ru')
    END
    FROM market7.categories AS c
    WHERE c.id = p.category_id AND p.specs = '{}'::jsonb;
END;
$data$;

CREATE INDEX IF NOT EXISTS idx_prices
    ON market7.products (price, id);
CREATE INDEX IF NOT EXISTS idx_dispatch
    ON market7.orders (created_at DESC, id DESC)
    WHERE status IN ('paid', 'shipped');
CREATE INDEX IF NOT EXISTS idx_specs
    ON market7.products USING gin (specs jsonb_path_ops);

ANALYZE market7.products;
ANALYZE market7.orders;

COMMIT;

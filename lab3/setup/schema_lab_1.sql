BEGIN;
DROP SCHEMA IF EXISTS marketplace CASCADE;
CREATE SCHEMA marketplace;
SET LOCAL search_path TO marketplace, public;

CREATE TABLE users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name TEXT NOT NULL CHECK (btrim(full_name) <> ''),
    email TEXT NOT NULL UNIQUE
        CHECK (email = lower(btrim(email)) AND email LIKE '%_@_%._%'),
    phone TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE sellers (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    name TEXT NOT NULL CHECK (btrim(name) <> ''),
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE categories (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parent_id BIGINT REFERENCES categories(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    name TEXT NOT NULL UNIQUE CHECK (btrim(name) <> ''),
    CONSTRAINT categories_not_own_parent CHECK (parent_id <> id)
);

CREATE TABLE products (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    seller_id BIGINT NOT NULL REFERENCES sellers(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    category_id BIGINT NOT NULL REFERENCES categories(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    title TEXT NOT NULL CHECK (btrim(title) <> ''),
    description TEXT,
    price NUMERIC(12,2) NOT NULL CHECK (price > 0 AND price <> 'NaN'::NUMERIC),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE stock (
    product_id BIGINT PRIMARY KEY REFERENCES products(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    quantity INTEGER NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE carts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL UNIQUE REFERENCES users(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE cart_items (
    cart_id BIGINT NOT NULL REFERENCES carts(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    product_id BIGINT NOT NULL REFERENCES products(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    PRIMARY KEY (cart_id, product_id)
);

CREATE TABLE orders (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    status TEXT NOT NULL DEFAULT 'new'
        CHECK (status IN ('new', 'paid', 'shipped', 'completed', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE order_items (
    order_id BIGINT NOT NULL REFERENCES orders(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    product_id BIGINT NOT NULL REFERENCES products(id)
        ON DELETE RESTRICT ON UPDATE RESTRICT,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(12,2) NOT NULL
        CHECK (unit_price > 0 AND unit_price <> 'NaN'::NUMERIC),
    PRIMARY KEY (order_id, product_id)
);

CREATE TABLE payments (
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

CREATE TABLE reviews (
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

CREATE TABLE addresses (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id)
        ON DELETE CASCADE ON UPDATE RESTRICT,
    city TEXT NOT NULL CHECK (btrim(city) <> ''),
    street TEXT NOT NULL CHECK (btrim(street) <> ''),
    house TEXT NOT NULL CHECK (btrim(house) <> ''),
    apartment TEXT,
    postal_code VARCHAR(6) CHECK (postal_code ~ '^[0-9]{6}$')
);

CREATE TABLE deliveries (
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

COMMIT;

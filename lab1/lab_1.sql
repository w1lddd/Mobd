-- Лабораторная работа 1. Проектирование БД маркетплейса.
-- PostgreSQL 15+. Выполнять в отдельной учебной базе.
-- ВНИМАНИЕ: повторный запуск удаляет ВСЕ объекты и данные схемы marketplace.
-- Остальные схемы не пересоздаются. Внешние зависимости от marketplace
-- также могут быть удалены CASCADE; не используйте этот скрипт в рабочей БД.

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

COMMENT ON SCHEMA marketplace IS 'Учебная БД маркетплейса, лабораторная работа 1';
COMMENT ON TABLE users IS 'Учётные записи покупателей и владельцев магазинов';
COMMENT ON TABLE sellers IS 'Магазины продавцов; пользователь может владеть несколькими магазинами';
COMMENT ON TABLE categories IS 'Категории товаров со ссылкой на родительскую категорию';
COMMENT ON TABLE products IS 'Карточки товаров с текущей ценой каталога';
COMMENT ON TABLE stock IS 'Остаток товара на единственном логическом складе';
COMMENT ON TABLE carts IS 'Текущие корзины; не более одной корзины на пользователя';
COMMENT ON TABLE cart_items IS 'Товары корзин и их количества';
COMMENT ON TABLE orders IS 'Заказы покупателей; сумма вычисляется по позициям';
COMMENT ON TABLE order_items IS 'Позиции заказов с ценой на момент покупки';
COMMENT ON TABLE payments IS 'Попытки оплаты и частичные платежи по заказам';
COMMENT ON TABLE reviews IS 'Не более одного отзыва пользователя о товаре';
COMMENT ON TABLE addresses IS 'Адреса пользователей; используемый адрес хранится как неизменяемая версия';
COMMENT ON TABLE deliveries IS 'Не более одной доставки заказа в учебной модели';

COMMENT ON COLUMN users.id IS 'Идентификатор пользователя';
COMMENT ON COLUMN users.full_name IS 'Имя пользователя, непустая строка';
COMMENT ON COLUMN users.email IS 'Уникальный email в нижнем регистре без пробелов по краям; проверка формата упрощена';
COMMENT ON COLUMN users.phone IS 'Контактный телефон; может отсутствовать';
COMMENT ON COLUMN users.created_at IS 'Момент регистрации';
COMMENT ON COLUMN sellers.id IS 'Идентификатор магазина';
COMMENT ON COLUMN sellers.user_id IS 'Владелец магазина';
COMMENT ON COLUMN sellers.name IS 'Название магазина';
COMMENT ON COLUMN sellers.description IS 'Описание магазина';
COMMENT ON COLUMN sellers.created_at IS 'Момент регистрации магазина';
COMMENT ON COLUMN categories.id IS 'Идентификатор категории';
COMMENT ON COLUMN categories.parent_id IS 'Родительская категория; NULL у корня';
COMMENT ON COLUMN categories.name IS 'Глобально уникальное название категории в учебной модели';
COMMENT ON COLUMN products.id IS 'Идентификатор товара';
COMMENT ON COLUMN products.seller_id IS 'Магазин продавца';
COMMENT ON COLUMN products.category_id IS 'Категория товара';
COMMENT ON COLUMN products.title IS 'Название товара';
COMMENT ON COLUMN products.description IS 'Описание товара';
COMMENT ON COLUMN products.price IS 'Текущая положительная цена в рублях';
COMMENT ON COLUMN products.is_active IS 'Доступна ли карточка товара покупателям';
COMMENT ON COLUMN products.created_at IS 'Момент создания карточки';
COMMENT ON COLUMN stock.product_id IS 'Товар; одновременно первичный и внешний ключ';
COMMENT ON COLUMN stock.quantity IS 'Неотрицательный доступный остаток';
COMMENT ON COLUMN stock.updated_at IS 'Момент изменения остатка; при UPDATE задаётся приложением';
COMMENT ON COLUMN carts.id IS 'Идентификатор корзины';
COMMENT ON COLUMN carts.user_id IS 'Владелец единственной текущей корзины';
COMMENT ON COLUMN carts.created_at IS 'Момент создания корзины';
COMMENT ON COLUMN cart_items.cart_id IS 'Корзина; первая часть составного ключа';
COMMENT ON COLUMN cart_items.product_id IS 'Товар; вторая часть составного ключа';
COMMENT ON COLUMN cart_items.quantity IS 'Положительное количество товара';
COMMENT ON COLUMN orders.id IS 'Идентификатор заказа';
COMMENT ON COLUMN orders.user_id IS 'Покупатель, оформивший заказ';
COMMENT ON COLUMN orders.status IS 'Состояние заказа';
COMMENT ON COLUMN orders.created_at IS 'Момент оформления заказа';
COMMENT ON COLUMN order_items.order_id IS 'Заказ; первая часть составного ключа';
COMMENT ON COLUMN order_items.product_id IS 'Товар; вторая часть составного ключа';
COMMENT ON COLUMN order_items.quantity IS 'Положительное количество купленного товара';
COMMENT ON COLUMN order_items.unit_price IS 'Зафиксированная цена единицы товара при покупке';
COMMENT ON COLUMN payments.id IS 'Идентификатор платежа или попытки оплаты';
COMMENT ON COLUMN payments.order_id IS 'Оплачиваемый заказ';
COMMENT ON COLUMN payments.amount IS 'Положительная сумма платежа в рублях';
COMMENT ON COLUMN payments.status IS 'Состояние попытки оплаты';
COMMENT ON COLUMN payments.paid_at IS 'Момент успешной оплаты; задан только для succeeded';
COMMENT ON COLUMN payments.created_at IS 'Момент создания попытки оплаты';
COMMENT ON COLUMN reviews.id IS 'Идентификатор отзыва';
COMMENT ON COLUMN reviews.user_id IS 'Автор отзыва';
COMMENT ON COLUMN reviews.product_id IS 'Оцениваемый товар';
COMMENT ON COLUMN reviews.score IS 'Оценка от 1 до 5';
COMMENT ON COLUMN reviews.comment IS 'Текст отзыва; необязателен';
COMMENT ON COLUMN reviews.created_at IS 'Момент публикации отзыва';
COMMENT ON COLUMN addresses.id IS 'Идентификатор адреса';
COMMENT ON COLUMN addresses.user_id IS 'Владелец адреса';
COMMENT ON COLUMN addresses.city IS 'Город';
COMMENT ON COLUMN addresses.street IS 'Улица';
COMMENT ON COLUMN addresses.house IS 'Номер дома, включая корпус при необходимости';
COMMENT ON COLUMN addresses.apartment IS 'Квартира или помещение; может отсутствовать';
COMMENT ON COLUMN addresses.postal_code IS 'Шестизначный почтовый индекс РФ; может отсутствовать';
COMMENT ON COLUMN deliveries.id IS 'Идентификатор доставки';
COMMENT ON COLUMN deliveries.order_id IS 'Доставляемый заказ; не более одной доставки';
COMMENT ON COLUMN deliveries.address_id IS 'Адрес назначения';
COMMENT ON COLUMN deliveries.status IS 'Состояние доставки';
COMMENT ON COLUMN deliveries.tracking_number IS 'Уникальный номер отслеживания; может отсутствовать';
COMMENT ON COLUMN deliveries.delivery_date IS 'Фактический момент вручения; задан только для delivered';

COMMIT;

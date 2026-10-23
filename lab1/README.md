# Лабораторная работа №1

**Тема:** проектирование и создание структуры базы данных маркетплейса.  
**Выполнил:** ____________________  
**Группа:** __________  
**Преподаватель:** Егор Худобородов.  
**Среда:** PostgreSQL 18, pgAdmin 4.

**Цель:** спроектировать таблицы маркетплейса, определить связи между ними и создать структуру базы данных средствами SQL.

## Задание 1 Анализ предметной области

Маркетплейс объединяет покупателей и магазины. Магазины размещают товары, покупатели добавляют их в корзину, оформляют заказы, оплачивают покупки и оставляют отзывы.

**Принятые бизнес-правила:**

- У магазина один владелец; пользователь может владеть несколькими магазинами.
- Email пользователя уникален и хранится в нижнем регистре.
- Каждый товар относится к одному продавцу и одной категории; цена положительна.
- Категория может иметь родителя; у корневой категории `parent_id IS NULL`.
- На товар приходится не более одной записи складского остатка; количество неотрицательно.
- У пользователя не более одной текущей корзины; товар встречается в ней один раз.
- Заказ принадлежит одному покупателю, количество в позиции положительно. Цена покупки фиксируется в позиции заказа.
- По заказу возможны несколько попыток оплаты и частичные платежи. В модели предусмотрена одна доставка на заказ.
- Пользователь оставляет не более одного отзыва на товар, оценка — от 1 до 5.

**Результат:** выделены 13 сущностей: `users`, `sellers`, `categories`, `products`, `stock`, `carts`, `cart_items`, `orders`, `order_items`, `payments`, `reviews`, `addresses`, `deliveries`.

## Задание 2 ER-диаграмма

![ER-диаграмма из pgAdmin](pgadmin_diagram.png)

**Связи:** продавец и товары — 1:N; заказы и товары — M:N через `order_items`; корзины и товары — M:N через `cart_items`. Иерархия категорий реализована ссылкой `categories.parent_id → categories.id`.

Диаграмма получена в pgAdmin 4 из созданной базы `marketplace_lab`. Сохранён [ER-проект](lab_1_pgadmin.pgerd).

## Задание 3 Нормализация до 3НФ

До нормализации название магазина могло повторяться у каждого его товара:

| product_id | title | seller_id | seller_name |
| --- | --- | --- | --- |
| 101 | Клавиатура | 7 | Техномир |
| 102 | Мышь | 7 | Техномир |

Зависимость `product_id → seller_id → seller_name` транзитивная. При переименовании магазина пришлось бы изменять несколько строк — это аномалия обновления. Удаление последнего товара потеряло бы сведения о магазине, а независимое добавление магазина без товара оказалось бы затруднено.

**Решение:** сведения о магазине выделены в `sellers`, в товаре хранится только ссылка `seller_id`:

```text
sellers(id, user_id, name, description, created_at)
products(id, seller_id, category_id, title, description, price, ...)
```

- **1НФ:** значения атомарны; позиции заказа и корзины хранятся отдельными строками.
- **2НФ:** количество в позиции зависит от всей пары ключей, например `(order_id, product_id)`.
- **3НФ:** имя пользователя, название магазина и категории хранятся в своих таблицах, транзитивные зависимости устранены.

`order_items.unit_price` хранит цену конкретной покупки. Она может отличаться от текущей `products.price`, поэтому это самостоятельный исторический факт.

## Задание 4 Первичные ключи

| Таблица | Первичный ключ | Обоснование |
| --- | --- | --- |
| users | id | Суррогатный идентификатор IDENTITY |
| sellers | id | Суррогатный идентификатор IDENTITY |
| categories | id | Суррогатный идентификатор IDENTITY |
| products | id | Суррогатный идентификатор IDENTITY |
| stock | product_id | Общий с товаром ключ; не более одной записи остатка |
| carts | id | Суррогатный идентификатор IDENTITY |
| cart_items | cart_id, product_id | Составной ключ пары связей; запрещает повтор товара в одном документе |
| orders | id | Суррогатный идентификатор IDENTITY |
| order_items | order_id, product_id | Составной ключ пары связей; запрещает повтор товара в одном документе |
| payments | id | Суррогатный идентификатор IDENTITY |
| reviews | id | Суррогатный идентификатор IDENTITY |
| addresses | id | Суррогатный идентификатор IDENTITY |
| deliveries | id | Суррогатный идентификатор IDENTITY |

Для самостоятельных сущностей выбран `BIGINT GENERATED ALWAYS AS IDENTITY`: идентификатор стабилен и не зависит от изменения имени или email. Для позиций используются составные ключи, а `stock.product_id` одновременно является PK и FK.

## Задание 5 Создание таблиц средствами SQL

**Текст SQL:** ниже приведены все команды создания структуры. Полный исполняемый файл — [lab_1.sql](lab_1.sql).

```sql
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
```

**Назначение ограничений:** `NOT NULL` задаёт обязательные поля, `UNIQUE` запрещает дубликаты, `CHECK` проверяет цену, количество, оценки и статусы, `DEFAULT` подставляет начальные значения. Внешние ключи обеспечивают существование связанных объектов.

`ON DELETE RESTRICT` защищает значимые связанные записи, например товар из позиции заказа. `ON DELETE CASCADE` удаляет зависимые позиции вместе с корзиной или заказом. Во всех FK задано `ON UPDATE RESTRICT`.

**Результат выполнения в pgAdmin:**

![Успешное выполнение SQL в pgAdmin](pgadmin_execution.png)

```text
NOTICE:  schema "marketplace" does not exist, skipping
COMMIT

Query returned successfully in 1 secs 355 msec.
```

![Список 13 созданных таблиц](pgadmin_tables.png)

Создана схема `marketplace` в базе `marketplace_lab`: 13 таблиц, 63 столбца, 13 первичных и 17 внешних ключей. Уведомление `NOTICE` при первом запуске означает, что удаляемой схемы ещё не было. `COMMIT` подтверждает успешное завершение транзакции.

**Границы модели:** приняты один склад, одна валюта (рубль) и одна доставка на заказ. Непустота оформленного заказа, запрет длинных циклов категорий, принадлежность адреса покупателю, неизменность используемого адреса и согласование платежей со статусом заказа требуют контроля приложением или дополнительными триггерами; приведённый DDL их не обеспечивает. `DEFAULT now()` не обновляет `stock.updated_at` при последующих изменениях.

## Задание 6 Словарь данных

Для каждой таблицы указаны столбцы, типы, ограничения и назначение.

<details>
<summary>Развернуть словарь всех 13 таблиц</summary>

Обозначения: NN = NOT NULL; UQ = UNIQUE; I = GENERATED ALWAYS AS IDENTITY; D = DEFAULT. Для любого FK задано ON UPDATE RESTRICT. Столбцы и типы сверены с созданной базой.

### Пользователи users

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор пользователя |
| full_name | TEXT | NN; CHECK непустое значение | Имя пользователя, непустая строка |
| email | TEXT | NN; UQ; CHECK lower(trim); простой формат email | Адрес электронной почты; упрощённая проверка формата |
| phone | TEXT | NULL допустим | Контактный телефон; может отсутствовать |
| created_at | TIMESTAMPTZ | NN; D now() | Момент регистрации |

Email приводится к нижнему регистру до вставки. CHECK проверяет лишь упрощённый шаблон, а не существование почтового ящика.

### Магазины sellers

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор магазина |
| user_id | BIGINT | NN; FK → users.id; DELETE RESTRICT | Владелец магазина |
| name | TEXT | NN; CHECK непустое значение | Название магазина |
| description | TEXT | NULL допустим | Описание магазина |
| created_at | TIMESTAMPTZ | NN; D now() | Момент регистрации магазина |

### Категории categories

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор категории |
| parent_id | BIGINT | NULL допустим; FK → categories.id; DELETE RESTRICT; CHECK parent_id <> id | Родительская категория; NULL у корня |
| name | TEXT | NN; UQ; CHECK непустое значение | Название; в учебной модели уникально во всём каталоге |

NULL в parent_id разрешён. CHECK запрещает только непосредственную самоссылку; более длинные циклы требуют отдельного контроля.

### Товары products

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор товара |
| seller_id | BIGINT | NN; FK → sellers.id; DELETE RESTRICT | Магазин продавца |
| category_id | BIGINT | NN; FK → categories.id; DELETE RESTRICT | Категория товара |
| title | TEXT | NN; CHECK непустое значение | Название товара |
| description | TEXT | NULL допустим | Описание товара |
| price | NUMERIC(12,2) | NN; CHECK > 0; не NaN | Текущая положительная цена в рублях |
| is_active | BOOLEAN | NN; D true | Доступна ли карточка товара покупателям |
| created_at | TIMESTAMPTZ | NN; D now() | Момент создания карточки |

### Остатки stock

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| product_id | BIGINT | NN; PK; FK → products.id; DELETE CASCADE | Товар; одновременно первичный и внешний ключ |
| quantity | INTEGER | NN; D 0; CHECK >= 0 | Неотрицательный доступный остаток |
| updated_at | TIMESTAMPTZ | NN; D now() | Момент изменения остатка; UPDATE задаёт приложение |

Связь products → stock имеет вид 1 → 0..1. DEFAULT now() действует при вставке и сам по себе не обновляет updated_at.

### Корзины carts

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор корзины |
| user_id | BIGINT | NN; UQ; FK → users.id; DELETE CASCADE | Владелец текущей корзины |
| created_at | TIMESTAMPTZ | NN; D now() | Момент создания корзины |

### Позиции корзины cart_items

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| cart_id | BIGINT | NN; часть PK; FK → carts.id; DELETE CASCADE | Корзина; первая часть составного ключа |
| product_id | BIGINT | NN; часть PK; FK → products.id; DELETE CASCADE | Товар; вторая часть составного ключа |
| quantity | INTEGER | NN; D 1; CHECK > 0 | Положительное количество товара |

Первичный ключ составной: (cart_id, product_id). Обе части обязательны; количество зависит от всей пары.

### Заказы orders

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор заказа |
| user_id | BIGINT | NN; FK → users.id; DELETE RESTRICT | Покупатель, оформивший заказ |
| status | TEXT | NN; D 'new'; CHECK new / paid / shipped / completed / cancelled | Состояние заказа |
| created_at | TIMESTAMPTZ | NN; D now() | Момент оформления заказа |

### Позиции заказа order_items

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| order_id | BIGINT | NN; часть PK; FK → orders.id; DELETE CASCADE | Заказ; первая часть составного ключа |
| product_id | BIGINT | NN; часть PK; FK → products.id; DELETE RESTRICT | Товар; вторая часть составного ключа |
| quantity | INTEGER | NN; CHECK > 0 | Положительное количество купленного товара |
| unit_price | NUMERIC(12,2) | NN; CHECK > 0; не NaN | Зафиксированная цена единицы товара при покупке |

Первичный ключ составной: (order_id, product_id). unit_price хранит фактическую цену покупки, а не текущую цену каталога.

### Платежи payments

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор платежа или попытки оплаты |
| order_id | BIGINT | NN; FK → orders.id; DELETE RESTRICT | Оплачиваемый заказ |
| amount | NUMERIC(12,2) | NN; CHECK > 0; не NaN | Положительная сумма платежа в рублях |
| status | TEXT | NN; D 'pending'; CHECK pending / succeeded / failed | Состояние попытки оплаты |
| paid_at | TIMESTAMPTZ | NULL допустим; CHECK зависит от status; см. ниже | Момент успешной оплаты; задан только для succeeded |
| created_at | TIMESTAMPTZ | NN; D now() | Момент создания попытки оплаты |

CHECK: при status = succeeded значение paid_at обязательно и не раньше created_at; при pending или failed paid_at должно быть NULL.

### Отзывы reviews

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор отзыва |
| user_id | BIGINT | NN; FK → users.id; DELETE CASCADE | Автор отзыва |
| product_id | BIGINT | NN; FK → products.id; DELETE CASCADE | Оцениваемый товар |
| score | SMALLINT | NN; CHECK 1..5 | Оценка от 1 до 5 |
| comment | TEXT | NULL допустим | Текст отзыва; необязателен |
| created_at | TIMESTAMPTZ | NN; D now() | Момент публикации отзыва |

Дополнительное составное UNIQUE(user_id, product_id) запрещает второй отзыв того же автора об одном товаре.

### Адреса addresses

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор версии адреса |
| user_id | BIGINT | NN; FK → users.id; DELETE CASCADE | Владелец адреса |
| city | TEXT | NN; CHECK непустое значение | Город |
| street | TEXT | NN; CHECK непустое значение | Улица |
| house | TEXT | NN; CHECK непустое значение | Дом и корпус при необходимости |
| apartment | TEXT | NULL допустим | Квартира или помещение; может отсутствовать |
| postal_code | VARCHAR(6) | NULL допустим; CHECK 6 цифр, если задан | Необязательный почтовый индекс РФ |

Используемый в доставке адрес считается неизменяемой версией. Для нового адреса создаётся новая строка; запрет изменения полей обеспечивает приложение.

### Доставки deliveries

| Столбец | Тип | Ограничения | Назначение |
| --- | --- | --- | --- |
| id | BIGINT | NN; PK; I | Идентификатор доставки |
| order_id | BIGINT | NN; UQ; FK → orders.id; DELETE RESTRICT | Доставляемый заказ; не более одной доставки |
| address_id | BIGINT | NN; FK → addresses.id; DELETE RESTRICT | Адрес назначения |
| status | TEXT | NN; D 'pending'; CHECK pending / shipped / delivered / cancelled | Состояние доставки |
| tracking_number | TEXT | NULL допустим; UQ; CHECK непустое, если задано | Уникальный номер отслеживания; может отсутствовать |
| delivery_date | TIMESTAMPTZ | NULL допустим; CHECK зависит от status; см. ниже | Фактический момент вручения; задан только для delivered |

CHECK: при status = delivered дата delivery_date обязательна; при pending, shipped или cancelled она должна быть NULL. Все ON UPDATE имеют правило RESTRICT.

</details>

## Задание 7 Повторяемый скрипт

Все команды собраны в [lab_1.sql](lab_1.sql). В начале скрипта схема удаляется и создаётся заново, поэтому его повторное выполнение воссоздаёт структуру с нуля. Операции выполняются в транзакции `BEGIN … COMMIT`.

Запуск из терминала в папке работы, если учебная база уже создана:

```bash
psql -v ON_ERROR_STOP=1 -d marketplace_lab -f lab_1.sql
```

Скрипт предназначен для отдельной учебной базы: `DROP SCHEMA … CASCADE` удаляет данные схемы и внешние зависимости от её объектов.

## Вывод

Спроектирована и создана база маркетплейса в 3НФ. Реализованы связи 1:N и M:N, иерархия категорий, первичные и внешние ключи, ограничения целостности. Структура создана в PostgreSQL через pgAdmin, по ней сформирована ER-диаграмма.

Ответы для устной защиты вынесены в отдельный файл [defense_notes.md](defense_notes.md).

**Источник задания:** учебное пособие МОБД, лабораторная работа №1, с. 13–18.

# Лабораторная работа №2

**Тема:** базовые SQL-запросы и фильтрация данных.  
**Выполнил:** ____________________  
**Группа:** __________  
**Преподаватель:** Егор Худобородов.  
**СУБД:** PostgreSQL, схема `marketplace` из первой лабораторной.

**Цель:** наполнить базу маркетплейса согласованными тестовыми данными и освоить `SELECT`, фильтрацию, удаление дубликатов, сортировку и постраничный вывод.

## Как запустить в pgAdmin

1. Слева выбрать базу `marketplace_lab` и открыть **Tools → Query Tool**.
2. Открыть [seed_lab_2.sql](seed_lab_2.sql) через значок папки и выполнить весь файл. Он наполняет существующие пустые таблицы первой лабы. Ожидаемый результат — `COMMIT`, без ошибок.
3. Открыть [lab_2.sql](lab_2.sql). Выделять один запрос целиком, включая `;`, и нажимать кнопку выполнения. Результат смотреть в **Data Output**. В файле 9 запросов в том же порядке, что в отчёте.
4. Для проверки открыть [check_lab_2.sql](check_lab_2.sql). Выполнить отдельно первый запрос — количество строк во всех таблицах; затем второй — 14 проверок согласованности, ожидается `OK` во всех строках.

Если схема первой лабы отсутствует, сначала создать её файлом [schema_lab_1.sql](schema_lab_1.sql) в отдельной учебной базе. Это точная копия DDL первой лабы. **Не запускать его поверх нужных данных: он удаляет и пересоздаёт схему `marketplace`.** Для уже созданной пустой схемы этот шаг не нужен.

Наполнение запускается один раз. При повторном запуске оно сообщает, что данные уже есть, и ничего не удаляет. После такой ошибки выполнить `ROLLBACK;`, затем переходить к запросам; повторное создание схемы для просмотра результатов не требуется.

## Задание 1. Наполнение всех таблиц

**Назначение:** заполнить все 13 таблиц, включая не менее 1000 товаров и 1000 заказов.

Использованы `INSERT ... SELECT` и `generate_series`. Значения рассчитываются по номеру строки: остаток от деления задаёт категорию, статус, цену и наличие `NULL`. Генерация воспроизводима, поэтому результаты можно проверить повторно на чистой схеме. Временные таблицы сопоставляют номера с реально выданными `IDENTITY`, после `COMMIT` они удаляются. Начало идентификаторов с единицы не требуется.

Тестовые данные синтетические. У каждой корзины и заказа по три разных товара. Сумма попытки платежа равна сумме позиций заказа; успешная оплата указана только для оплаченных, отправленных и завершённых заказов. Доставки используют адреса покупателей, отзывы относятся к полученным покупкам. Встречаются пустые описания, неактивные товары и все пять статусов заказа. Часть исторических цен отличается от текущих.

**Текст SQL:** полный исполняемый файл — [seed_lab_2.sql](seed_lab_2.sql).

<details>
<summary>Показать полный SQL наполнения</summary>

```sql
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
```

</details>

**Результат:** 15 962 строки в 13 таблицах.

| table_name | row_count |
| --- | --- |
| addresses | 1200 |
| cart_items | 1800 |
| carts | 600 |
| categories | 12 |
| deliveries | 1200 |
| order_items | 3600 |
| orders | 1200 |
| payments | 1200 |
| products | 1600 |
| reviews | 720 |
| sellers | 30 |
| stock | 1600 |
| users | 1200 |

В товарах 1600 строк, в заказах 1200 — требуемый минимум выполнен. Запрос для проверки количества строк находится в начале [check_lab_2.sql](check_lab_2.sql).

## Запросы: задания 2–6

Ниже для каждого запроса приведены текст, назначение и фрагмент фактического результата — это также выполняет задание 7 методички. Результаты получены на чистой схеме с идентификаторами от 1. Если последовательности уже использовались, значения `id` могут отличаться.

### Задание 2. DISTINCT и псевдонимы

**Назначение:** Вывести различные сочетания категории и цены. Повторяющиеся сочетания у разных товаров удаляются из результата, названия столбцов заданы через AS.

```sql
SELECT DISTINCT category_id AS category, price AS price_rub
FROM marketplace.products
ORDER BY category, price_rub;
```

**Результат:** первые 5 строк из 160.

| category | price_rub |
| --- | --- |
| 5 | 1500.00 |
| 5 | 1650.00 |
| 5 | 1800.00 |
| 5 | 1950.00 |
| 5 | 2100.00 |

[Полный результат CSV](results/distinct.csv).

### Задание 3. AND, OR и скобки

**Назначение:** Найти активные смартфоны дешевле 14 000 рублей или активные книги не дороже 1000 рублей. Скобки обеспечивают применение is_active к обеим альтернативам.

```sql
SELECT id, title, price, is_active
FROM marketplace.products
WHERE is_active
  AND ((title ILIKE 'Смартфон%' AND price < 14000)
       OR (title ILIKE 'Книга%' AND price <= 1000))
ORDER BY id;
```

**Результат:** первые 5 строк из 173.

| id | title | price | is_active |
| --- | --- | --- | --- |
| 1 | Смартфон №0001 | 12000.00 | true |
| 3 | Книга художественная №0003 | 350.00 | true |
| 4 | Книга учебная №0004 | 900.00 | true |
| 9 | Смартфон №0009 | 12150.00 | true |
| 11 | Книга художественная №0011 | 500.00 | true |

[Полный результат CSV](results/conditions.csv).

### Задание 4. Предикат BETWEEN

**Назначение:** Выбрать товары с ценой от 600 до 1500 рублей включительно.

```sql
SELECT id, title, price
FROM marketplace.products
WHERE price BETWEEN 600 AND 1500
ORDER BY price ASC, id ASC;
```

**Результат:** первые 5 строк из 250.

| id | title | price |
| --- | --- | --- |
| 5 | Футболка №0005 | 600.00 |
| 165 | Футболка №0165 | 600.00 |
| 325 | Футболка №0325 | 600.00 |
| 485 | Футболка №0485 | 600.00 |
| 645 | Футболка №0645 | 600.00 |

[Полный результат CSV](results/between.csv).

### Задание 4. Предикат IN

**Назначение:** Выбрать оплаченные и отправленные заказы, начиная с самых новых. Идентификатор уточняет порядок при совпадении дат.

```sql
SELECT id, user_id, status, created_at
FROM marketplace.orders
WHERE status IN ('paid', 'shipped')
ORDER BY created_at DESC, id DESC;
```

**Результат:** первые 5 строк из 480.

| id | user_id | status | created_at |
| --- | --- | --- | --- |
| 648 | 648 | shipped | 2026-10-23T23:00:00.000Z |
| 48 | 48 | shipped | 2026-10-23T23:00:00.000Z |
| 623 | 623 | shipped | 2026-10-23T22:00:00.000Z |
| 23 | 23 | shipped | 2026-10-23T22:00:00.000Z |
| 1198 | 398 | shipped | 2026-10-23T21:00:00.000Z |

[Полный результат CSV](results/in.csv).

### Задание 4. Предикат ILIKE

**Назначение:** Найти товары, в названии которых встречается слово «смартфон», без учёта регистра. Символ % обозначает любую последовательность символов.

```sql
SELECT id, title, price
FROM marketplace.products
WHERE title ILIKE '%смартфон%'
ORDER BY id;
```

**Результат:** первые 5 строк из 200.

| id | title | price |
| --- | --- | --- |
| 1 | Смартфон №0001 | 12000.00 |
| 9 | Смартфон №0009 | 12150.00 |
| 17 | Смартфон №0017 | 12300.00 |
| 25 | Смартфон №0025 | 12450.00 |
| 33 | Смартфон №0033 | 12600.00 |

[Полный результат CSV](results/ilike.csv).

### Задание 4. IS NULL и COALESCE

**Назначение:** Найти товары без описания. COALESCE заменяет NULL текстом «Нет описания» только в выводе, не меняя таблицу.

```sql
SELECT id, title, COALESCE(description, 'Нет описания') AS description
FROM marketplace.products
WHERE description IS NULL
ORDER BY id;
```

**Результат:** первые 5 строк из 320.

| id | title | description |
| --- | --- | --- |
| 5 | Футболка №0005 | Нет описания |
| 10 | Ноутбук №0010 | Нет описания |
| 15 | Набор посуды №0015 | Нет описания |
| 20 | Книга учебная №0020 | Нет описания |
| 25 | Смартфон №0025 | Нет описания |

[Полный результат CSV](results/null.csv).

### Задание 5. Сортировка в разных направлениях

**Назначение:** Вывести активные товары: сначала дорогие, а при равной цене — по названию по возрастанию. id дополнительно обеспечивает однозначный порядок.

```sql
SELECT id, title, price
FROM marketplace.products
WHERE is_active
ORDER BY price DESC, title ASC, id ASC;
```

**Результат:** первые 5 строк из 1372.

| id | title | price |
| --- | --- | --- |
| 314 | Ноутбук №0314 | 42850.00 |
| 474 | Ноутбук №0474 | 42850.00 |
| 634 | Ноутбук №0634 | 42850.00 |
| 794 | Ноутбук №0794 | 42850.00 |
| 954 | Ноутбук №0954 | 42850.00 |

[Полный результат CSV](results/sort.csv).

### Задание 6. Первая страница товаров

**Назначение:** Получить первые 10 товаров по возрастанию цены. id делает порядок устойчивым при одинаковой цене.

```sql
SELECT id, title, price
FROM marketplace.products
ORDER BY price ASC, id ASC
LIMIT 10 OFFSET 0;
```

**Результат:** все 10 строк.

| id | title | price |
| --- | --- | --- |
| 7 | Набор посуды №0007 | 250.00 |
| 167 | Набор посуды №0167 | 250.00 |
| 327 | Набор посуды №0327 | 250.00 |
| 487 | Набор посуды №0487 | 250.00 |
| 647 | Набор посуды №0647 | 250.00 |
| 807 | Набор посуды №0807 | 250.00 |
| 967 | Набор посуды №0967 | 250.00 |
| 1127 | Набор посуды №1127 | 250.00 |
| 1287 | Набор посуды №1287 | 250.00 |
| 1447 | Набор посуды №1447 | 250.00 |

[Полный результат CSV](results/page1.csv).

### Задание 6. Вторая страница товаров

**Назначение:** Пропустить первые 10 товаров в том же порядке и вернуть следующие 10. Для страницы n с размером 10 смещение равно (n - 1) * 10.

```sql
SELECT id, title, price
FROM marketplace.products
ORDER BY price ASC, id ASC
LIMIT 10 OFFSET 10;
```

**Результат:** все 10 строк.

| id | title | price |
| --- | --- | --- |
| 3 | Книга художественная №0003 | 350.00 |
| 163 | Книга художественная №0163 | 350.00 |
| 323 | Книга художественная №0323 | 350.00 |
| 483 | Книга художественная №0483 | 350.00 |
| 643 | Книга художественная №0643 | 350.00 |
| 803 | Книга художественная №0803 | 350.00 |
| 963 | Книга художественная №0963 | 350.00 |
| 1123 | Книга художественная №1123 | 350.00 |
| 1283 | Книга художественная №1283 | 350.00 |
| 1443 | Книга художественная №1443 | 350.00 |

[Полный результат CSV](results/page2.csv).

Первая и вторая страницы содержат по 10 строк и не пересекаются. Порядок `price, id` одинаков в обоих запросах; без `ORDER BY` стабильное разбиение на страницы не гарантируется. При изменениях данных между запросами страницы с `OFFSET` могут сдвигаться; в этой демонстрации набор фиксирован.

## Проверка выполнения

Все скрипты выполнены в **PGlite 0.5.11, PostgreSQL 18.6 (WebAssembly)**. Это проверка SQL в отдельной среде, а не запуск в установленном pgAdmin пользователя. Таблицы результатов выше и CSV получены этим выполнением; скриншоты pgAdmin здесь не имитируются.

- Все 13 таблиц заполнены с включёнными ограничениями первой лабы.
- Все 9 учебных запросов выполнены; результаты непустые.
- Проверены обе альтернативы условия с `AND`/`OR`, включение границ `BETWEEN`, удаление повторов и выборка `NULL`.
- Проверены 14 условий согласованности платежей, заказов, адресов, корзин и отзывов.
- На второй чистой базе воспроизведены результаты всех запросов.
- Проверен отказ повторного наполнения без изменения существующих данных.
- Наполнение отдельно проверено при начале `IDENTITY` с 10000.

Фактический протокол — [check_results.txt](check_results.txt), SQL проверок — [check_lab_2.sql](check_lab_2.sql).

Проверки согласованности относятся к сгенерированному набору. Они не добавляют в схему новые триггеры или ограничения для последующих изменений данных.

## Вывод

База маркетплейса наполнена согласованными тестовыми данными. Выполнены запросы с `DISTINCT`, псевдонимами, `AND`, `OR`, `BETWEEN`, `IN`, `ILIKE`, `IS NULL`, `COALESCE`, сортировкой и постраничным выводом. Структура первой лабораторной сохранена.

## Файлы работы

| Файл | Назначение |
| --- | --- |
| [seed_lab_2.sql](seed_lab_2.sql) | Наполнение пустой схемы |
| [lab_2.sql](lab_2.sql) | Девять учебных SELECT в порядке отчёта |
| [check_lab_2.sql](check_lab_2.sql) | Количество строк и проверка согласованности |
| [check_results.txt](check_results.txt) | Протокол фактического выполнения |
| [schema_lab_1.sql](schema_lab_1.sql) | DDL первой лабы, только для отдельной учебной схемы |
| [defense_notes.md](defense_notes.md) | Ответы на контрольные вопросы и план демонстрации |
| [results](results) | Полные результаты запросов в CSV |

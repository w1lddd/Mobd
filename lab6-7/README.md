# Лабораторная работа № 6 и 7. База данных маркетплейса

Цель проекта — связать каталог с оформлением заказа, проверить целостность данных и измерить эффект индексов для обычных и JSONB-запросов. Проект развивает модель предыдущих работ в отдельной схеме `market7`. Один [скрипт установки](lab_6_7.sql) создаёт объекты и загружает учебные данные в PostgreSQL 18.6.

[Словарь и ER-диаграмма](SCHEMA.md) · [Запросы](demo_6_7.sql) · [Проверки](check.sql) · [Инструкция](INSTRUCTIONS.md)

## 1. Модель данных и наполнение

В схеме 14 таблиц. Пользователь оформляет заказы, владеет адресами и может управлять магазинами. Магазин публикует товары. Связь между заказом и товарами проходит через позиции заказа. Склад хранит текущий остаток отдельно от карточки товара.

```sql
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
```

Составной ключ исключает повтор одного товара в заказе. Количество и цена покупки зависят от всей пары ключей. Название и текущая цена относятся к товару, имя покупателя — к пользователю. Данные разделены по третьей нормальной форме. Средняя оценка вычисляется в представлении. Цена покупки хранится отдельно от цены каталога, поскольку относится к конкретной сделке.

### Контрольные показатели

```sql
SELECT (SELECT count(*) FROM market7.products) AS products,
       (SELECT count(*) FROM market7.orders) AS orders,
       (SELECT count(*) FROM market7.order_items) AS items,
       (SELECT count(*) FROM market7.reviews) AS reviews,
       (SELECT sum(revenue) FROM market7.daily_sales) AS revenue;
```

| Пользователи | Магазины | Товары | Заказы | Позиции | Отзывы |
| --- | --- | --- | --- | --- | --- |
| 1 200 | 30 | 1 600 | 1 200 | 3 600 | 720 |

Набор создан с помощью generate_series. В каждом заказе по три позиции. Платёж рассчитан по сумме позиций, отзывы связаны с завершёнными покупками. Из 1 200 заказов завершены 240. Их суммарная стоимость составляет 12 576 600 рублей.

## 2. От заказа к аналитике

### Состав заказа

```sql
SELECT o.id, u.full_name, p.title, i.quantity, i.unit_price,
       i.quantity * i.unit_price AS line_total
FROM market7.orders o
JOIN market7.users u ON u.id = o.user_id
JOIN market7.order_items i ON i.order_id = o.id
JOIN market7.products p ON p.id = i.product_id
WHERE o.id = 4 ORDER BY p.id;
```

| Заказ | Товар | Количество | Цена покупки | Сумма |
| --- | --- | --- | --- | --- |
| 4 | Книга учебная №0044 | 3 | 1567.50 | 4702.50 |
| 4 | Футболка №0045 | 1 | 1282.50 | 1282.50 |
| 4 | Куртка №0046 | 2 | 4512.50 | 9025.00 |

Четыре таблицы дают имя покупателя, товар и стоимость каждой позиции. Итого по заказу 15 010 рублей.

### Продавцы с выручкой выше средней

```sql
CREATE OR REPLACE VIEW market7.seller_sales AS
SELECT s.id AS seller_id, s.name, count(DISTINCT o.id) AS orders_count,
       sum(i.quantity) AS units, sum(i.quantity * i.unit_price) AS revenue
FROM market7.orders o
JOIN market7.order_items i ON i.order_id = o.id
JOIN market7.products p ON p.id = i.product_id
JOIN market7.sellers s ON s.id = p.seller_id
WHERE o.status = 'completed'
GROUP BY s.id, s.name;
```

```sql
SELECT seller_id, name, orders_count, units, revenue
FROM market7.seller_sales
WHERE revenue > (SELECT avg(revenue) FROM market7.seller_sales)
ORDER BY revenue DESC, seller_id LIMIT 5;
```

В представлении учитываются только завершённые заказы. Подзапрос находит среднюю выручку среди продавцов с такими продажами. Заказ с несколькими товарами одного магазина учитывается у этого магазина один раз.

| Магазин | Заказы | Продано единиц | Выручка, руб. |
| --- | --- | --- | --- |
| № 10 | 40 | 85 | 1 184 100,00 |
| № 14 | 39 | 82 | 1 073 592,50 |
| № 26 | 40 | 80 | 1 054 305,00 |
| № 30 | 41 | 81 | 1 034 150,00 |
| № 24 | 40 | 75 | 1 023 337,50 |

## 3. Выручка и оценки

Представление `daily_sales` группирует завершённые заказы по дню создания в UTC. CTE выбирает октябрь, а оконная сумма сохраняет строку каждого дня с продажами и добавляет накопленный итог.

```sql
WITH days AS (
    SELECT day, orders_count, revenue
    FROM market7.daily_sales
    WHERE day >= DATE '2026-10-01' AND day < DATE '2026-11-01'
)
SELECT day, orders_count, revenue,
       sum(revenue) OVER (ORDER BY day ROWS UNBOUNDED PRECEDING) AS running_total
FROM days ORDER BY day;
```

| Дата | Завершено заказов | За день, руб. | Накоплено, руб. |
| --- | --- | --- | --- |
| 04.10.2026 | 48 | 2 503 080 | 2 503 080 |
| 09.10.2026 | 48 | 2 517 180 | 5 020 260 |
| 14.10.2026 | 48 | 2 524 530 | 7 544 790 |
| 19.10.2026 | 48 | 2 505 180 | 10 049 970 |
| 24.10.2026 | 48 | 2 526 630 | 12 576 600 |

Сумма по продавцам совпала с последним накопленным итогом. Функция `seller_revenue_period` отдельно подтвердила 1 184 100 рублей для магазина № 10 за тот же месяц.

### Рейтинг товара

```sql
SELECT product_id, title, reviews_count, rating
FROM market7.product_ratings WHERE reviews_count > 0
ORDER BY rating DESC, product_id LIMIT 5;
```

Представление `product_ratings` использует LEFT JOIN. Карточка без отзывов имеет ноль оценок и NULL вместо среднего. Запрос оставляет только оценённые товары. Первый результат — футболка №0005 с одной оценкой 5,00.

## 4. Целостность при оформлении заказа

Функция `place_order` проверяет два массива, объединяет одинаковые товары и проходит их в порядке идентификаторов. Чтение FOR SHARE фиксирует цену на время оформления. Условие в UPDATE проверяет остаток в момент списания.

```sql
        UPDATE market7.stock
        SET quantity = quantity - item.qty, updated_at = clock_timestamp()
        WHERE product_id = item.id AND quantity >= item.qty;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Недостаточно товара %', item.id USING ERRCODE = 'P5001';
        END IF;
        INSERT INTO market7.order_items
            (order_id, product_id, quantity, unit_price)
        VALUES (v_order, item.id, item.qty, v_price);
```

```sql
BEGIN;
SELECT market7.place_order(1, ARRAY[10,11], ARRAY[2,3]) AS new_order;
SELECT i.product_id, i.quantity AS ordered, i.unit_price, s.quantity AS remaining
FROM market7.order_items i JOIN market7.stock s USING (product_id)
WHERE i.order_id = currval(pg_get_serial_sequence('market7.orders','id'))
ORDER BY i.product_id;
ROLLBACK;
```

| Товар | Заказано | Цена покупки | Осталось |
| --- | --- | --- | --- |
| 10 | 2 | 40150.00 | 8 |
| 11 | 3 | 500.00 | 8 |

### Нехватка второго товара

```sql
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
```

При запросе 999 999 единиц товара № 11 возникло исключение P5001. Блок EXCEPTION отменил весь вызов. Ещё до внешнего ROLLBACK получены три нуля. Новых заказов и позиций нет, запас товара № 10 восстановился. После успешного примера откат используется для повторения опыта.

## 5. Триггеры и проверка данных

### История цены

```sql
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
```

```sql
BEGIN;
UPDATE market7.products SET price = price + 100 WHERE id = 1;
SELECT product_id, old_price, new_price FROM market7.price_history
WHERE product_id = 1 ORDER BY id DESC LIMIT 1;
ROLLBACK;
```

| Товар | Старая цена | Новая цена | Изменение |
| --- | --- | --- | --- |
| 1 | 12000.00 | 12100.00 | +100.00 |

Триггер записывает обе цены, время и роль базы данных. Повторная запись той же цены пропускается. Тестовая запись исчезает при откате вместе с изменением цены.

### Принадлежность адреса

```sql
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
```

Триггер проверяет адрес до записи доставки. Дополнительные триггеры запрещают менять владельцев заказа и адреса, а также продавца товара. Это сохраняет связь с покупателем и атрибуцию продаж.

[Автоматические проверки](check.sql) подтвердили совпадение сумм платежей с заказами, запрет чужого адреса и смены продавца, откат при нехватке, проверку количества, объединение повторов и корректность аудита.

## 6. Характеристики товаров в JSONB

В таблицу products добавлен столбец `specs`. Он задан в едином DDL при создании таблицы. Проверка разрешает только объект JSONB. Цена, продавец и категория по-прежнему хранятся в типизированных столбцах.

```sql
    specs JSONB NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(specs) = 'object')
```

```sql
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
```

Заполнены все 1 600 карточек в восьми категориях. Значения заданы для каждой категории, включая вложенный объект экрана. Например, у ноутбука № 2 указаны 16 ГБ оперативной памяти и SSD на 512 ГБ, у книги № 3 указаны язык и 153 страницы.

```sql
SELECT id, specs -> 'screen' AS screen,
       specs -> 'screen' ->> 'type' AS screen_type,
       specs ->> 'storage_gb' AS storage_text
FROM market7.products
WHERE id = 1;
```

Для товара № 1 первый столбец после идентификатора содержит объект с частотой 120 Гц и типом экрана OLED. Два следующих поля содержат текст OLED и 1024.

### Проверка вхождения

```sql
SELECT id, title, specs -> 'screen' AS screen,
       specs ->> 'storage_gb' AS storage_gb
FROM market7.products
WHERE specs @> '{"storage_gb":1024}'::jsonb
ORDER BY id;
```

У смартфона в JSONB хранятся экран и объём памяти, у книги — язык и число страниц. Оператор `->` возвращает объект экрана, `->>` извлекает текст, `@>` проверяет числовое значение. Получены четыре смартфона с идентификаторами 1, 401, 801 и 1201.

## 7. Планы выполнения и выбор индексов

```sql
CREATE INDEX IF NOT EXISTS idx_prices
    ON market7.products (price, id);
CREATE INDEX IF NOT EXISTS idx_dispatch
    ON market7.orders (created_at DESC, id DESC)
    WHERE status IN ('paid', 'shipped');
CREATE INDEX IF NOT EXISTS idx_specs
    ON market7.products USING gin (specs jsonb_path_ops);

ANALYZE market7.products;
ANALYZE market7.orders;
```

На временных копиях 1 600 товаров и 1 200 заказов выполнены пять прогонов [plans.sql](plans.sql). Для каждого запроса приведена медиана Execution Time из [полных планов](plans.txt) в PostgreSQL 18.6. Время планирования и построения индексов в неё не входит. Настройки планировщика не менялись.

| Запрос | До | После | До, мс | После, мс |
| --- | --- | --- | --- | --- |
| 10 дешёвых товаров | Seq Scan + Sort | Index Scan | 0.237 | 0.013 |
| 20 последних заказов по фильтру | Seq Scan + Sort | Index Scan | 0.109 | 0.012 |
| 4 смартфона по JSONB | Seq Scan | Bitmap Index Scan + Heap | 0.155 | 0.013 |

### Две выборки из лабораторной № 2

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, price FROM market7.products
ORDER BY price, id LIMIT 10;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, user_id, status, created_at FROM market7.orders
WHERE status IN ('paid', 'shipped')
ORDER BY created_at DESC, id DESC LIMIT 20;
```

В каталоге использована первая страница по возрастанию цены. Для выборки по статусам добавлен размер страницы 20. Без индексов сортировщик получил все 1 600 товаров и 480 заказов из 1 200. Ещё 720 заказов отсеяны по статусу.

### Обоснование

Для первой страницы каталога индекс `idx_prices` позволяет читать пары «цена, идентификатор» по порядку и остановиться после десяти строк. Частичный `idx_dispatch` содержит заказы paid и shipped в нужном порядке. В обоих планах больше нет отдельной сортировки.

```sql
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title FROM market7.products
WHERE specs @> '{"storage_gb":1024}'::jsonb;
```

В плане поиска по характеристикам появился `Bitmap Index Scan on idx_specs`. Индекс GIN с jsonb_path_ops находит кандидатов по пути и значению, затем Bitmap Heap Scan проверяет строки. Выбраны 4 из 1 600 товаров.

## 8. Стоимость записи и выводы

Для измерения создан один источник и две временные таблицы одинаковой структуры. Вторая таблица имеет B-tree по цене и идентификатору и GIN по характеристикам. Оба индекса созданы до замера. Команда EXPLAIN ANALYZE действительно выполняет вставку.

```sql
CREATE TEMP TABLE batch_source ON COMMIT DROP AS
SELECT g AS id, (g % 5000)::numeric AS price,
       jsonb_build_object('storage_gb', 64 * (1 + g % 8)) AS specs
FROM generate_series(1, 50000) g;
CREATE TEMP TABLE plain_batch (LIKE batch_source) ON COMMIT DROP;
CREATE TEMP TABLE indexed_batch (LIKE batch_source) ON COMMIT DROP;
CREATE INDEX batch_prices ON indexed_batch (price, id);
CREATE INDEX batch_specs ON indexed_batch USING gin (specs jsonb_path_ops);

EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO plain_batch SELECT * FROM batch_source;

EXPLAIN (ANALYZE, BUFFERS)
INSERT INTO indexed_batch SELECT * FROM batch_source;

SELECT (SELECT count(*) FROM plain_batch) AS plain_rows,
       (SELECT count(*) FROM indexed_batch) AS indexed_rows;
ROLLBACK;
```

| Таблица | Индексы | Строк | Медиана, мс |
| --- | --- | --- | --- |
| plain_batch | Нет | 50 000 | 8.582 |
| indexed_batch | B-tree и GIN | 50 000 | 57.009 |

### Цена индексации

Вставка с индексами заняла в 6,64 раза больше времени. При добавлении каждой записи нужно обновить обе структуры. Порядок вставок фиксирован, кеш и фоновые процессы могут влиять на замеры. Время на другой машине может отличаться. Отдельные индексы добавлены только для проверенных сценариев.

### Соответствие заданиям

| Работа | Пункты | Разделы отчёта |
| --- | --- | --- |
| № 6 | 1–2. JSONB, извлечение и поиск | 6 |
| № 6 | 3–5. Планы, B-tree и GIN | 7 |
| № 6 | 6–7. Вставка и обоснование индексов | 7–8 |
| № 7 | 1–2. Схема и наполнение | 1, словарь данных |
| № 7 | 3–4. Запросы и представления | 2–3 |
| № 7 | 5–7. Функции, триггеры, JSONB, планы | 4–7 |
| № 7 | 8. Документация | Отчёт, словарь, инструкция |

### Вывод

Схема воспроизводится одним скриптом. Два независимых способа группировки дали одинаковую выручку. При ошибке заказа количество позиций и складские остатки сохранились. Планы показали, где индексы позволяют отказаться от полного просмотра таблиц.

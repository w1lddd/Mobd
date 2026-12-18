# Лабораторная работа № 5. Транзакции, целостность данных и серверная логика

Цель работы — проверить, как PostgreSQL сохраняет согласованность данных маркетплейса при ошибках, и автоматизировать учёт цен и рейтингов. Использованы PostgreSQL 18.6, схема `marketplace` и данные лабораторной № 2.

Функции и триггеры находятся в [lab_5.sql](lab_5.sql), проверки — в [demo_5.sql](demo_5.sql). [Порядок запуска](INSTRUCTIONS.md).

## 1. Перемещение товара между складами

На складе A было 10 единиц товара, на складе B — 5. Обе операции перевода двух единиц входят в одну транзакцию. Команда `COMMIT` фиксирует изменения во временной таблице текущего сеанса.

```sql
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
```

Затем на склад B зачислено ещё 20 единиц. Попытка списать их со склада A нарушает ограничение `CHECK`. Обработчик перехватывает ошибку внутри блока `DO`. Предыдущее зачисление пока видно в текущей транзакции.

```sql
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
```

| Состояние | Склад A | Склад B | Всего |
| --- | --- | --- | --- |
| До перевода | 10 | 5 | 15 |
| После COMMIT | 8 | 7 | 15 |
| После ошибки, до ROLLBACK | 8 | 27 | 35 |
| После ROLLBACK | 8 | 7 | 15 |

Команда `ROLLBACK` отменила зачисление 20 единиц. Результат первого перевода сохранился.

## 2. Атомарное оформление заказа

Функция объединяет повторяющиеся товары и обрабатывает их по возрастанию идентификатора. Условие в `UPDATE` проверяет остаток при списании. Если строка не обновлена, исключение прерывает весь вызов.

```sql
CREATE OR REPLACE FUNCTION marketplace.place_order(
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
    INSERT INTO marketplace.orders (user_id) VALUES (p_user)
    RETURNING id INTO v_order;
    FOR item IN
        SELECT id, sum(qty)::integer AS qty
        FROM unnest(p_products, p_quantities) AS u(id, qty)
        GROUP BY id ORDER BY id
    LOOP
        SELECT price INTO v_price FROM marketplace.products
        WHERE id = item.id AND is_active FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Товар % недоступен', item.id;
        END IF;
        UPDATE marketplace.stock
        SET quantity = quantity - item.qty, updated_at = clock_timestamp()
        WHERE product_id = item.id AND quantity >= item.qty;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Недостаточно товара %', item.id USING ERRCODE = 'P5001';
        END IF;
        INSERT INTO marketplace.order_items
            (order_id, product_id, quantity, unit_price)
        VALUES (v_order, item.id, item.qty, v_price);
    END LOOP;
    RETURN v_order;
END;
$$;
```

### Проверка двух сценариев

Пользователь № 1 заказал две единицы товара № 10 и три единицы товара № 11. После проверки успешный заказ отменён командой `ROLLBACK` для сохранения исходных данных.

| product_id | ordered | unit_price | remaining |
| --- | --- | --- | --- |
| 10 | 2 | 40150.00 | 8 |
| 11 | 3 | 500.00 | 8 |

Во втором вызове запрошено 999 999 единиц товара № 11. Блок перехватил исключение `P5001`. Ещё до внешнего отката разницы с исходным состоянием равны нулю.

| Новых заказов | Новых позиций | Изменение остатка товара № 10 |
| --- | --- | --- |
| 0 | 0 | 0 |

## 3. Выручка продавца за период

Продавец может участвовать только в части заказа. Поэтому функция суммирует позиции его товаров и учитывает только завершённые заказы. Для расчёта используется цена на момент покупки из `order_items.unit_price`.

```sql
CREATE OR REPLACE FUNCTION marketplace.seller_revenue_period(
    p_seller bigint, p_from date, p_until date
) RETURNS numeric LANGUAGE plpgsql STABLE AS $$
DECLARE
    v_total numeric;
BEGIN
    IF p_from IS NULL OR p_until IS NULL OR p_from >= p_until THEN
        RAISE EXCEPTION 'Некорректный период';
    END IF;
    SELECT coalesce(sum(i.quantity * i.unit_price), 0) INTO v_total
    FROM marketplace.orders o
    JOIN marketplace.order_items i ON i.order_id = o.id
    JOIN marketplace.products p ON p.id = i.product_id
    WHERE p.seller_id = p_seller AND o.status = 'completed'
      AND o.created_at >= (p_from::timestamp AT TIME ZONE 'UTC')
      AND o.created_at < (p_until::timestamp AT TIME ZONE 'UTC');
    RETURN v_total;
END;
$$;
```

Начало периода включается, конец исключается. Границы заданы в UTC по дате создания заказа. Так заказ, созданный в полночь 1 ноября, попадёт в ноябрьский отчёт ровно один раз.

### Проверка за октябрь 2026 года

```sql
SELECT marketplace.seller_revenue_period(
    10, DATE '2026-10-01', DATE '2026-11-01'
) AS october_revenue;
```

| Продавец | Начало | Конец без включения | october_revenue |
| --- | --- | --- | --- |
| 10 | 01.10.2026 | 01.11.2026 | 1184100.00 |

Запрос `SELECT INTO` записывает сумму в локальную переменную `v_total`. Если подходящих позиций нет, `COALESCE` возвращает ноль. Пустой или обратный интервал вызывает исключение.

## 4. Аудит изменения цены

В журнале сохраняются идентификатор товара, обе цены, время и роль PostgreSQL, выполнившая изменение.

```sql
CREATE TABLE IF NOT EXISTS marketplace.price_history (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id bigint NOT NULL,
    old_price numeric(12,2) NOT NULL,
    new_price numeric(12,2) NOT NULL,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    changed_by text NOT NULL DEFAULT current_user
);

CREATE OR REPLACE FUNCTION marketplace.log_price_change()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO marketplace.price_history (product_id, old_price, new_price)
    VALUES (NEW.id, OLD.price, NEW.price);
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_price_history
AFTER UPDATE OF price ON marketplace.products
FOR EACH ROW WHEN (OLD.price IS DISTINCT FROM NEW.price)
EXECUTE FUNCTION marketplace.log_price_change();
```

Триггер срабатывает после изменения каждой строки. Условие `IS DISTINCT FROM` отсекает обновление, которое оставило цену прежней. В функции `OLD` содержит строку до изменения, а `NEW` — после него.

### Проверка журнала

```sql
BEGIN;
UPDATE marketplace.products SET price = price + 100 WHERE id = 1;
SELECT product_id, old_price, new_price FROM marketplace.price_history
WHERE product_id = 1 ORDER BY id DESC LIMIT 1;
ROLLBACK;
```

| product_id | old_price | new_price |
| --- | --- | --- |
| 1 | 12000.00 | 12100.00 |

Повышение цены на 100 рублей автоматически создало одну запись. Изменение товара и запись в журнале входят в одну транзакцию. После отката восстановилась исходная цена, а тестовая запись исчезла.

## 5. Пересчёт рейтинга товара

Поле `products.rating` хранит среднюю оценку для быстрого чтения каталога. При переносе отзыва между товарами функция пересчитывает оба рейтинга. Строки товаров блокируются в порядке идентификаторов.

```sql
ALTER TABLE marketplace.products ADD COLUMN IF NOT EXISTS rating numeric(3,2);

CREATE OR REPLACE FUNCTION marketplace.refresh_rating()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    ids bigint[];
BEGIN
    IF TG_OP = 'INSERT' THEN
        ids := ARRAY[NEW.product_id];
    ELSIF TG_OP = 'DELETE' THEN
        ids := ARRAY[OLD.product_id];
    ELSE
        ids := ARRAY[OLD.product_id, NEW.product_id];
    END IF;
    PERFORM id FROM marketplace.products
    WHERE id = ANY(ids) ORDER BY id FOR NO KEY UPDATE;
    UPDATE marketplace.products p
    SET rating = (SELECT round(avg(r.score), 2)
                  FROM marketplace.reviews r WHERE r.product_id = p.id)
    WHERE p.id = ANY(ids);
    RETURN NULL;
END;
$$;

CREATE OR REPLACE TRIGGER trg_review_rating
AFTER INSERT OR UPDATE OF score, product_id OR DELETE ON marketplace.reviews
FOR EACH ROW EXECUTE FUNCTION marketplace.refresh_rating();

WITH averages AS (
    SELECT p.id, round(avg(r.score), 2) AS rating
    FROM marketplace.products p
    LEFT JOIN marketplace.reviews r ON r.product_id = p.id
    GROUP BY p.id
)
UPDATE marketplace.products p SET rating = a.rating
FROM averages a WHERE p.id = a.id AND p.rating IS DISTINCT FROM a.rating;
```

При установке отдельный запрос заполняет рейтинг по уже существующим отзывам. Далее изменения поддерживает триггер. В проверке выбран товар № 1 без исходных оценок.

```sql
BEGIN;
INSERT INTO marketplace.reviews (user_id, product_id, score)
VALUES (1, 1, 5), (2, 1, 3);
SELECT id, rating FROM marketplace.products WHERE id = 1;
UPDATE marketplace.reviews SET score = 4 WHERE user_id = 2 AND product_id = 1;
SELECT id, rating FROM marketplace.products WHERE id = 1;
DELETE FROM marketplace.reviews WHERE product_id = 1 AND user_id IN (1, 2);
SELECT id, rating FROM marketplace.products WHERE id = 1;
ROLLBACK;
```

| Действие | Оценки | rating |
| --- | --- | --- |
| Добавление отзывов | 5 и 3 | 4.00 |
| Изменение оценки | 5 и 4 | 4.50 |
| Удаление обоих отзывов | Нет | NULL |

Значение `NULL` означает отсутствие оценок. После проверки тестовые изменения отменены.

## 6. Распределение логики между БД и приложением

### Что выполняет PostgreSQL

Заказ, позиции и остатки должны меняться вместе. Функция `place_order` проверяет наличие товара в самом запросе на списание. Если два покупателя одновременно претендуют на последнюю единицу, при стандартном уровне изоляции второй запрос после ожидания повторно проверит условие на обновлённой строке.

Триггеры поддерживают журнал и рейтинг при изменениях из разных клиентов. Если менеджер меняет цену через SQL, запись в истории создаётся так же, как при редактировании в приложении.

### Что выполняет приложение

| Операция | Где выполняется | Причина |
| --- | --- | --- |
| Создание заказа и списание | PostgreSQL | Общий откат при ошибке |
| Учёт цены и рейтинга | PostgreSQL | Единые правила записи |
| Вывод ошибки покупателю | Приложение | Зависит от интерфейса и языка |
| Оплата и уведомления | Приложение | Внешние сервисы и повторные попытки |

Приложение может распознать код `P5001` и предложить уменьшить количество товара. Уведомлять покупателя об успешном оформлении следует после фиксации заказа. Откат SQL не может отозвать уже отправленное письмо.

### Ограничения решения

Чтение готового рейтинга экономит вычисления при просмотре каталога. За это приходится платить при записи каждого отзыва, поскольку триггер повторно считает среднее. При массовой загрузке отзывов выгоднее пересчитать затронутые товары за один проход. Функции на PL/pgSQL также требуют отдельного тестирования при переносе на другую СУБД.

### Вывод

Проверка с нехваткой второго товара показала, что база сохранила исходное число заказов и позиций и восстановила остаток первого товара. Аудит и рейтинг обновились автоматически в той же транзакции, что и исходные строки.

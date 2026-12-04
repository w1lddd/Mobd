# Лабораторная работа № 3. Многотабличные запросы и аналитические представления

Цель работы — получить из базы маркетплейса каталог с продавцами, найти товары без отзывов и посчитать выручку магазинов и расходы покупателей. Запросы выполнены в PostgreSQL 18.6 на схеме из первой работы и данных второй. В каталоге 1 600 товаров, в базе 1 200 заказов.

[SQL для запуска](lab_3.sql) · [Инструкция для pgAdmin](INSTRUCTIONS.md)

## 1. Соединение трёх таблиц

Для карточки товара нужны название, категория и магазин. Два `INNER JOIN` находят категорию по `products.category_id` и продавца по `products.seller_id`.

```sql
SELECT p.id AS product_id, p.title, c.name AS category, s.name AS seller
FROM marketplace.products AS p
INNER JOIN marketplace.categories AS c ON c.id = p.category_id
INNER JOIN marketplace.sellers AS s ON s.id = p.seller_id
ORDER BY p.id;
```

Получены 1 600 строк, по одной на товар. Первые две строки каталога приведены ниже.

| product_id | title | category | seller |
| --- | --- | --- | --- |
| 1 | Смартфон №0001 | Смартфоны | Магазин №01 |
| 2 | Ноутбук №0002 | Ноутбуки | Магазин №02 |

## 2. Товары без отзывов

`LEFT JOIN` сохраняет каждый товар. Если подходящего отзыва нет, его ключ `r.id` в результате соединения равен `NULL`. По этому признаку отбираются товары без отзывов.

```sql
SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
LEFT JOIN marketplace.reviews AS r ON r.product_id = p.id
WHERE r.id IS NULL
ORDER BY p.id;
```

Найдено 880 товаров без отзывов. Первые два по идентификатору приведены ниже.

| product_id | title | price |
| --- | --- | --- |
| 1 | Смартфон №0001 | 12000.00 |
| 2 | Ноутбук №0002 | 40000.00 |

## 3. Количество товаров и средняя цена по категориям

Каждый товар учитывается в той категории, на которую указывает его `category_id`. `COUNT(p.id)` даёт ноль для категории без собственных товаров. Среднюю цену в этом случае PostgreSQL возвращает как `NULL`.

```sql
SELECT c.id AS category_id, c.name AS category,
       COUNT(p.id) AS product_count, ROUND(AVG(p.price), 2) AS avg_price
FROM marketplace.categories AS c
LEFT JOIN marketplace.products AS p ON p.category_id = c.id
GROUP BY c.id, c.name
ORDER BY c.id;
```

Получены все 12 категорий. Ниже три строки из результата. У «Электроники» есть подкатегории, а напрямую к ней товары не привязаны.

| category_id | category | product_count | avg_price |
| --- | --- | --- | --- |
| 1 | Электроника | 0 | `NULL` |
| 5 | Инструменты | 200 | 2925.00 |
| 12 | Художественная литература | 200 | 1775.00 |

## 4. Магазины с выручкой выше 500 000 ₽

`WHERE` оставляет завершённые заказы. Для каждой позиции берётся цена на момент покупки из `order_items.unit_price`. После суммирования по магазинам `HAVING` отбирает группы с выручкой строго выше порога.

```sql
SELECT s.id AS seller_id, s.name AS seller,
       SUM(oi.quantity * oi.unit_price) AS revenue
FROM marketplace.sellers AS s
JOIN marketplace.products AS p ON p.seller_id = s.id
JOIN marketplace.order_items AS oi ON oi.product_id = p.id
JOIN marketplace.orders AS o ON o.id = oi.order_id
WHERE o.status = 'completed'
GROUP BY s.id, s.name
HAVING SUM(oi.quantity * oi.unit_price) > 500000
ORDER BY revenue DESC, s.id;
```

Порог прошли 9 магазинов. Первые два по выручке приведены ниже.

| seller_id | seller | revenue |
| --- | --- | --- |
| 10 | Магазин №10 | 1184100.00 |
| 14 | Магазин №14 | 1073592.50 |

## 5. Три вида подзапросов

### 5.1. Скалярный подзапрос

Подзапрос вычисляет одно значение — среднюю цену по всему каталогу. Внешний запрос выбирает товары дороже этого значения.

```sql
SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
WHERE p.price > (SELECT AVG(price) FROM marketplace.products)
ORDER BY p.price DESC, p.id;
```

Средняя цена — 8 875 ₽. Дороже неё стоят 400 товаров. Самая высокая цена в выборке — 42 850 ₽.

| product_id | title | price |
| --- | --- | --- |
| 154 | Ноутбук №0154 | 42850.00 |
| 314 | Ноутбук №0314 | 42850.00 |

### 5.2. Подзапрос с IN

Подзапрос находит идентификаторы категорий «Смартфоны» и «Ноутбуки». Внешний запрос выбирает товары, чья категория входит в этот набор.

```sql
SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
WHERE p.category_id IN (
    SELECT c.id
    FROM marketplace.categories AS c
    WHERE c.name IN ('Смартфоны', 'Ноутбуки')
)
ORDER BY p.id;
```

В двух категориях нашлось 400 товаров. Первые два по идентификатору приведены ниже.

| product_id | title | price |
| --- | --- | --- |
| 1 | Смартфон №0001 | 12000.00 |
| 2 | Ноутбук №0002 | 40000.00 |

### 5.3. Коррелированный подзапрос с EXISTS

Для каждого пользователя проверяется, существует ли хотя бы один его завершённый заказ. Условие `o.user_id = u.id` связывает подзапрос с текущей строкой внешнего запроса.

```sql
SELECT u.id AS user_id, u.full_name
FROM marketplace.users AS u
WHERE EXISTS (
    SELECT 1
    FROM marketplace.orders AS o
    WHERE o.user_id = u.id AND o.status = 'completed'
)
ORDER BY u.id;
```

Хотя бы один завершённый заказ есть у 160 покупателей. Каждый покупатель попадает в результат один раз.

| user_id | full_name |
| --- | --- |
| 4 | Анна Смирнова 4 |
| 9 | Иван Соколов 9 |

## 6. Обычный и рекурсивный CTE

### 6.1. Сумма покупок и средний чек

Сначала `order_totals` складывает позиции каждого завершённого заказа. Затем внешний запрос считает заказы, общую сумму покупок и средний чек каждого покупателя. В среднем чеке каждый заказ имеет одинаковый вес независимо от числа позиций.

```sql
WITH order_totals AS (
    SELECT o.id AS order_id, o.user_id, SUM(oi.quantity * oi.unit_price) AS total
    FROM marketplace.orders AS o
    JOIN marketplace.order_items AS oi ON oi.order_id = o.id
    WHERE o.status = 'completed'
    GROUP BY o.id, o.user_id
)
SELECT u.id AS user_id, u.full_name, COUNT(*) AS order_count,
       SUM(ot.total) AS total_spent, ROUND(AVG(ot.total), 2) AS avg_order
FROM order_totals AS ot
JOIN marketplace.users AS u ON u.id = ot.user_id
GROUP BY u.id, u.full_name
ORDER BY total_spent DESC, u.id;
```

Получены 160 покупателей. У первого по расходам два заказа на общую сумму 266 200 ₽, его средний чек — 133 100 ₽.

| user_id | full_name | order_count | total_spent | avg_order |
| --- | --- | --- | --- | --- |
| 99 | Иван Соколов 99 | 2 | 266200.00 | 133100.00 |
| 344 | Мария Петрова 344 | 2 | 251560.00 | 125780.00 |

### 6.2. Дерево категорий

Начальная часть выбирает корни с `parent_id IS NULL`. Рекурсивная часть присоединяет дочерние категории, увеличивает глубину и дописывает название к пути. Сортировка по массиву идентификаторов `id_path` выводит родителя перед его потомками.

```sql
WITH RECURSIVE category_tree AS (
    SELECT id, name, 0 AS depth, name AS category_path, ARRAY[id] AS id_path
    FROM marketplace.categories
    WHERE parent_id IS NULL
    UNION ALL
    SELECT c.id, c.name, t.depth + 1,
           t.category_path || ' → ' || c.name, t.id_path || c.id
    FROM marketplace.categories AS c
    JOIN category_tree AS t ON c.parent_id = t.id
)
SELECT id AS category_id, name AS category, depth, category_path
FROM category_tree
ORDER BY id_path;
```

Получены все 12 категорий. Начало ветки «Электроника» показывает переход с глубины 0 на глубину 1.

| category_id | category | depth | category_path |
| --- | --- | --- | --- |
| 1 | Электроника | 0 | Электроника |
| 7 | Ноутбуки | 1 | Электроника → Ноутбуки |
| 9 | Смартфоны | 1 | Электроника → Смартфоны |

## 7. Два аналитических представления

### 7.1. Создание представлений

`seller_revenue` показывает выручку каждого магазина по завершённым заказам. Внешнее соединение сохраняет в отчёте магазины без таких продаж, а `COALESCE` подставляет им ноль. `products_without_reviews` сохраняет условие отбора товаров без отзывов.

```sql
CREATE OR REPLACE VIEW marketplace.seller_revenue AS
SELECT s.id AS seller_id, s.name AS seller,
       COALESCE(sales.revenue, 0) AS revenue
FROM marketplace.sellers AS s
LEFT JOIN (
    SELECT p.seller_id, SUM(oi.quantity * oi.unit_price) AS revenue
    FROM marketplace.products AS p
    JOIN marketplace.order_items AS oi ON oi.product_id = p.id
    JOIN marketplace.orders AS o ON o.id = oi.order_id
    WHERE o.status = 'completed'
    GROUP BY p.seller_id
) AS sales ON sales.seller_id = s.id;
```

```sql
CREATE OR REPLACE VIEW marketplace.products_without_reviews AS
SELECT p.id AS product_id, p.title, p.price
FROM marketplace.products AS p
LEFT JOIN marketplace.reviews AS r ON r.product_id = p.id
WHERE r.id IS NULL;
```

### 7.2. Обращение к представлениям

После создания представлений достаточно выбрать нужные столбцы и задать сортировку. Первый запрос показывает пять лидеров по выручке.

```sql
SELECT seller_id, seller, revenue
FROM marketplace.seller_revenue
ORDER BY revenue DESC, seller_id
LIMIT 5;
```

Результат по магазинам

| seller_id | seller | revenue |
| --- | --- | --- |
| 10 | Магазин №10 | 1184100.00 |
| 14 | Магазин №14 | 1073592.50 |
| 26 | Магазин №26 | 1054305.00 |
| 30 | Магазин №30 | 1034150.00 |
| 24 | Магазин №24 | 1023337.50 |

Второй запрос показывает первые пять товаров без отзывов в порядке их идентификаторов.

```sql
SELECT product_id, title, price
FROM marketplace.products_without_reviews
ORDER BY product_id
LIMIT 5;
```

Результат по товарам

| product_id | title | price |
| --- | --- | --- |
| 1 | Смартфон №0001 | 12000.00 |
| 2 | Ноутбук №0002 | 40000.00 |
| 3 | Книга художественная №0003 | 350.00 |
| 7 | Набор посуды №0007 | 250.00 |
| 8 | Набор инструментов №0008 | 1500.00 |

## Вывод

Из 1 600 товаров у 880 ещё нет отзывов. По 240 завершённым заказам покупатели потратили 12 576 600 ₽. Та же сумма получается при сложении выручки всех магазинов. Оба отчёта из задания 7 можно повторно открыть через `SELECT` из созданных представлений.

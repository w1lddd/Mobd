# Лабораторная работа № 4. Оконные функции и аналитика данных

Цель работы — построить рейтинги, сравнить выручку по дням и определить вклад продавца в своей категории. Использована схема marketplace и данные предыдущих лабораторных. Запросы проверены в PostgreSQL 18.6.

## 1. Рейтинг цен внутри категории

PARTITION BY начинает отдельный рейтинг в каждой категории. У ROW_NUMBER порядок при равной цене уточняет идентификатор. В RANK и DENSE_RANK сортировка идёт только по цене, чтобы сохранить равенство мест.

```sql
SELECT c.name AS category, p.id, p.title, p.price,
       ROW_NUMBER() OVER (w ORDER BY p.price DESC, p.id) AS rn,
       RANK() OVER (w ORDER BY p.price DESC) AS rnk,
       DENSE_RANK() OVER (w ORDER BY p.price DESC) AS dense_rnk
FROM marketplace.products AS p
JOIN marketplace.categories AS c ON c.id = p.category_id
WINDOW w AS (PARTITION BY p.category_id)
ORDER BY c.id, rn;
```

Получено 1 600 строк. В «Инструментах» десять товаров стоят по 4 350 рублей. У всех ранг 1. У следующего товара за 4 200 рублей значения rn, rnk и dense_rnk равны 11, 11 и 2. В таблице показаны строки 1, 2, 10 и 11.

| category | id | title | price | rn | rnk | dense_rnk |
| --- | --- | --- | --- | --- | --- | --- |
| Инструменты | 160 | Набор инструментов №0160 | 4350.00 | 1 | 1 | 1 |
| Инструменты | 320 | Набор инструментов №0320 | 4350.00 | 2 | 1 | 1 |
| Инструменты | 1600 | Набор инструментов №1600 | 4350.00 | 10 | 1 | 1 |
| Инструменты | 152 | Набор инструментов №0152 | 4200.00 | 11 | 11 | 2 |

## 2. Три самых дорогих товара

CTE ranked сначала нумерует товары по убыванию цены внутри категории. Внешний WHERE оставляет номера от 1 до 3. При равной цене меньший идентификатор идёт первым.

```sql
WITH ranked AS (
    SELECT p.*, ROW_NUMBER() OVER (
        PARTITION BY p.category_id ORDER BY p.price DESC, p.id
    ) AS rn
    FROM marketplace.products AS p
)
SELECT c.name AS category, r.id, r.title, r.price, r.rn
FROM ranked AS r
JOIN marketplace.categories AS c ON c.id = r.category_id
WHERE r.rn <= 3
ORDER BY c.id, r.rn;
```

Получены 24 строки — по три товара из восьми категорий с товарами. В «Инструментах» из десяти одинаково дорогих товаров выбраны три с наименьшими id.

| category | id | title | price | rn |
| --- | --- | --- | --- | --- |
| Инструменты | 160 | Набор инструментов №0160 | 4350.00 | 1 |
| Инструменты | 320 | Набор инструментов №0320 | 4350.00 | 2 |
| Инструменты | 480 | Набор инструментов №0480 | 4350.00 | 3 |

## 3. Выручка нарастающим итогом

Выручка относится ко дню создания завершённого заказа в UTC. Для каждой позиции берутся количество и цена на момент покупки. Календарь покрывает период от первого до последнего заказа любого статуса. В дни без завершённых заказов выручка равна нулю. Рамка ROWS суммирует дневные значения от начала периода до текущей строки включительно.

```sql
WITH orders_by_day AS (
    SELECT id, status, (created_at AT TIME ZONE 'UTC')::date AS day
    FROM marketplace.orders
), bounds AS (
    SELECT min(day) AS first_day, max(day) AS last_day FROM orders_by_day
), calendar AS (
    SELECT first_day + offset_days AS day
    FROM bounds
    CROSS JOIN LATERAL generate_series(0, last_day - first_day) AS g(offset_days)
), sales AS (
    SELECT o.day, sum(i.quantity * i.unit_price) AS revenue
    FROM orders_by_day AS o
    JOIN marketplace.order_items AS i ON i.order_id = o.id
    WHERE o.status = 'completed'
    GROUP BY o.day
), daily AS (
    SELECT c.day, coalesce(s.revenue, 0) AS revenue
    FROM calendar AS c LEFT JOIN sales AS s USING (day)
)
SELECT day, revenue, sum(revenue) OVER (
    ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
) AS running_total
FROM daily ORDER BY day;
```

В результате 25 календарных дней. Четвёртого октября выручка составила 2 503 080 рублей. Пятого октября итог сохранился. К 25 октября сумма достигла 12 576 600 рублей.

| day | revenue | running_total |
| --- | --- | --- |
| 2026-10-01 | 0 | 0 |
| 2026-10-04 | 2503080.00 | 2503080.00 |
| 2026-10-05 | 0 | 2503080.00 |
| 2026-10-09 | 2517180.00 | 5020260.00 |
| 2026-10-25 | 0 | 12576600.00 |

## 4. Доля продавца в выручке категории

Сначала выручка суммируется по паре «категория — продавец». Оконная сумма добавляет общий оборот категории к строке каждого её продавца. Учитываются магазины с товарами в этой категории, включая магазины с нулевыми продажами. Доля выражена в процентах. При нулевом обороте категории NULLIF даёт неопределённую долю.

```sql
WITH sold AS (
    SELECT i.product_id, sum(i.quantity * i.unit_price) AS amount
    FROM marketplace.order_items AS i
    JOIN marketplace.orders AS o ON o.id = i.order_id
    WHERE o.status = 'completed'
    GROUP BY i.product_id
), seller_sales AS (
    SELECT p.category_id, p.seller_id, coalesce(sum(s.amount), 0) AS revenue
    FROM marketplace.products AS p
    LEFT JOIN sold AS s ON s.product_id = p.id
    GROUP BY p.category_id, p.seller_id
), totals AS (
    SELECT ss.*, sum(revenue) OVER (PARTITION BY category_id) AS category_total
    FROM seller_sales AS ss
)
SELECT c.name AS category, s.name AS seller, t.revenue, t.category_total,
       round(100 * t.revenue / nullif(t.category_total, 0), 2) AS share_pct
FROM totals AS t
JOIN marketplace.categories AS c ON c.id = t.category_id
JOIN marketplace.sellers AS s ON s.id = t.seller_id
ORDER BY c.id, t.revenue DESC, s.id;
```

Получены 120 пар «категория — продавец». Магазин №30 заработал 77 100 из 528 150 рублей категории «Инструменты». После округления его доля равна 14,60%.

| category | seller | revenue | category_total | share_pct |
| --- | --- | --- | --- | --- |
| Инструменты | Магазин №30 | 77100.00 | 528150.00 | 14.60 |
| Инструменты | Магазин №24 | 62985.00 | 528150.00 | 11.93 |
| Инструменты | Магазин №10 | 60750.00 | 528150.00 | 11.50 |

## 5. Сравнение соседних дней

LAG и LEAD работают по календарным дням в хронологическом порядке. growth показывает изменение к предыдущему дню в рублях, next_growth — изменение от текущего к следующему. На границах периода отсутствующий сосед обозначается NULL.

```sql
WITH orders_by_day AS (
    SELECT id, status, (created_at AT TIME ZONE 'UTC')::date AS day
    FROM marketplace.orders
), bounds AS (
    SELECT min(day) AS first_day, max(day) AS last_day FROM orders_by_day
), calendar AS (
    SELECT first_day + offset_days AS day
    FROM bounds
    CROSS JOIN LATERAL generate_series(0, last_day - first_day) AS g(offset_days)
), sales AS (
    SELECT o.day, sum(i.quantity * i.unit_price) AS revenue
    FROM orders_by_day AS o
    JOIN marketplace.order_items AS i ON i.order_id = o.id
    WHERE o.status = 'completed'
    GROUP BY o.day
), daily AS (
    SELECT c.day, coalesce(s.revenue, 0) AS revenue
    FROM calendar AS c LEFT JOIN sales AS s USING (day)
), neighbors AS (
    SELECT day, revenue, lag(revenue) OVER w AS prev_day,
           lead(revenue) OVER w AS next_day
    FROM daily WINDOW w AS (ORDER BY day)
)
SELECT day, revenue, prev_day, revenue - prev_day AS growth,
       next_day, next_day - revenue AS next_growth
FROM neighbors ORDER BY day;
```

В результате 25 строк. Четвёртого октября прирост к третьему составил 2 503 080 рублей. Пятого октября выручка снова равна нулю, поэтому прирост отрицательный.

| day | revenue | prev_day | growth | next_day | next_growth |
| --- | --- | --- | --- | --- | --- |
| 2026-10-01 | 0 | NULL | NULL | 0 | 0 |
| 2026-10-03 | 0 | 0 | 0 | 2503080.00 | 2503080.00 |
| 2026-10-04 | 2503080.00 | 0 | 2503080.00 | 0 | -2503080.00 |
| 2026-10-05 | 0 | 2503080.00 | -2503080.00 | 0 | 0 |
| 2026-10-25 | 0 | 2526630.00 | -2526630.00 | NULL | NULL |

## 6. Доля продавца через GROUP BY

Повторим задание 4 обычной группировкой. category_totals сворачивает строки продавцов до одной строки на категорию. Чтобы вернуть выручку каждого продавца рядом с общим итогом, соединяем два набора по category_id. В оконном решении за эту операцию отвечает один SUM с OVER.

```sql
WITH sold AS (
    SELECT i.product_id, sum(i.quantity * i.unit_price) AS amount
    FROM marketplace.order_items AS i
    JOIN marketplace.orders AS o ON o.id = i.order_id
    WHERE o.status = 'completed'
    GROUP BY i.product_id
), seller_sales AS (
    SELECT p.category_id, p.seller_id, coalesce(sum(s.amount), 0) AS revenue
    FROM marketplace.products AS p
    LEFT JOIN sold AS s ON s.product_id = p.id
    GROUP BY p.category_id, p.seller_id
), category_totals AS (
    SELECT category_id, sum(revenue) AS category_total
    FROM seller_sales GROUP BY category_id
), totals AS (
    SELECT ss.*, ct.category_total
    FROM seller_sales AS ss JOIN category_totals AS ct USING (category_id)
)
SELECT c.name AS category, s.name AS seller, t.revenue, t.category_total,
       round(100 * t.revenue / nullif(t.category_total, 0), 2) AS share_pct
FROM totals AS t
JOIN marketplace.categories AS c ON c.id = t.category_id
JOIN marketplace.sellers AS s ON s.id = t.seller_id
ORDER BY c.id, t.revenue DESC, s.id;
```

При одинаковой сортировке все 120 строк, включая суммы и округлённые доли, совпали с результатом задания 4.

| category | seller | revenue | category_total | share_pct |
| --- | --- | --- | --- | --- |
| Инструменты | Магазин №30 | 77100.00 | 528150.00 | 14.60 |
| Инструменты | Магазин №24 | 62985.00 | 528150.00 | 11.93 |
| Инструменты | Магазин №10 | 60750.00 | 528150.00 | 11.50 |

## Вывод

Оконные функции позволили сохранить товар в рейтинге, день в календаре и продавца в отчёте о долях. Последний нарастающий итог совпал с выручкой предыдущей лабораторной по завершённым заказам.

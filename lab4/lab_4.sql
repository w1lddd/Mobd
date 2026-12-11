SELECT c.name AS category, p.id, p.title, p.price,
       ROW_NUMBER() OVER (w ORDER BY p.price DESC, p.id) AS rn,
       RANK() OVER (w ORDER BY p.price DESC) AS rnk,
       DENSE_RANK() OVER (w ORDER BY p.price DESC) AS dense_rnk
FROM marketplace.products AS p
JOIN marketplace.categories AS c ON c.id = p.category_id
WINDOW w AS (PARTITION BY p.category_id)
ORDER BY c.id, rn;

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

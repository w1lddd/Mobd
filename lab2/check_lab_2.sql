SELECT 'users' AS table_name, count(*) AS row_count FROM marketplace.users
UNION ALL SELECT 'sellers', count(*) FROM marketplace.sellers
UNION ALL SELECT 'categories', count(*) FROM marketplace.categories
UNION ALL SELECT 'products', count(*) FROM marketplace.products
UNION ALL SELECT 'stock', count(*) FROM marketplace.stock
UNION ALL SELECT 'carts', count(*) FROM marketplace.carts
UNION ALL SELECT 'cart_items', count(*) FROM marketplace.cart_items
UNION ALL SELECT 'orders', count(*) FROM marketplace.orders
UNION ALL SELECT 'order_items', count(*) FROM marketplace.order_items
UNION ALL SELECT 'payments', count(*) FROM marketplace.payments
UNION ALL SELECT 'reviews', count(*) FROM marketplace.reviews
UNION ALL SELECT 'addresses', count(*) FROM marketplace.addresses
UNION ALL SELECT 'deliveries', count(*) FROM marketplace.deliveries
ORDER BY table_name;

WITH checks AS (
    SELECT 1 AS test_no, 'По 3 позиции в каждом заказе' AS test_name,
           NOT EXISTS (
               SELECT o.id FROM marketplace.orders AS o
               LEFT JOIN marketplace.order_items AS oi ON oi.order_id = o.id
               GROUP BY o.id HAVING count(oi.product_id) <> 3
           ) AS passed
    UNION ALL
    SELECT 2, 'По 3 позиции в каждой корзине', NOT EXISTS (
        SELECT c.id FROM marketplace.carts AS c
        LEFT JOIN marketplace.cart_items AS ci ON ci.cart_id = c.id
        GROUP BY c.id HAVING count(ci.product_id) <> 3
    )
    UNION ALL
    SELECT 3, 'Сумма попытки платежа равна сумме заказа', NOT EXISTS (
        SELECT 1 FROM marketplace.payments AS p
        JOIN (
            SELECT order_id, sum(quantity * unit_price) AS total
            FROM marketplace.order_items GROUP BY order_id
        ) AS totals ON totals.order_id = p.order_id
        WHERE p.amount <> totals.total
    )
    UNION ALL
    SELECT 4, 'Владелец адреса совпадает с покупателем', NOT EXISTS (
        SELECT 1 FROM marketplace.deliveries AS d
        JOIN marketplace.orders AS o ON o.id = d.order_id
        JOIN marketplace.addresses AS a ON a.id = d.address_id
        WHERE a.user_id <> o.user_id
    )
    UNION ALL
    SELECT 5, 'Отзывы только на полученные покупки', NOT EXISTS (
        SELECT 1 FROM marketplace.reviews AS r
        WHERE NOT EXISTS (
            SELECT 1 FROM marketplace.orders AS o
            JOIN marketplace.order_items AS oi ON oi.order_id = o.id
            JOIN marketplace.deliveries AS d ON d.order_id = o.id
            WHERE o.user_id = r.user_id AND oi.product_id = r.product_id
              AND o.status = 'completed' AND d.status = 'delivered'
              AND r.created_at >= d.delivery_date
        )
    )
    UNION ALL
    SELECT 6, 'Платежи соответствуют статусам заказов', NOT EXISTS (
        SELECT 1 FROM marketplace.payments AS p
        JOIN marketplace.orders AS o ON o.id = p.order_id
        WHERE p.status <> CASE
            WHEN o.status IN ('paid', 'shipped', 'completed') THEN 'succeeded'
            WHEN o.status = 'cancelled' THEN 'failed' ELSE 'pending' END
          OR p.created_at < o.created_at
    )
    UNION ALL
    SELECT 7, 'Доставки соответствуют статусам заказов', NOT EXISTS (
        SELECT 1 FROM marketplace.deliveries AS d
        JOIN marketplace.orders AS o ON o.id = d.order_id
        WHERE d.status <> CASE
            WHEN o.status = 'completed' THEN 'delivered'
            WHEN o.status = 'shipped' THEN 'shipped'
            WHEN o.status = 'cancelled' THEN 'cancelled' ELSE 'pending' END
          OR d.delivery_date < o.created_at
    )
    UNION ALL
    SELECT 8, 'В корзинах активные товары с ненулевым остатком', NOT EXISTS (
        SELECT 1 FROM marketplace.cart_items AS ci
        JOIN marketplace.products AS p ON p.id = ci.product_id
        JOIN marketplace.stock AS s ON s.product_id = p.id
        WHERE NOT p.is_active OR s.quantity <= 0
    )
    UNION ALL
    SELECT 9, 'Каждый заказ имеет платеж и доставку', NOT EXISTS (
        SELECT 1 FROM marketplace.orders AS o
        WHERE NOT EXISTS (SELECT 1 FROM marketplace.payments AS p WHERE p.order_id = o.id)
           OR NOT EXISTS (SELECT 1 FROM marketplace.deliveries AS d WHERE d.order_id = o.id)
    )
    UNION ALL
    SELECT 10, 'Остаток указан для каждого товара', NOT EXISTS (
        SELECT 1 FROM marketplace.products AS p
        WHERE NOT EXISTS (SELECT 1 FROM marketplace.stock AS s WHERE s.product_id = p.id)
    )
    UNION ALL
    SELECT 11, 'Есть отсутствующие и заполненные описания',
           EXISTS (SELECT 1 FROM marketplace.products WHERE description IS NULL)
           AND EXISTS (SELECT 1 FROM marketplace.products WHERE description IS NOT NULL)
    UNION ALL
    SELECT 12, 'Представлены все 5 статусов заказа',
           (SELECT count(DISTINCT status) = 5 FROM marketplace.orders)
    UNION ALL
    SELECT 13, 'Есть корневые и дочерние категории',
           EXISTS (SELECT 1 FROM marketplace.categories WHERE parent_id IS NULL)
           AND EXISTS (SELECT 1 FROM marketplace.categories WHERE parent_id IS NOT NULL)
    UNION ALL
    SELECT 14, 'Есть исторические цены, отличающиеся от текущих', EXISTS (
        SELECT 1 FROM marketplace.order_items AS oi
        JOIN marketplace.products AS p ON p.id = oi.product_id
        WHERE oi.unit_price <> p.price
    )
)
SELECT test_no, test_name, CASE WHEN passed THEN 'OK' ELSE 'FAIL' END AS result
FROM checks
ORDER BY test_no;

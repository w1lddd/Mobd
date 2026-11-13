SELECT DISTINCT category_id AS category, price AS price_rub
FROM marketplace.products
ORDER BY category, price_rub;

SELECT id, title, price, is_active
FROM marketplace.products
WHERE is_active
  AND ((title ILIKE 'Смартфон%' AND price < 14000)
       OR (title ILIKE 'Книга%' AND price <= 1000))
ORDER BY id;

SELECT id, title, price
FROM marketplace.products
WHERE price BETWEEN 600 AND 1500
ORDER BY price ASC, id ASC;

SELECT id, user_id, status, created_at
FROM marketplace.orders
WHERE status IN ('paid', 'shipped')
ORDER BY created_at DESC, id DESC;

SELECT id, title, price
FROM marketplace.products
WHERE title ILIKE '%смартфон%'
ORDER BY id;

SELECT id, title, COALESCE(description, 'Нет описания') AS description
FROM marketplace.products
WHERE description IS NULL
ORDER BY id;

SELECT id, title, price
FROM marketplace.products
WHERE is_active
ORDER BY price DESC, title ASC, id ASC;

SELECT id, title, price
FROM marketplace.products
ORDER BY price ASC, id ASC
LIMIT 10 OFFSET 0;

SELECT id, title, price
FROM marketplace.products
ORDER BY price ASC, id ASC
LIMIT 10 OFFSET 10;

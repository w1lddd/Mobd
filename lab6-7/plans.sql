BEGIN;
CREATE TEMP TABLE bench_products ON COMMIT DROP AS
SELECT * FROM market7.products;
CREATE TEMP TABLE bench_orders ON COMMIT DROP AS
SELECT * FROM market7.orders;
ANALYZE bench_products;
ANALYZE bench_orders;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, price
FROM bench_products
ORDER BY price, id
LIMIT 10;

CREATE INDEX bench_prices
    ON bench_products (price, id);

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title, price
FROM bench_products
ORDER BY price, id
LIMIT 10;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, user_id, status, created_at
FROM bench_orders
WHERE status IN ('paid', 'shipped')
ORDER BY created_at DESC, id DESC
LIMIT 20;

CREATE INDEX bench_dispatch
    ON bench_orders (created_at DESC, id DESC)
    WHERE status IN ('paid', 'shipped');

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, user_id, status, created_at
FROM bench_orders
WHERE status IN ('paid', 'shipped')
ORDER BY created_at DESC, id DESC
LIMIT 20;

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title
FROM bench_products
WHERE specs @> '{"storage_gb":1024}'::jsonb;

CREATE INDEX bench_specs
    ON bench_products USING gin (specs jsonb_path_ops);

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, title
FROM bench_products
WHERE specs @> '{"storage_gb":1024}'::jsonb;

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

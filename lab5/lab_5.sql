BEGIN;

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

COMMIT;

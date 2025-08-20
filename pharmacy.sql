DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'public') THEN
        EXECUTE 'CREATE SCHEMA public';
    END IF;
END
$$;

SET search_path TO public;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='order_items') THEN
        EXECUTE 'DROP TABLE public.order_items CASCADE';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='orders') THEN
        EXECUTE 'DROP TABLE public.orders CASCADE';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='pharmacy_medicines') THEN
        EXECUTE 'DROP TABLE public.pharmacy_medicines CASCADE';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='medicines') THEN
        EXECUTE 'DROP TABLE public.medicines CASCADE';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='pharmacies') THEN
        EXECUTE 'DROP TABLE public.pharmacies CASCADE';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='addresses') THEN
        EXECUTE 'DROP TABLE public.addresses CASCADE';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_name='users') THEN
        EXECUTE 'DROP TABLE public.users CASCADE';
    END IF;
END $$;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'order_status') THEN
        CREATE TYPE order_status AS ENUM ('pending','reserved','paid','cancelled','completed');
    END IF;
END $$;

CREATE TABLE public.users (
    id           BIGSERIAL PRIMARY KEY,
    first_name   VARCHAR(60) NOT NULL,
    last_name    VARCHAR(60) NOT NULL,
    email        VARCHAR(120) UNIQUE,
    phone        VARCHAR(30) UNIQUE,
    created_at   TIMESTAMP NOT NULL DEFAULT NOW(),
    CHECK (phone IS NULL OR phone ~ '^[+0-9(). -]{7,25}$')
);

CREATE TABLE public.addresses (
    id           BIGSERIAL PRIMARY KEY,
    city         VARCHAR(100) NOT NULL,
    district     VARCHAR(100),
    street       VARCHAR(120) NOT NULL,
    house        VARCHAR(30) NOT NULL,
    CONSTRAINT uq_address UNIQUE (city, district, street, house)
);

CREATE TABLE public.pharmacies (
    id           BIGSERIAL PRIMARY KEY,
    name         VARCHAR(150) NOT NULL,
    address_id   BIGINT NOT NULL REFERENCES public.addresses(id) ON DELETE RESTRICT,
    phone        VARCHAR(30),
    CHECK (phone IS NULL OR phone ~ '^[+0-9(). -]{7,25}$')
);

CREATE TABLE public.medicines (
    id                BIGSERIAL PRIMARY KEY,
    active_substance  VARCHAR(150) NOT NULL,
    dosage            NUMERIC(10,3) NOT NULL,
    trade_name        VARCHAR(150),
    CONSTRAINT uq_medicine UNIQUE (active_substance, dosage, trade_name)
);


CREATE UNIQUE INDEX uq_medicine_expr
ON public.medicines (active_substance, dosage, COALESCE(trade_name, ''));

CREATE TABLE public.pharmacy_medicines (
    pharmacy_id   BIGINT NOT NULL REFERENCES public.pharmacies(id) ON DELETE CASCADE,
    medicine_id   BIGINT NOT NULL REFERENCES public.medicines(id) ON DELETE RESTRICT,
    price         NUMERIC(12,2) NOT NULL CHECK (price > 0),
    stock         INTEGER NOT NULL CHECK (stock >= 0),
    PRIMARY KEY (pharmacy_id, medicine_id)
);

CREATE TABLE public.orders (
    id            BIGSERIAL PRIMARY KEY,
    user_id       BIGINT NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    pharmacy_id   BIGINT NOT NULL REFERENCES public.pharmacies(id) ON DELETE RESTRICT,
    status        order_status NOT NULL DEFAULT 'pending',
    created_at    TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMP NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_order_pharmacy UNIQUE (id, pharmacy_id)
);

CREATE TABLE public.order_items (
    order_id     BIGINT NOT NULL,
    pharmacy_id  BIGINT NOT NULL,
    medicine_id  BIGINT NOT NULL,
    quantity     INTEGER NOT NULL CHECK (quantity > 0),
    unit_price   NUMERIC(12,2) NOT NULL CHECK (unit_price > 0),
    PRIMARY KEY (order_id, medicine_id),
    CONSTRAINT fk_order_items_order
        FOREIGN KEY (order_id) REFERENCES public.orders(id) ON DELETE CASCADE,
    CONSTRAINT fk_order_items_order_pharmacy
        FOREIGN KEY (order_id, pharmacy_id) REFERENCES public.orders(id, pharmacy_id),
    CONSTRAINT fk_order_items_inventory
        FOREIGN KEY (pharmacy_id, medicine_id) REFERENCES public.pharmacy_medicines(pharmacy_id, medicine_id)
);

CREATE OR REPLACE FUNCTION trg_touch_orders_updated_at() RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS tg_orders_touch ON public.orders;
CREATE TRIGGER tg_orders_touch
  BEFORE UPDATE ON public.orders
  FOR EACH ROW
  EXECUTE FUNCTION trg_touch_orders_updated_at();


INSERT INTO public.users (first_name, last_name, email, phone) VALUES
  ('Іван', 'Петренко', 'ivan.petrenko@example.com', '+380671112233'),
  ('Марія', 'Коваль', 'maria.koval@example.com',    '+380503334455');

INSERT INTO public.addresses (city, district, street, house) VALUES
  ('Київ',  'Шевченківський', 'Хрещатик', '10'),
  ('Львів', 'Галицький',      'Свободи',  '25');

INSERT INTO public.pharmacies (name, address_id, phone) VALUES
  ('Аптека №1', 1, '+380441234567'),
  ('Аптека "Здоров''я"', 2, '+380322223344');

INSERT INTO public.medicines (active_substance, dosage, trade_name) VALUES
  ('Ібупрофен',   200.0, 'Нурофен'),
  ('Парацетамол', 500.0, 'Парацетамол'),
  ('Амоксицилін', 250.0, 'Амоксил');

INSERT INTO public.pharmacy_medicines (pharmacy_id, medicine_id, price, stock) VALUES
  (1, 1, 99.90,  50),
  (1, 2, 79.50,  80),
  (2, 1, 95.00,  60),
  (2, 3, 149.00, 25);

INSERT INTO public.orders (user_id, pharmacy_id, status) VALUES (1, 1, 'pending');
INSERT INTO public.orders (user_id, pharmacy_id, status) VALUES (2, 2, 'pending');

INSERT INTO public.order_items (order_id, pharmacy_id, medicine_id, quantity, unit_price)
VALUES (1, 1, 1, 2, 99.90);
INSERT INTO public.order_items (order_id, pharmacy_id, medicine_id, quantity, unit_price)
VALUES (1, 1, 2, 1, 79.50);
INSERT INTO public.order_items (order_id, pharmacy_id, medicine_id, quantity, unit_price)
VALUES (2, 2, 3, 1, 149.00);


CREATE OR REPLACE VIEW v_pharmacy_inventory AS
SELECT
    p.id AS pharmacy_id,
    p.name AS pharmacy_name,
    m.id AS medicine_id,
    COALESCE(m.trade_name, m.active_substance) AS medicine_name,
    m.active_substance,
    m.dosage,
    pm.price,
    pm.stock
FROM public.pharmacy_medicines pm
JOIN public.pharmacies p ON p.id = pm.pharmacy_id
JOIN public.medicines  m ON m.id = pm.medicine_id;

CREATE OR REPLACE VIEW v_orders_detailed AS
SELECT
    o.id AS order_id,
    o.created_at,
    o.status,
    u.first_name || ' ' || u.last_name AS customer,
    p.name AS pharmacy,
    oi.medicine_id,
    COALESCE(m.trade_name, m.active_substance) AS medicine_name,
    oi.quantity,
    oi.unit_price,
    (oi.quantity * oi.unit_price) AS line_total
FROM public.orders o
JOIN public.users u ON u.id = o.user_id
JOIN public.pharmacies p ON p.id = o.pharmacy_id
JOIN public.order_items oi ON oi.order_id = o.id AND oi.pharmacy_id = o.pharmacy_id
JOIN public.medicines m ON m.id = oi.medicine_id;


TABLE public.users;
TABLE public.addresses;
TABLE public.pharmacies;
TABLE public.medicines;
TABLE public.pharmacy_medicines;
TABLE public.orders;
TABLE public.order_items;

SELECT * FROM v_pharmacy_inventory;
SELECT * FROM v_orders_detailed;

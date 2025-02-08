-- ============================================================
-- Schema — deliberately missing FK indexes to profile slowness
-- ============================================================

DROP TABLE IF EXISTS order_items CASCADE;
DROP TABLE IF EXISTS orders CASCADE;
DROP TABLE IF EXISTS users CASCADE;

-- 100 000 rows
CREATE TABLE users (
  id         SERIAL PRIMARY KEY,
  email      VARCHAR(255) UNIQUE NOT NULL,
  name       VARCHAR(255)        NOT NULL,
  country    CHAR(2)             NOT NULL DEFAULT 'IN',
  is_active  BOOLEAN             NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ         NOT NULL DEFAULT NOW()
);

-- 500 000 rows
-- NOTE: user_id has NO index — intentional (slow JOIN, slow aggregation)
CREATE TABLE orders (
  id           SERIAL PRIMARY KEY,
  user_id      INTEGER      NOT NULL,   -- FK intentionally not indexed
  status       VARCHAR(20)  NOT NULL DEFAULT 'pending',
  total_amount DECIMAL(10,2) NOT NULL,
  order_date   TIMESTAMPTZ  NOT NULL,
  created_at   TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- 1 000 000 rows
-- NOTE: order_id + product_id have NO indexes — intentional
CREATE TABLE order_items (
  id         SERIAL PRIMARY KEY,
  order_id   INTEGER       NOT NULL,   -- FK intentionally not indexed
  product_id INTEGER       NOT NULL,
  quantity   SMALLINT      NOT NULL,
  unit_price DECIMAL(10,2) NOT NULL,
  created_at TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

-- Verify table counts after data load:
-- SELECT relname, n_live_tup FROM pg_stat_user_tables ORDER BY n_live_tup DESC;

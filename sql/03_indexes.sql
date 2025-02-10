-- ============================================================
-- Index Fixes — one targeted solution per slow query
-- Run: psql $DSN -f sql/03_indexes.sql
-- ============================================================

-- ── Fix Q1: B-tree index on FK column (orders.user_id) ───────────────────
-- Root cause: no index on foreign key → hash join with seq scan
-- Fix: standard B-tree index enables index-based nested loop join
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_orders_user_id
    ON orders (user_id);

-- ── Fix Q2: Expression index — makes EXTRACT() SARGable ──────────────────
-- Root cause: function applied to column → planner can't use column index
-- Fix: rewrite query to range filter (preferred) OR add expression index
--   Option A (query rewrite — preferred):
--     WHERE order_date >= '2024-01-01' AND order_date < '2025-01-01'
--   Option B (expression index for legacy queries):
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_orders_year
    ON orders (EXTRACT(YEAR FROM order_date));

-- Also add a plain B-tree on order_date for range-based rewrites:
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_orders_order_date
    ON orders (order_date);

-- ── Fix Q3: No extra index needed — fix the query instead ────────────────
-- Root cause: WHERE user_id = '42' casts INTEGER to TEXT → seq scan
-- Fix: ensure application passes integer literals, not strings.
-- The existing PRIMARY KEY index on users.id and the idx_orders_user_id
-- (created above) are sufficient once the cast is removed.

-- ── Fix Q4: Trigram index for arbitrary LIKE patterns ────────────────────
-- Root cause: leading % prevents B-tree index on email
-- Fix: pg_trgm extension enables GIN index for all LIKE/ILIKE patterns
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_users_email_trgm
    ON users USING GIN (email gin_trgm_ops);

-- ── Fix Q5: Composite B-tree index on (order_id, product_id) ─────────────
-- Root cause: no index on either FK column in order_items
-- Fix: composite index satisfies both equality predicates in one pass
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_order_items_order_product
    ON order_items (order_id, product_id);

-- ── Fix Q6: Covering index — avoids heap fetch entirely ──────────────────
-- Root cause: index on order_id would still need heap fetch for quantity/price
-- Fix: INCLUDE extra columns in index so planner uses index-only scan
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_order_items_covering
    ON order_items (order_id) INCLUDE (quantity, unit_price);

-- ── Fix Q7: Index on GROUP BY / ORDER BY column ──────────────────────────
-- Root cause: no index on orders.user_id → HashAggregate + full seq scan
-- Fix: idx_orders_user_id (created for Q1) already covers this.
--      Also add index on total_amount for ORDER BY performance:
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_orders_total
    ON orders (total_amount DESC);

-- ── Fix Q8: Partial index for frequent status values ─────────────────────
-- Root cause: unindexed status column, OR prevents single range scan
-- Fix A: partial index covering the two most common IN-FLIGHT statuses
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_orders_status_active
    ON orders (status, order_date DESC)
    WHERE status IN ('pending', 'processing');

-- Fix B: general status index (for other status values)
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_orders_status
    ON orders (status);

-- Refresh statistics after index creation
ANALYZE users, orders, order_items;

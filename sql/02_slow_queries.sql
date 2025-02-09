-- ============================================================
-- 8 Deliberately Slow Queries (no indexes on FK columns)
-- Run: psql $DSN -f sql/02_slow_queries.sql > results/before.txt
-- ============================================================

\timing on

-- ──────────────────────────────────────────────────────────────────────────────
-- Q1: JOIN without index on FK column
-- Problem: orders.user_id has no index → sequential scan on 500k-row table
-- Cost: O(users × orders) nested loop or large hash join
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q1: FK join — orders.user_id not indexed ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT u.id, u.email, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM users u
JOIN orders o ON o.user_id = u.id
WHERE u.country = 'IN'
GROUP BY u.id, u.email
ORDER BY revenue DESC
LIMIT 20;

-- ──────────────────────────────────────────────────────────────────────────────
-- Q2: Non-SARGable predicate — function on indexed column
-- Problem: EXTRACT() applied to order_date prevents index use → full seq scan
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q2: Non-SARGable — EXTRACT(YEAR) prevents index use ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT COUNT(*), SUM(total_amount)
FROM orders
WHERE EXTRACT(YEAR FROM order_date) = 2024;

-- ──────────────────────────────────────────────────────────────────────────────
-- Q3: Implicit type cast
-- Problem: user_id is INTEGER but compared to TEXT literal → cast disables index
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q3: Implicit cast — integer column compared to text literal ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT * FROM orders WHERE user_id = '42';   -- '42' TEXT, not 42 INTEGER

-- ──────────────────────────────────────────────────────────────────────────────
-- Q4: Leading wildcard LIKE
-- Problem: LIKE '%@gmail.com' cannot use B-tree index on email → full seq scan
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q4: Leading wildcard LIKE — B-tree index unusable ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, name, email FROM users
WHERE email LIKE '%@gmail.com'
LIMIT 100;

-- ──────────────────────────────────────────────────────────────────────────────
-- Q5: Missing composite index on order_items
-- Problem: filter on (order_id, product_id) — each column unindexed → seq scan
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q5: No composite index — sequential scan on 1M-row order_items ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, quantity, unit_price
FROM order_items
WHERE order_id = 12345 AND product_id = 678;

-- ──────────────────────────────────────────────────────────────────────────────
-- Q6: Missing covering index — heap fetch for every row
-- Problem: index on order_id exists (after Q5 fix would add it) but
--          SELECT fetches extra cols → heap lookups add latency
-- (shown here without any index — plain seq scan + projection)
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q6: No covering index — fetches all columns for a range scan ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT order_id, SUM(quantity * unit_price) AS subtotal
FROM order_items
WHERE order_id BETWEEN 1000 AND 2000
GROUP BY order_id;

-- ──────────────────────────────────────────────────────────────────────────────
-- Q7: Aggregation without index on GROUP BY column
-- Problem: GROUP BY user_id on 500k rows without index → sort + hash aggregate
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q7: Aggregation without index — GROUP BY user_id on 500k orders ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT user_id, COUNT(*) AS order_count, SUM(total_amount) AS total_spent
FROM orders
GROUP BY user_id
HAVING COUNT(*) > 5
ORDER BY total_spent DESC
LIMIT 50;

-- ──────────────────────────────────────────────────────────────────────────────
-- Q8: OR on unindexed column — cannot use a single range scan
-- Problem: status column unindexed, OR forces two seq scans merged with BitmapOr
-- ──────────────────────────────────────────────────────────────────────────────
\echo '\n=== Q8: OR on unindexed status column — dual sequential scan ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, user_id, total_amount, status
FROM orders
WHERE status = 'pending' OR status = 'processing'
ORDER BY order_date DESC
LIMIT 100;

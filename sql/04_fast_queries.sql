-- ============================================================
-- Same 8 queries after indexes — with SARGable rewrites where needed
-- Run: psql $DSN -f sql/04_fast_queries.sql > results/after.txt
-- ============================================================

\timing on

\echo '\n=== Q1: FK join — now using idx_orders_user_id ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT u.id, u.email, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM users u
JOIN orders o ON o.user_id = u.id
WHERE u.country = 'IN'
GROUP BY u.id, u.email
ORDER BY revenue DESC
LIMIT 20;

\echo '\n=== Q2: Rewritten as range filter — uses idx_orders_order_date ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT COUNT(*), SUM(total_amount)
FROM orders
WHERE order_date >= '2024-01-01'
  AND order_date <  '2025-01-01';

\echo '\n=== Q3: Fixed cast — integer literal, uses idx_orders_user_id ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT * FROM orders WHERE user_id = 42;   -- integer, not '42'

\echo '\n=== Q4: Leading LIKE — now uses GIN trigram index ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, name, email FROM users
WHERE email LIKE '%@gmail.com'
LIMIT 100;

\echo '\n=== Q5: Composite index — idx_order_items_order_product ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, quantity, unit_price
FROM order_items
WHERE order_id = 12345 AND product_id = 678;

\echo '\n=== Q6: Covering index — index-only scan, no heap fetch ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT order_id, SUM(quantity * unit_price) AS subtotal
FROM order_items
WHERE order_id BETWEEN 1000 AND 2000
GROUP BY order_id;

\echo '\n=== Q7: Aggregation — idx_orders_user_id enables GroupAggregate ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT user_id, COUNT(*) AS order_count, SUM(total_amount) AS total_spent
FROM orders
GROUP BY user_id
HAVING COUNT(*) > 5
ORDER BY total_spent DESC
LIMIT 50;

\echo '\n=== Q8: Partial index — idx_orders_status_active, index-only range ==='
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id, user_id, total_amount, status
FROM orders
WHERE status IN ('pending', 'processing')
ORDER BY order_date DESC
LIMIT 100;

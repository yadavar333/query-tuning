-- pgbench custom script — tests the 4 highest-impact queries under load
-- Usage: pgbench -n -c 10 -j 2 -T 30 -f sql/05_pgbench.sql $DSN

\set uid random(1, 100000)
\set oid random(1, 500000)
\set pid random(1, 10000)

-- Q1-style: user revenue lookup
SELECT u.id, COUNT(o.id), SUM(o.total_amount)
FROM users u
JOIN orders o ON o.user_id = u.id
WHERE u.id = :uid
GROUP BY u.id;

-- Q5-style: specific item lookup
SELECT id, quantity, unit_price
FROM order_items
WHERE order_id = :oid AND product_id = :pid;

-- Q6-style: subtotal range
SELECT order_id, SUM(quantity * unit_price)
FROM order_items
WHERE order_id BETWEEN :oid AND (:oid + 100)
GROUP BY order_id;

-- Q8-style: active orders
SELECT id, user_id, total_amount
FROM orders
WHERE status IN ('pending', 'processing')
ORDER BY order_date DESC
LIMIT 10;

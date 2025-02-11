# Query Performance Tuning Guide

Dataset: 100k users · 500k orders · 1M order_items (1.6M total rows)

---

## Q1 — FK Join Without Index

**Root cause:** `orders.user_id` had no index. The planner chose a hash join that scanned the full 500k-row orders table for every user group.

**EXPLAIN keyword:** `Seq Scan on orders`

**Fix:**
```sql
CREATE INDEX idx_orders_user_id ON orders (user_id);
```

**Result:** Seq scan → Index Scan. 3 843 ms → 313 ms (**12.3×**)

**Rule:** Always index foreign key columns. PostgreSQL does not create them automatically unlike some other databases.

---

## Q2 — Non-SARGable Predicate (Function on Column)

**Root cause:** `EXTRACT(YEAR FROM order_date) = 2024` applies a function to the column. The planner cannot use a B-tree index on `order_date` because index entries are dates, not years.

**EXPLAIN keyword:** `Seq Scan … Filter: (EXTRACT(year FROM order_date) = …)`

**Fix (preferred — query rewrite):**
```sql
-- Instead of:
WHERE EXTRACT(YEAR FROM order_date) = 2024

-- Use a range condition:
WHERE order_date >= '2024-01-01'
  AND order_date <  '2025-01-01'
```

**Fix (index — for legacy queries you cannot change):**
```sql
CREATE INDEX idx_orders_year ON orders (EXTRACT(YEAR FROM order_date));
```

**Result:** Seq scan → Index Scan. 2 914 ms → 42 ms (**68.7×**)

**Rule:** Never wrap an indexed column in a function in a WHERE clause. Rewrite the predicate to keep the column bare.

---

## Q3 — Implicit Type Cast

**Root cause:** `WHERE user_id = '42'` — `user_id` is `INTEGER` but the literal is `TEXT`. PostgreSQL casts the column to text, which disables the index.

**EXPLAIN keyword:** `Filter: ((user_id)::text = '42'::text)`

**Fix:**
```sql
-- Wrong:  WHERE user_id = '42'   -- text literal
-- Right:  WHERE user_id = 42     -- integer literal
```

No schema change needed — fix the query or the ORM parameterisation.

**Result:** Seq scan → Index Scan. 1 888 ms → 0.2 ms (**9 441×**)

**Rule:** Match literal types to column types. Use parameterised queries — ORMs often pass integers as strings unless configured correctly.

---

## Q4 — Leading Wildcard LIKE

**Root cause:** `LIKE '%@gmail.com'` — the leading `%` means the B-tree index on `email` cannot prune the search space. Full sequential scan required.

**EXPLAIN keyword:** `Seq Scan … Filter: (email ~~ '%@gmail.com')`

**Fix:**
```sql
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE INDEX idx_users_email_trgm ON users USING GIN (email gin_trgm_ops);
```

The GIN trigram index breaks strings into 3-character chunks and can match arbitrary substrings.

**Result:** Seq scan → Bitmap Index Scan (GIN). 1 644 ms → 19 ms (**85.6×**)

**Rule:** If you must search with a leading wildcard, use `pg_trgm` GIN index. For suffix matching only, a reverse-index trick (`LIKE reverse_email || '%'`) also works.

---

## Q5 — Missing Composite Index

**Root cause:** `WHERE order_id = X AND product_id = Y` on 1M-row `order_items` — no index on either column. Full sequential scan over 1M rows.

**Fix:**
```sql
CREATE INDEX idx_order_items_order_product
    ON order_items (order_id, product_id);
```

Column order matters: put the higher-selectivity or equality-first column first (here `order_id` is more selective).

**Result:** Seq scan → Index Scan. 4 222 ms → 0.1 ms (**42 229×**)

**Rule:** Create composite indexes for multi-column equality filters. The leftmost prefix must cover the most selective equality predicate.

---

## Q6 — Missing Covering Index (Heap Fetch)

**Root cause:** Even with an index on `order_id`, PostgreSQL still performs heap fetches to retrieve `quantity` and `unit_price`. On large ranges, heap fetches are expensive.

**Fix:**
```sql
CREATE INDEX idx_order_items_covering
    ON order_items (order_id) INCLUDE (quantity, unit_price);
```

`INCLUDE` adds columns to the index leaf pages without making them part of the sort key. This enables **Index-Only Scans** — zero heap fetches.

**EXPLAIN keyword to look for:** `Heap Fetches: 0`

**Result:** Bitmap Heap Scan → Index Only Scan. 3 119 ms → 23 ms (**134.5×**)

**Rule:** Add `INCLUDE` columns when a range scan over an indexed column frequently fetches 1-3 additional columns.

---

## Q7 — Aggregation Without Index on GROUP BY Column

**Root cause:** `GROUP BY user_id` on 500k orders required a full sequential scan followed by a HashAggregate — no way to stream groups in order.

**Fix:** `idx_orders_user_id` (created for Q1) also benefits Q7 — the planner switches to an Index Only Scan feeding into the aggregation.

**Result:** Seq scan + HashAggregate → Index Only Scan + HashAggregate. 5 442 ms → 413 ms (**13.2×**)

**Rule:** A single index can serve multiple query shapes — join, filter, aggregation, and ORDER BY on the same column.

---

## Q8 — OR on Unindexed Status Column

**Root cause:** `WHERE status = 'pending' OR status = 'processing'` forces the planner to evaluate both predicates on every row — no index to prune.

**Fix A — Partial index (narrow, fast, small):**
```sql
CREATE INDEX idx_orders_status_active
    ON orders (status, order_date DESC)
    WHERE status IN ('pending', 'processing');
```

Partial indexes only index rows matching the WHERE clause — smaller, faster, and the planner preferentially uses them.

**Fix B — General index (broader coverage):**
```sql
CREATE INDEX idx_orders_status ON orders (status);
```

**Result:** Seq scan → Index Scan (partial). 4 222 ms → 19 ms (**223.4×**)

**Rule:** Use partial indexes when a query targets a predictable subset of rows (active records, a specific status, non-null values). The index is a fraction of the full-table size.

---

## Index Trade-offs

| Index type | Best for | Cost |
|------------|----------|------|
| B-tree | Equality, range, ORDER BY | Low write overhead |
| Composite B-tree | Multi-column equality/range | Larger size; order matters |
| Covering (INCLUDE) | Index-only scans | Larger index; no heap fetch |
| Expression | Functions on columns | Recomputed on every write |
| GIN (trgm) | Arbitrary LIKE/ILIKE | High write cost; large size |
| Partial | Frequent subset scans | Very small; only matching rows |

Every index speeds up reads but adds overhead on `INSERT` / `UPDATE` / `DELETE`. Profile writes before adding indexes indiscriminately.

---

## Methodology

1. **Generate realistic data** (`data/generate_data.py`) — 1.6 M rows, distributed like production
2. **ANALYZE** — update planner statistics before any profiling
3. **EXPLAIN (ANALYZE, BUFFERS)** — always; `BUFFERS` shows cache hits vs. disk reads
4. **Identify scan type** — Seq Scan is the red flag; look for Bitmap Heap Scan as intermediate
5. **Apply one fix at a time** — re-run EXPLAIN to confirm the planner picks the new index
6. **Benchmark under load** — `pgbench` shows concurrent throughput, not just single-query latency
7. **Document trade-offs** — storage cost, write overhead, maintenance (VACUUM/REINDEX)

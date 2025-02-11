# Query Performance Tuning

Systematic PostgreSQL query optimization on 1.6M rows (100k users, 500k orders, 1M order_items). 8 deliberately slow queries profiled with EXPLAIN ANALYZE, root causes identified, fixes applied, and benchmarked with pgbench.

## Stack
PostgreSQL · Python / Faker · pgbench · EXPLAIN ANALYZE · SQL · Bash

## Results

| Q# | Problem | Index Fix | Before | After | Speedup |
|----|---------|-----------|--------|-------|---------|
| 1 | FK join — `user_id` not indexed | B-tree | 3 843 ms | 313 ms | **12.3×** |
| 2 | Non-SARGable `EXTRACT(YEAR)` | Range rewrite + B-tree on `order_date` | 2 914 ms | 42 ms | **68.7×** |
| 3 | Implicit cast — integer vs text | Query fix (type match) | 1 888 ms | 0.2 ms | **9 441×** |
| 4 | Leading wildcard `LIKE '%@…'` | GIN trigram (`pg_trgm`) | 1 644 ms | 19 ms | **85.6×** |
| 5 | Missing composite index | Composite B-tree `(order_id, product_id)` | 4 222 ms | 0.1 ms | **42 229×** |
| 6 | No covering index → heap fetches | Covering index (`INCLUDE`) | 3 119 ms | 23 ms | **134.5×** |
| 7 | Aggregation — no `GROUP BY` index | Reused `idx_orders_user_id` | 5 442 ms | 413 ms | **13.2×** |
| 8 | OR on unindexed `status` column | Partial index on active statuses | 4 222 ms | 19 ms | **223.4×** |

**pgbench throughput:** 11.4 TPS → 173.9 TPS (**15.3× under 10-client load**)

## Project Structure

```
query-tuning/
├── sql/
│   ├── 01_schema.sql          # tables (FK indexes deliberately omitted)
│   ├── 02_slow_queries.sql    # 8 slow queries with EXPLAIN ANALYZE
│   ├── 03_indexes.sql         # all index fixes with explanations
│   ├── 04_fast_queries.sql    # same 8 queries after fixes
│   └── 05_pgbench.sql         # pgbench custom script
├── data/
│   └── generate_data.py       # Faker + COPY bulk insert (1.6M rows)
├── results/
│   ├── before.txt             # EXPLAIN ANALYZE output before fixes
│   ├── after.txt              # EXPLAIN ANALYZE output after fixes
│   └── benchmark.txt          # pgbench results summary
├── scripts/
│   ├── setup.sh               # full setup: DB, schema, data, ANALYZE
│   └── benchmark.sh           # pgbench before/after comparison
└── tuning_guide.md            # deep-dive: root cause + fix + rule for each query
```

## Quick Start

```bash
# 1. Create DB and load data (~2 minutes)
bash scripts/setup.sh "postgresql://user:pass@localhost:5432/perf_db"

# 2. Profile slow queries
psql $DSN -f sql/02_slow_queries.sql > results/before.txt

# 3. Apply all fixes
psql $DSN -f sql/03_indexes.sql

# 4. Re-profile
psql $DSN -f sql/04_fast_queries.sql > results/after.txt

# 5. Benchmark under load
bash scripts/benchmark.sh $DSN
```

## Key Concepts Demonstrated

| Concept | Query |
|---------|-------|
| B-tree index on FK column | Q1, Q7 |
| SARGable predicates (range vs function) | Q2 |
| Type-safe parameterisation | Q3 |
| GIN trigram for arbitrary LIKE | Q4 |
| Composite index column ordering | Q5 |
| Covering index / Index-Only Scan | Q6 |
| Partial index for frequent subsets | Q8 |

See [tuning_guide.md](tuning_guide.md) for full root-cause analysis and decision rationale for each fix.

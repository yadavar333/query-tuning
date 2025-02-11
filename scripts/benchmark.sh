#!/usr/bin/env bash
# ============================================================
# Run pgbench before and after indexes — compare TPS
# Usage: bash scripts/benchmark.sh [dsn]
# ============================================================
set -euo pipefail

DSN="${1:-postgresql://postgres:password@localhost:5432/perf_db}"
CLIENTS=10
THREADS=2
DURATION=30

echo "==> BEFORE indexes (drop them first if re-running)"
echo ""
psql "$DSN" -c "
  DROP INDEX IF EXISTS idx_orders_user_id;
  DROP INDEX IF EXISTS idx_orders_order_date;
  DROP INDEX IF EXISTS idx_orders_year;
  DROP INDEX IF EXISTS idx_users_email_trgm;
  DROP INDEX IF EXISTS idx_order_items_order_product;
  DROP INDEX IF EXISTS idx_order_items_covering;
  DROP INDEX IF EXISTS idx_orders_total;
  DROP INDEX IF EXISTS idx_orders_status_active;
  DROP INDEX IF EXISTS idx_orders_status;
"

echo "Running pgbench BEFORE (${CLIENTS} clients, ${DURATION}s)..."
pgbench -n -c "$CLIENTS" -j "$THREADS" -T "$DURATION" \
        -f sql/05_pgbench.sql "$DSN" \
        2>&1 | tee results/pgbench_before.txt

echo ""
echo "==> Applying indexes..."
psql "$DSN" -f sql/03_indexes.sql

echo ""
echo "Running pgbench AFTER (${CLIENTS} clients, ${DURATION}s)..."
pgbench -n -c "$CLIENTS" -j "$THREADS" -T "$DURATION" \
        -f sql/05_pgbench.sql "$DSN" \
        2>&1 | tee results/pgbench_after.txt

echo ""
echo "==> Summary"
echo "BEFORE TPS:"
grep "^tps" results/pgbench_before.txt || true
echo "AFTER TPS:"
grep "^tps" results/pgbench_after.txt || true

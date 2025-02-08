#!/usr/bin/env bash
# ============================================================
# Full setup: create DB, load schema, generate data, ANALYZE
# Usage: bash scripts/setup.sh [dsn]
# Default DSN: postgresql://postgres:password@localhost:5432/perf_db
# ============================================================
set -euo pipefail

DSN="${1:-postgresql://postgres:password@localhost:5432/perf_db}"
DB="perf_db"

echo "==> Creating database $DB (if not exists)"
createdb "$DB" 2>/dev/null || echo "     $DB already exists"

echo "==> Loading schema"
psql "$DSN" -f sql/01_schema.sql

echo "==> Generating 1.6 M rows (this takes ~60–120 s)"
pip install faker psycopg2-binary -q
python data/generate_data.py "$DSN"

echo "==> Running ANALYZE to update planner statistics"
psql "$DSN" -c "ANALYZE users, orders, order_items;"

echo "==> Table sizes:"
psql "$DSN" -c "
  SELECT
    relname                           AS table,
    pg_size_pretty(pg_total_relation_size(oid)) AS total_size,
    n_live_tup::bigint                AS rows
  FROM pg_stat_user_tables
  ORDER BY pg_total_relation_size(oid) DESC;
"
echo "Setup complete."

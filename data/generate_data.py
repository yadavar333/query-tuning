#!/usr/bin/env python3
"""
Generate 1.6 M rows using Faker and PostgreSQL COPY for fast bulk insert.

Usage:
    pip install faker psycopg2-binary
    python generate_data.py "postgresql://user:pass@localhost:5432/perf_db"
"""

import io
import random
import sys
import time
from datetime import datetime, timedelta, timezone

import psycopg2
from faker import Faker

fake = Faker()
random.seed(42)
Faker.seed(42)

N_USERS       = 100_000
N_ORDERS      = 500_000
N_ORDER_ITEMS = 1_000_000
STATUSES      = ['pending', 'processing', 'shipped', 'delivered', 'cancelled']
COUNTRIES     = ['IN', 'US', 'GB', 'DE', 'AU', 'CA', 'SG', 'FR']


def _ts(start_days_ago: int = 730) -> str:
    """Random timestamp within the past N days."""
    offset = timedelta(
        days=random.randint(0, start_days_ago),
        hours=random.randint(0, 23),
        minutes=random.randint(0, 59),
    )
    dt = datetime.now(timezone.utc) - offset
    return dt.isoformat()


def generate_users(conn) -> None:
    print(f"Generating {N_USERS:,} users …", flush=True)
    t0 = time.perf_counter()
    buf = io.StringIO()

    seen_emails = set()
    for _ in range(N_USERS):
        email = fake.email()
        while email in seen_emails:          # ensure uniqueness
            email = fake.email()
        seen_emails.add(email)

        name    = fake.name().replace('\t', ' ')
        country = random.choice(COUNTRIES)
        active  = 't' if random.random() > 0.05 else 'f'
        ts      = _ts()
        buf.write(f"{email}\t{name}\t{country}\t{active}\t{ts}\n")

    buf.seek(0)
    with conn.cursor() as cur:
        cur.copy_from(buf, 'users',
                      columns=('email', 'name', 'country', 'is_active', 'created_at'))
    conn.commit()
    print(f"  ✓ users done in {time.perf_counter()-t0:.1f}s", flush=True)


def generate_orders(conn) -> None:
    print(f"Generating {N_ORDERS:,} orders …", flush=True)
    t0 = time.perf_counter()
    buf = io.StringIO()

    for _ in range(N_ORDERS):
        user_id = random.randint(1, N_USERS)
        status  = random.choice(STATUSES)
        total   = round(random.uniform(5.0, 2000.0), 2)
        ts      = _ts()
        buf.write(f"{user_id}\t{status}\t{total}\t{ts}\t{ts}\n")

    buf.seek(0)
    with conn.cursor() as cur:
        cur.copy_from(buf, 'orders',
                      columns=('user_id', 'status', 'total_amount', 'order_date', 'created_at'))
    conn.commit()
    print(f"  ✓ orders done in {time.perf_counter()-t0:.1f}s", flush=True)


def generate_order_items(conn) -> None:
    print(f"Generating {N_ORDER_ITEMS:,} order_items …", flush=True)
    t0  = time.perf_counter()
    buf = io.StringIO()

    for _ in range(N_ORDER_ITEMS):
        order_id   = random.randint(1, N_ORDERS)
        product_id = random.randint(1, 10_000)
        qty        = random.randint(1, 10)
        price      = round(random.uniform(1.0, 500.0), 2)
        ts         = _ts()
        buf.write(f"{order_id}\t{product_id}\t{qty}\t{price}\t{ts}\n")

    buf.seek(0)
    with conn.cursor() as cur:
        cur.copy_from(buf, 'order_items',
                      columns=('order_id', 'product_id', 'quantity', 'unit_price', 'created_at'))
    conn.commit()
    print(f"  ✓ order_items done in {time.perf_counter()-t0:.1f}s", flush=True)


def verify(conn) -> None:
    print("\nRow counts:")
    with conn.cursor() as cur:
        for table in ('users', 'orders', 'order_items'):
            cur.execute(f"SELECT COUNT(*) FROM {table}")
            count = cur.fetchone()[0]
            print(f"  {table:15s}: {count:>12,}")


def main():
    dsn = sys.argv[1] if len(sys.argv) > 1 \
        else "postgresql://postgres:password@localhost:5432/perf_db"

    print(f"Connecting to: {dsn.split('@')[-1]}")
    try:
        conn = psycopg2.connect(dsn)
    except psycopg2.OperationalError as e:
        print(f"\n✗  Cannot connect: {e}")
        print("Usage: python generate_data.py 'postgresql://user:pass@host:port/db'")
        sys.exit(1)

    t_total = time.perf_counter()
    generate_users(conn)
    generate_orders(conn)
    generate_order_items(conn)
    verify(conn)
    conn.close()

    print(f"\nTotal time: {time.perf_counter()-t_total:.1f}s")
    print("Run ANALYZE to update planner statistics:")
    print("  psql $DSN -c 'ANALYZE users, orders, order_items;'")


if __name__ == '__main__':
    main()

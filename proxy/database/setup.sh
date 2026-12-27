#!/usr/bin/env bash
set -euo pipefail
: "${DATABASE_URL:?Export DATABASE_URL for the target PostgreSQL database}"
PGDATABASE="$DATABASE_URL" psql -X -v ON_ERROR_STOP=1 --single-transaction -f "$(dirname "$0")/schema.sql"

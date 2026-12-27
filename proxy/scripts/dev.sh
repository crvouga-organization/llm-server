#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${DATABASE_URL:?Export DATABASE_URL for a development PostgreSQL database}"
exec bun run src/server.ts "$@"

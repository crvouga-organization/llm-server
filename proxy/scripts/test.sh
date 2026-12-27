#!/usr/bin/env bash
# Tests edit the singleton backend settings. Always use a disposable database.
set -euo pipefail
cd "$(dirname "$0")/.."
password="$(openssl rand -hex 24)"
container="$(docker run -d --rm -p 127.0.0.1::5432 \
  -e POSTGRES_PASSWORD="$password" -e POSTGRES_DB=proxy_test postgres:18-alpine)"
trap 'docker rm -f "$container" >/dev/null' EXIT
port="$(docker port "$container" 5432/tcp)"
export TEST_DATABASE_URL="postgres://postgres:$password@$port/proxy_test"
unset DATABASE_URL
for _ in {1..60}; do
  if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres -d proxy_test >/dev/null; then
    docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d proxy_test < database/schema.sql
    # Match the production singleton without contacting a real backend.
    docker exec "$container" psql -X -v ON_ERROR_STOP=1 -U postgres -d proxy_test \
      -c "INSERT INTO llm_proxy.config (backend_url) VALUES ('http://127.0.0.1:1')"
    bun test "$@"
    exit 0
  fi
  sleep 1
done
echo "The test database did not start" >&2
exit 1

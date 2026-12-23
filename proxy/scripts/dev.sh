#!/usr/bin/env bash
# Local dev: inject DATABASE_URL from Vault (.vault.yaml at the repository root:
# apps/crvouga-organization/llm-server/dev merged over platform/dev) and run the Bun server.
set -euo pipefail

cd "$(dirname "$0")/.."

export VAULT_ADDR="${VAULT_ADDR:-https://vault.chrisvouga.dev}"

mkdir -p public

exec vault run --config dev -- sh -c '
  set -euo pipefail
  if [ -z "${DATABASE_URL:-}" ]; then
    echo "Error: DATABASE_URL not set by vault (secret/platform/dev)" >&2
    echo "Run: vault login" >&2
    exit 1
  fi
  export PORT="${PORT:-8080}"
  exec bun run src/server.ts "$@"
' sh "$@"

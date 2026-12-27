#!/usr/bin/env bash
# One-time bootstrap for THIS repository's own OpenTofu state bucket.
# Creates an R2 bucket and a token scoped to that bucket only, then prints
# the `gh secret set` commands to run. Run once per repository, by the
# operator, with CLOUDFLARE_API_TOKEN (account-level, R2 write) in the env.
# This is a bootstrap, not a reconciler: it never runs in CI and never
# touches any other repository's state.
set -euo pipefail

: "${CLOUDFLARE_API_TOKEN:?set CLOUDFLARE_API_TOKEN}"
: "${CLOUDFLARE_ACCOUNT_ID:?set CLOUDFLARE_ACCOUNT_ID}"
: "${STATE_BUCKET:?set STATE_BUCKET, e.g. <owner>-<repo>-tofu-state}"

API="https://api.cloudflare.com/client/v4/accounts/${CLOUDFLARE_ACCOUNT_ID}"
curl -fsS -X POST -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"${STATE_BUCKET}\"}" \
  "${API}/r2/buckets" >/dev/null

# Permission group id for R2 item writes, resolved from the account.
GROUP_ID="$(curl -fsS -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
  "${API}/user/api_tokens/permission_groups" |
  jq -r '.result[] | select(.name == "Workers R2 Storage Bucket Item Write") | .id')"
test -n "$GROUP_ID" && test "$GROUP_ID" != "null"

RESP="$(curl -fsS -X POST -H "Authorization: Bearer ${CLOUDFLARE_API_TOKEN}" \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"${STATE_BUCKET}-state\",\"policies\":[{\"effect\":\"allow\",\"permission_groups\":[{\"id\":\"${GROUP_ID}\"}],\"resources\":{\"com.cloudflare.edge.r2.bucket.${CLOUDFLARE_ACCOUNT_ID}_default_${STATE_BUCKET}\":\"*\"}}]}" \
  "${API}/user/api_tokens")"
ACCESS_KEY_ID="$(printf '%s' "$RESP" | jq -r '.result.id')"
TOKEN_VALUE="$(printf '%s' "$RESP" | jq -r '.result.value')"
test -n "$ACCESS_KEY_ID" && test "$ACCESS_KEY_ID" != "null"
test -n "$TOKEN_VALUE" && test "$TOKEN_VALUE" != "null"
# Account tokens authenticate to S3 with the token id as access key id and
# the SHA-256 of the token value as secret key (same model as the platform's
# own application-state token).
SECRET_ACCESS_KEY="$(printf '%s' "$TOKEN_VALUE" | sha256sum | cut -d' ' -f1)"

PASS="$(head -c 48 /dev/urandom | od -An -tx1 | tr -d ' \n')"

cat <<EOF

State bucket ${STATE_BUCKET} ready. Save these as this repository's
GitHub secrets (never commit them), then set the variables:

  gh secret set STATE_BUCKET --body "${STATE_BUCKET}"
  gh secret set STATE_ACCESS_KEY_ID --body "${ACCESS_KEY_ID}"
  gh secret set STATE_SECRET_ACCESS_KEY --body "${SECRET_ACCESS_KEY}"
  gh secret set STATE_PASSPHRASE --body "${PASS}"
  gh variable set STATE_BUCKET --body "${STATE_BUCKET}"
EOF

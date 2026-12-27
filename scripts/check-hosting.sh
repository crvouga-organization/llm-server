#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Print paths only. Fail on both a match and a Git error.
pattern='crvouga-organization[/]personal|secret[/](data/)?(platform|apps)/|(auth|vault)[.]chrisvouga[.]dev|role: app-(ci|deploy|release)'
if git grep -IlEi "$pattern" -- .; then
  echo 'Shared hosting references must be removed' >&2
  exit 1
else
  test "$?" -eq 1
fi

# The release backend uses its single-bucket pair. Routing is operator-only.
if git grep -IlEi 'cloudflare_api_(token|key)|CF_API_(TOKEN|KEY)|PRIMARY_ZONE|ZONE_IDS' -- .github/workflows; then
  echo 'Release workflows must not request Cloudflare administration credentials or zone configuration' >&2
  exit 1
else
  test "$?" -eq 1
fi

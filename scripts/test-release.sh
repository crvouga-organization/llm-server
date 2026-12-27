#!/usr/bin/env bash
set -euo pipefail
# Build a synthetic plan from the manifest and module declarations.
plan=$(python3 - <<'PYTHON'
import json
import pathlib
import re

def resources(path, prefix):
    for file in pathlib.Path(path).glob("*.tf"):
        for kind, name in re.findall(r'^resource "(\w+)" "(\w+)"', file.read_text(), re.M):
            yield f"{prefix}{kind}.{name}"

addresses = ["railway_project.this"]
if "planetscale_postgres_branch" in pathlib.Path("infra/main.tf").read_text():
    addresses.extend(["planetscale_postgres_branch.this[0]", "planetscale_postgres_branch_role.app[0]"])
for name, service in json.loads(pathlib.Path("hosting.json").read_text())["services"].items():
    public = service.get("hostname")
    module = "service" if public else "internal_service"
    folder = "railway-service" if public else "railway-internal-service"
    addresses.extend(resources("infra/modules/" + folder, f"module.{module}[{json.dumps(name)}]."))
print(json.dumps({"format_version": "1.2", "errored": False, "resource_changes": [
    {"mode": "managed", "address": addr, "change": {"actions": ["update" if addr.endswith("graphql_mutation.image") else "no-op"]}}
    for addr in addresses
]}))
PYTHON
)
jq -e -f scripts/review-release.jq <<<"$plan" >/dev/null
for edit in '.errored=true' 'del(.resource_changes[0])' '.resource_changes += [.resource_changes[0]]' \
  '.resource_changes[0].change.actions=["update"]' '.resource_changes[0].change.actions=["delete","create"]' \
  '.resource_changes[1].change.importing.id="wrong"' '.resource_changes[1].previous_address="other"' \
  '.resource_changes[1].change.actions=["delete"]' '.resource_changes[1].address="different"'; do
  if jq "$edit" <<<"$plan" | jq -e -f scripts/review-release.jq >/dev/null; then
    echo "Unsafe plan accepted for $edit" >&2
    exit 1
  fi
done

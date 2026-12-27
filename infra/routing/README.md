# Proxy hostname

One operator-only root owns the public Railway binding and both DNS records. The compute operator keeps the existing service ID, private networking and variables. The release changes only the image and deployment settings. This separation lets image updates run without changing routing. Keep the encrypted local state and plans in a restricted operator directory, with separate backups and a separately stored passphrase. Never publish plan JSON.

## Transfer

1. Freeze releases. Record the project, service and production environment IDs from Railway, confirm the active image revision and passing `/ready` deployment check, and compare the database with the source. Back up both encrypted states, DNS records and data. Verify rollback access to the original service. Keep the original private service until the transfer is verified.
2. Use OpenTofu 1.13.0. Provide `TF_VAR_railway_token`, `CLOUDFLARE_API_TOKEN`, `TF_VAR_passphrase` and `TF_VAR_route` through operator storage. The route object contains `service`, `environment`, `zone`, `traffic` and `verification`. The last two values are the **existing** CNAME and TXT record IDs. Use independently checked values for the review arguments below.
3. Initialize from this directory with `tofu init -lockfile=readonly -backend-config="path=$PRIVATE/routing.tfstate"`. Preview the full plan. Require one new domain binding, imports of the two expected IDs and only in-place content updates. The provider generates record values when it accepts the domain. Do not apply the preview.
4. During the approved maintenance window, release both DNS records from the old state without deleting them and detach the old binding. Check the original service is no longer receiving traffic. Reconcile the remaining requests without overwriting history. Compare all logs, configuration and rates.
5. Create only the new domain, then review the actual imports with known provider values. Keep shell pipe failure detection enabled. Review the exact changes before each apply.

```bash
set -euo pipefail
review() {
  tofu show -json "$PRIVATE/$1.tfplan" | jq -e -f review.jq --arg phase "$1" \
    --arg service "$service" --arg environment "$environment" --arg zone "$zone" \
    --arg traffic "$traffic" --arg verification "$verification" >/dev/null
}
tofu plan -parallelism=1 -target=railway_custom_domain.proxy -out="$PRIVATE/bind.tfplan"
review bind
tofu apply -parallelism=1 "$PRIVATE/bind.tfplan"
tofu plan -parallelism=1 -out="$PRIVATE/adopt.tfplan"
review adopt
tofu apply -parallelism=1 "$PRIVATE/adopt.tfplan"
tofu plan -parallelism=1 -detailed-exitcode
```

6. Require exit code zero. Verify both record IDs, the service binding, TLS, `/ready` and `/api/models`. Back up the encrypted state. Check for late writes on the original service before retiring it. If a gate fails, keep both databases, inspect current state and resume from the last completed step. Never reapply a stale plan or detach a verified service to force a retry.

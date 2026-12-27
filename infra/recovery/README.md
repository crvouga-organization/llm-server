# Deployment state recovery

This repository owns its existing R2 bucket and a token that grants object
access only to that bucket. The operator root owns those resources and the
three PROJECT_STATE credentials in Actions. Keep keys and backups in
separate protected storage. Never print plan JSON or pass secret values
as command arguments.

## Restore an existing installation

Pause releases. Restore the latest encrypted operator state and check its
lineage and serial against independent records. Set TF_VAR_operator_key,
TF_VAR_project_key, TF_VAR_account_id, CLOUDFLARE_API_TOKEN and GITHUB_TOKEN
privately. Use OpenTofu 1.13.0 here with a restricted directory in PRIVATE.

    umask 077
    tofu init -input=false -lockfile=readonly -backend-config="path=$PRIVATE/recovery.tfstate"
    tofu plan -input=false -parallelism=1 -detailed-exitcode -out="$PRIVATE/verify.tfplan"

Expect zero changes. Stop if any object is missing or changed. Restore a
copy of the encrypted deployment state with the project key independently.
Check lineage, serial, resource IDs, deployed revision and public health.
Keep historical keys for historical backups.

## One-time adoption

Only use this procedure on an existing deployment without an operator state.
Back up the deployment object and record its lineage and serial. Generate
two different 48-byte random keys encoded as lowercase hex, store them
separately and verify recovery. Confirm that none of the three new
Actions secret names exists before planning and immediately before apply.
GitHub may overwrite an existing value on creation.

Initialize as above. Save a targeted plan for cloudflare_r2_bucket.state
and check it with review-backend.jq in import mode. Expect exactly one
unchanged import. Apply that saved plan serially and back up the operator
state. Save a full plan and review in access mode. Expect one scoped token
and three new repository entries. Obtain the permission ID independently
for Workers R2 Storage Bucket Item Write.

    set -euo pipefail
    tofu show -json "$PRIVATE/$phase.tfplan" |
      jq -e -f review-backend.jq --arg phase "$phase" \
        --arg account "$TF_VAR_account_id" --arg permission "$permission" >/dev/null

Apply only the reviewed saved plan with -parallelism=1. Back up the state,
verify token scope and read the original object through the new credentials.
Confirm an unchanged follow-up plan and successful production deployment.
Verify recovery before retiring any earlier access.

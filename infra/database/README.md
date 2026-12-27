# Database administration

Only the project operator runs this root. It manages the existing PlanetScale Postgres branch, its application role and the repository's `PROJECT_DATABASE_URL` secret. The compute operator supplies the identical connection as `DATABASE_URL`. The release job reads no database credentials. Routine deployments cannot import or remove branches or roles.

## Recovery and checks

Restore the encrypted operator state and its independent key. Keep the original role password in private recovery storage. The API returns it only when the role is created. Never rotate it as part of an import.

Use OpenTofu 1.13.0 with tracing disabled. Provide the GitHub and PlanetScale provider credentials through their environment variables. Supply `TF_VAR_database_key`, `TF_VAR_role_password` and `TF_VAR_identity` using protected operator inputs. The identity object names the organization, database, branch ID and role ID. Keep all files outside the repository.

```bash
set -euo pipefail
umask 077
tofu init -input=false -lockfile=readonly -backend-config="path=$PRIVATE/database.tfstate"
tofu plan -input=false -parallelism=1 -detailed-exitcode -out="$PRIVATE/check.tfplan"
```

Expect exit code zero. Stop if any resource would change. Independently connect through the verified application role using protected PostgreSQL environment variables, TLS and read-only access. Run the following check before any transfer and after each restore. The provider omits the create-time major version on import. Declaring it on the imported branch forces replacement.

```bash
test "$(psql -XAtq -v ON_ERROR_STOP=1 -c "select current_setting('server_version_num')::int / 10000")" = 18
```

## Historical database transfer

1. Pause releases. Verify an encrypted full database dump and the current deployment state. Match the actual connection, branch ID, region, size, version, role grants and environment. Confirm that the new Actions secret is absent. Preserve all other secret metadata. Do not log or upload plan JSON.
2. Preview the operator root in fresh encrypted state. Require two no-op imports and one new repository secret with exactly the current connection. Stop on a mismatch. Then plan the application root with the currently deployed image, identical application inputs, the existing connection as `TF_VAR_database_url` and temporary operator credentials.
3. Check each plan from its own root. Set `phase=release` for the application transfer or `phase=adopt` for the operator import. Use the absolute path of [review.jq](review.jq) as `guard`. The verified connection file must have no trailing newline. Check retained resource IDs and inspect all refresh differences separately.

```bash
set -euo pipefail
tofu show -json "$plan" |
  jq -e --arg phase "$phase" --arg repo "llm-server" \
    --argjson db "$TF_VAR_identity" --rawfile url "$PRIVATE/connection" -f "$guard" >/dev/null
```

4. Apply only the reviewed release plan with `tofu apply -parallelism=1 "$plan"`. Verify the original live connection and resources. Replan and recheck the import after release. Apply the reviewed adoption plan serially only if the new secret is still absent. On interruption, inspect both states before resuming.
5. Verify the restored states, all unaffected secret timestamps and a zero-change plan in each root. Plan the release without operator credentials. Verify the deployed image, application connection and public health before retiring any old repository credential copies. Keep the backups.

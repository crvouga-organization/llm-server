# Database transfer

This local OpenTofu root grants temporary access only to the new database.
Keep the private service disconnected from public DNS during the restore.
Provide the PlanetScale organization and operator credentials through
`TF_VAR_organization`, `TF_VAR_service_token_id` and `TF_VAR_service_token`.
Generate a separate `TF_VAR_passphrase` and keep it in private operator
storage until the role has been retired. The state and saved plans are encrypted.

1. Run `tofu init -lockfile=readonly` in this directory. Save a plan with
   `tofu plan -out=restore.tfplan`. Verify it only creates the restore role
   on the expected database, then run `tofu apply restore.tfplan`.
2. Pass the sensitive `connection` output directly to libpq in the transfer
   process. Never print it or write it to a log. Confirm the destination
   has no proxy schema. Restore the verified custom archive in a single
   transaction as the permanent database owner, without source ACLs or
   owners. Compare the log records, backend configuration and rates.
3. After quiescing the old writer, reconcile the final rows and verify
   the new database before attaching public DNS. Retain the source backup.
4. Use `tofu plan -destroy -out=revoke.tfplan` here. Verify only the
   temporary role will be removed, then run `tofu apply revoke.tfplan`.
   Confirm the role is absent and retain encrypted evidence privately.

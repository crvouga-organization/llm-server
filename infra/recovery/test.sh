#!/usr/bin/env bash
# Local encryption rehearsal with synthetic keys and a built-in resource.
set -euo pipefail
umask 077
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
TF_VAR_previous_state_passphrase=$(openssl rand -hex 48)
TF_VAR_state_passphrase=$(openssl rand -hex 48)
export TF_VAR_previous_state_passphrase TF_VAR_state_passphrase
cat > "$tmp/encryption.tf" <<'TF'
variable "previous_state_passphrase" { sensitive = true }
terraform {
  encryption {
    key_provider "pbkdf2" "state" { passphrase = var.previous_state_passphrase }
    method "aes_gcm" "state" { keys = key_provider.pbkdf2.state }
    state {
      method   = method.aes_gcm.state
      enforced = true
    }
    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}
TF
echo 'resource "terraform_data" "sample" { input = "original" }' > "$tmp/main.tf"
tofu -chdir="$tmp" init -input=false >/dev/null
tofu -chdir="$tmp" plan -input=false -out=initial.tfplan >/dev/null
tofu -chdir="$tmp" show -json initial.tfplan |
  jq -e '[.resource_changes[].change.actions] == [["create"]]' >/dev/null
tofu -chdir="$tmp" apply -input=false initial.tfplan >/dev/null
jq -e '(.meta | keys) == ["key_provider.pbkdf2.state"]' "$tmp/terraform.tfstate" >/dev/null

cp infra/encryption.tf "$tmp/"
echo 'resource "terraform_data" "sample" { input = "new" }' > "$tmp/main.tf"
tofu -chdir="$tmp" plan -input=false -out=next.tfplan >/dev/null
tofu -chdir="$tmp" show -json next.tfplan |
  jq -e '[.resource_changes[].change.actions] == [["update"]] and
    .resource_changes[0].change.before.input == "original"' >/dev/null
tofu -chdir="$tmp" apply -input=false next.tfplan >/dev/null
for artifact in terraform.tfstate next.tfplan; do
  jq -e '.encrypted_data and (.meta | keys) == ["key_provider.pbkdf2.project"]' "$tmp/$artifact" >/dev/null
done
# Verify that recovery reads the migrated state without the previous key.
TF_VAR_previous_state_passphrase=$(openssl rand -hex 48)
tofu -chdir="$tmp" show -json terraform.tfstate |
  jq -e '.values.root_module.resources[0].values.input == "new"' >/dev/null
tofu -chdir="$tmp" plan -input=false -detailed-exitcode >/dev/null
echo "Encrypted state migrated, independently restored and unchanged on replan."

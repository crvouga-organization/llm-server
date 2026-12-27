#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
account=0123456789abcdef0123456789abcdef
permission=abcdef0123456789abcdef0123456789
bucket=crvouga-organization-llm-server-tofu-state
initial=$(jq -nc --arg account "$account" --arg bucket "$bucket" '
  {account_id:$account,name:$bucket,jurisdiction:"default"} as $binding |
  {errored:false,variables:{account_id:{value:$account}},
   checks:[{address:{to_display:"var.account_id"},status:"pass"}],
   resource_changes:[{mode:"managed",address:"cloudflare_r2_bucket.state",
    change:{actions:["no-op"],before:$binding,after:$binding,
      importing:{id:($account+"/"+$bucket+"/default")}}}]}')
access=$(jq -c --arg permission "$permission" --arg account "$account" --arg bucket "$bucket" '
  def new($address;$value): {mode:"managed",address:$address,change:{actions:["create"],before:null,after:$value}};
  del(.resource_changes[0].change.importing) | .variables.project_key.value=("a"*96) |
  .resource_changes += [
    new("github_actions_secret.project";{repository:"llm-server",secret_name:"PROJECT_STATE_PASSPHRASE",value:("a"*96)}),
    new("cloudflare_account_token.state";{
      name:($bucket+"-backend"),account_id:$account,
      policies:[{effect:"allow",permission_groups:[{id:$permission}],
        resources:({("com.cloudflare.edge.r2.bucket."+$account+"_default_"+$bucket):"*"}|tojson)}]}),
    new("github_actions_secret.access";{repository:"llm-server",secret_name:"PROJECT_STATE_ACCESS_KEY_ID"}),
    new("github_actions_secret.secret";{repository:"llm-server",secret_name:"PROJECT_STATE_SECRET_ACCESS_KEY"})
  ]' <<<"$initial")
check() {
  local candidate result=reject
  candidate=$(jq -c "$4" <<<"$3")
  if jq -e -f review-backend.jq --arg account "$account" --arg permission "$permission" \
    --arg phase "$2" <<<"$candidate" >/dev/null; then result=allow; fi
  if [[ $result != "$1" ]]; then
    echo "Expected $1 for $2 $4, got $result" >&2
    exit 1
  fi
}
check allow import "$initial" '.'
check allow access "$access" '.'
check reject access "$initial" '.'
check reject import "$access" '.'
for edit in 'del(.resource_changes[0].change.importing)' '.resource_changes[0].change.importing.id="other"' \
  '.resource_changes[0].change.actions=["update"]' '.resource_changes[0].change.after.name="other"' \
  '.resource_changes += [.resource_changes[0]]' '.checks[0].status="unknown"'; do
  check reject import "$initial" "$edit"
done
for edit in '.resource_changes[1].change.after.value="wrong"' '.resource_changes[1].change.after.repository="wrong"' \
  '.resource_changes[1].change.actions=["update"]' '.resource_changes[2].change.after.policies[0].resources="{\"*\":\"*\"}"' \
  '.resource_changes[2].change.after.policies[0].permission_groups[0].id="admin"' \
  '.resource_changes[2].change.after.policies += [.resource_changes[2].change.after.policies[0]]' \
  '.resource_changes[3].change.after.repository="other"' '.resource_changes[4].change.after.secret_name="OTHER"' \
  '.resource_changes[0].change.actions=["delete","create"]' 'del(.resource_changes[1])' \
  '.resource_changes[1].previous_address="old"' '.resource_drift=[.resource_changes[3]]' '.errored=true'; do
  check reject access "$access" "$edit"
done
echo "All backend adoption and scope checks passed."

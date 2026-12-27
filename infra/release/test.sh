#!/usr/bin/env bash
set -euo pipefail
if grep -Eq 'RAILWAY_TOKEN|TF_VAR_railway_token|secrets: *inherit|toJSON\(secrets' .github/workflows/*.yml; then
  echo 'Do not give the deployment account-level Railway access.' >&2
  exit 1
fi
grep -q 'secrets.RAILWAY_RELEASE' .github/workflows/deploy.yml
grep -q 'Project-Access-Token' infra/release/versions.tf

# Verify state-only transfers against recorded identities from outside the plan.
snapshot=$(jq -nc '
  ["railway_project.this"] + (["railway_service.this", "railway_variable_collection.this",
     "graphql_mutation.image", "graphql_mutation.settings", "graphql_mutation.regions"] | map("module.internal_service[\"llm-proxy\"]."+.))
  | map({key:.,value:("original-"+.)}) | from_entries | {ids:., imports:., outputs:{}}')
export TF_VAR_database_url="postgres://app:fixture@example.test/app"
for phase in release adopt; do
  plan=$(jq -nc --argjson snapshot "$snapshot" --arg phase "$phase" '
    {format_version:"1.2",errored:false,output_changes:{database_url:(
      if $phase=="release" then {actions:["delete"],before_sensitive:true,before:env.TF_VAR_database_url}
      else {actions:["create"],after_sensitive:true,after:env.TF_VAR_database_url} end)},resource_changes:[
      $snapshot.ids | to_entries[] | .key as $a | {id:.value} as $item |
      ($a | contains("graphql_mutation")) as $operation |
      select($phase=="release" or ($operation|not)) |
      {address:$a,mode:"managed",change:(
        if $operation then {actions:["no-op"],before:$item,after:$item}
        elif $phase=="adopt" then {actions:["no-op"],before:$item,after:$item,importing:{id:$item.id}}
        else {actions:["forget"],before:$item,after:null} end)}]}')
  review() { jq -e --arg phase "$phase" --argjson original "$snapshot" -f infra/release/transfer.jq >/dev/null; }
  review <<<"$plan"
  for patch in 'del(.output_changes.database_url)' '.output_changes.database_url.actions=["update"]' \
      '.output_changes.database_url |= (.before="wrong" | .after="wrong")' '.output_changes.database_url |= (.before_sensitive=false | .after_sensitive=false)' \
      '.errored=true' '.checks=[{status:"unknown"}]' '.resource_changes += [.resource_changes[0]]' \
      'del(.resource_changes[0])' '.resource_changes[0].change.actions=["delete"]' \
      '.resource_changes[2].change.actions=["update"]' '.resource_changes[1].change.before.id="wrong"' \
      '.resource_changes[2].change.importing.id="wrong"' '.resource_changes[1].previous_address="old"' \
      '.output_changes.extra.actions=["create"]' '.resource_drift=.resource_changes'; do
    if jq "$patch" <<<"$plan" | review; then echo "Unsafe $phase passed $patch" >&2; exit 1; fi
  done
done

# No live credential or provider access is necessary for the delivery check.
export TF_VAR_credential='{"token":"fixture","project_id":"project"}'
plan=$(jq -nc '{variables:{credential:{value:(env.TF_VAR_credential|fromjson)}}, errored:false,
  checks:[{status:"pass"}],resource_changes:[{address:"github_actions_secret.release",type:"github_actions_secret",mode:"managed",
  change:{actions:["create"],before:null,after_sensitive:{value:true},
  after:{repository:"llm-server",secret_name:"RAILWAY_RELEASE",value:env.TF_VAR_credential}}}]}')
delivery() { jq -e -f infra/access/review.jq >/dev/null; }
delivery <<<"$plan"
for patch in '.errored=true' '.resource_changes[0].change.actions=["update"]' '.resource_changes[0].change.after.repository="other"' \
    '.resource_changes[0].change.after.value="{}"' '.resource_changes[0].change.after_sensitive.value=false' \
    '.resource_changes[0].change.after.secret_name="OTHER"' '.resource_changes+=.resource_changes'; do
  if jq "$patch" <<<"$plan" | delivery; then echo "Unsafe delivery passed $patch" >&2; exit 1; fi
done
python3 scripts/test-deployment.py
echo "Scoped release gates passed."

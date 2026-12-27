#!/usr/bin/env bash
# Synthetic fixtures only. Never send a real credential as a CLI argument.
set -euo pipefail
if grep -Ei 'PLANETSCALE_(SERVICE_TOKEN|ORGANIZATION)|TF_VAR_database_name' .github/workflows/deploy.yml; then
  echo 'Database administration is operator-only.' >&2
  exit 1
fi
# Deployment updates only the scoped image and settings. Database and
# application variables are exclusively managed by the operator.
if grep -Eiq 'PROJECT_DATABASE_URL|TF_VAR_database_url|TF_VAR_app_secrets|app-secrets.json' .github/workflows/deploy.yml; then
  echo 'Keep runtime variables in the operator root.' >&2
  exit 1
fi
for key in $(jq -r '.services[].secrets[]?' hosting.json); do
  if grep -Fiq "secrets.$key" .github/workflows/deploy.yml; then
    echo 'Runtime secrets must stay out of the deployment workflow.' >&2
    exit 1
  fi
done
grep -Fq 'DATABASE_URL = local.database_url' infra/main.tf
grep -Fq 'secrets.RAILWAY_RELEASE' .github/workflows/deploy.yml
db='{"organization":"org","database":"project","branch_id":"branch","role_id":"role"}'
url='postgres://app:fixture@db.example.psdb.cloud/db?sslmode=require'
for phase in release adopt; do
  plan=$(jq -nc --arg phase "$phase" --arg url "$url" '
    def binding($kind; $to; $id; $attrs):
      {organization:"org",database:"project",id:$id} as $key |
      ($key + $attrs) as $state |
      {mode:"managed",type:$kind} +
      if $phase == "release" then
        {address:($kind + "." + (if $to == "main" then "this" else $to end) + "[0]"),
         change:{before:$state,actions:["forget"]}}
      else
        {address:($kind + "." + $to),
         change:{before:$state,after:$state,actions:["no-op"],
           importing:{id:(($key + (if $to == "app" then {branch:"main"} else {} end))|tojson)}}}
      end;
    {format_version:"1.2",errored:false,resource_changes:[
      binding("planetscale_postgres_branch";"main";"branch";{name:"main",region:"us-east",cluster_size:"PS_5_AWS_ARM"}),
      binding("planetscale_postgres_branch_role";"app";"role";{name:"app",branch:"main",inherited_roles:["postgres"]})
    ]} |
    if $phase == "release" then
      .output_changes.database_url = {before:$url,after:$url,actions:["no-op"]}
    else
      .resource_changes += [{mode:"managed",address:"github_actions_secret.connection",
        change:{actions:["create"],after:{repository:"project",secret_name:"PROJECT_DATABASE_URL",value:$url}}}]
    end')
  review() {
    jq -e --arg phase "$phase" --arg repo project --argjson db "$db" --arg url "$url" -f infra/database/review.jq >/dev/null
  }
  review <<<"$plan"
  edits=('.errored=true' '.checks=[{status:"unknown"}]' 'del(.resource_changes[0])'
    '.resource_changes += [.resource_changes[0]]' '.resource_changes[1].previous_address="other"'
    '.resource_changes[0].change.actions=["delete","create"]' '.resource_changes[1].change.actions=["update"]'
    '.resource_changes[1].address="wrong"' '.resource_drift=[{type:"planetscale_postgres_branch",change:{actions:["update"]}}]')
  if [[ $phase == adopt ]]; then
    edits+=('.resource_changes[1].change.after.inherited_roles=[]' '.resource_changes[1].change.importing.id="{}"'
      '.resource_changes[0].change.after.major_version="17"' '.resource_changes[2].change.after.repository="other"'
      '.resource_changes[2].change.after.secret_name="other"' '.resource_changes[2].change.after.value="wrong"'
      '.resource_changes[2].change.actions=["update"]')
  else
    edits+=('.resource_changes[1].change.before.id="wrong"' '.output_changes.database_url.after="changed"'
      '.resource_changes += [{mode:"managed",address:"other",change:{actions:["forget"]}}]')
  fi
  for edit in "${edits[@]}"; do
    if jq "$edit" <<<"$plan" | review 2>/dev/null; then echo "Unsafe $phase allowed $edit" >&2; exit 1; fi
  done
done
echo 'Database transfer checks passed.'

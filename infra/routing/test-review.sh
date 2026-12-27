#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
plan=$(jq -n '
  def item($address; $value):
    {address:$address,mode:"managed",change:{actions:["no-op"],after:$value}};
  def dns($key; $name; $type; $content):
    item("cloudflare_dns_record." + $key; {id:$key, zone_id:"zone",name:$name,type:$type,content:$content,ttl:1,proxied:false})
    | .change.before = (.change.after | .content = "old")
    | .change.actions = ["update"] | .change.importing = {id:("zone/"+$key)};
  "llm-proxy.chrisvouga.dev" as $host |
  {errored:false,resource_changes:[
    item("railway_custom_domain.proxy";{domain:$host, service_id:"service",environment_id:"environment",
      target_port:8080,dns_record_value:"target.up.railway.app",verification_host_label:"_railway-verify.llm-proxy",
      verification_record_value:"verification-value"}),
    dns("traffic";$host;"CNAME";"target.up.railway.app"),
    dns("verification";"_railway-verify."+$host;"TXT";"verification-value")
  ]}')
test_plan() {
  local result=reject variant
  variant=$(jq -c "$3" <<<"$plan")
  if jq -e -f review.jq --arg service service --arg environment environment \
      --arg phase "$1" --arg zone zone --arg traffic traffic --arg verification verification \
      <<<"$variant" >/dev/null; then result=allow; fi
  if [[ $result != "$2" ]]; then echo "Expected $2 for $1 $3" >&2; exit 1; fi
}
bind='.resource_changes |= .[:1] | .resource_changes[0].change.actions = ["create"]'
test_plan bind allow "$bind"
test_plan bind reject "$bind | .resource_changes[0].change.after.service_id = \"other\""
test_plan bind reject "$bind | .resource_changes[0].change.after.target_port = 9090"
test_plan bind reject '.'
test_plan adopt allow '.'
test_plan adopt reject '.resource_changes |= .[:2]'
test_plan adopt reject '.resource_changes += [.resource_changes[0]]'
test_plan adopt reject '.resource_changes[0].change.after.environment_id = "wrong"'
test_plan adopt reject '.resource_changes[1].change.importing.id = "zone/wrong"'
test_plan adopt reject '.resource_changes[1].change.after.content = "wrong.example.com"'
test_plan adopt reject '.resource_changes[1].change.after.proxied = true'
test_plan adopt reject '.resource_changes[1].change.after.comment = "unrelated change"'
test_plan adopt reject '.resource_changes[2].change.actions = ["delete","create"]'
test_plan adopt reject '.resource_changes[2].change.after.name = "other.example.com"'
test_plan adopt reject '.resource_changes[2].change.after.content = "other-value"'
test_plan adopt reject '.checks = [{status:"unknown"}]'
test_plan adopt reject '.errored = true'
test_plan adopt reject '.resource_drift = [.resource_changes[0]]'
echo "Routing plan checks passed."

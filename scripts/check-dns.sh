#!/usr/bin/env bash
# Only public Railway answers leave the JSON filter. Do not log the plan.
set -euo pipefail
check_answer() {
  local host=$1 kind=$2 expected=$3 actual
  for attempt in 1 2 3; do
    if actual=$(dig +short +time=5 +tries=1 "$host." "$kind") && [[ $actual == "$expected" ]]; then
      return 0
    fi
    if [[ $attempt != 3 ]]; then sleep 3; fi
  done
  echo "Unexpected $kind answer for $host" >&2
  return 1
}

# OpenTofu puts refreshed data reads in prior_state. Reject deferred lookups.
records=$(jq -er --slurpfile manifest hosting.json '
  if any(.resource_changes[]?; .address == "data.graphql_query.binding") then error("Binding must be known during plan") else . end |
  if ($manifest[0].services | keys) != ["llm-proxy"] or $manifest[0].services["llm-proxy"].hostname != null
    then error("The independent routing root owns the proxy domain") else . end |
  ["llm-proxy.chrisvouga.dev"] as $hosts |
  [.prior_state.values.root_module.resources[] |
    select(.mode == "data" and .address == "data.graphql_query.binding") |
    (.values.query_response | fromjson).data.serviceInstance.domains.customDomains[] |
    select(.status.verified == true) |
    {domain, verification_host_label:.status.verificationDnsHost,
      verification_record_value:.status.verificationToken,
      dns_record_value:([.status.dnsRecords[] |
        select(.recordType == "DNS_RECORD_TYPE_CNAME" and .purpose == "DNS_RECORD_PURPOSE_TRAFFIC_ROUTE") |
        .requiredValue] | if length == 1 then .[0] else error("Expected one CNAME") end)}] as $domains |
  if ($hosts | length) > 0 and ($domains | map(.domain) | sort) == $hosts then
    $domains[] |
    .verification_host_label as $label |
    ("_railway-verify." + .domain) as $fqdn |
    select(($label | startswith("_railway-verify.")) and
      ($label == $fqdn or ($fqdn | startswith($label + "."))) and
      (.dns_record_value | test("^[a-z0-9-]+[.]up[.]railway[.]app$")) and
      (.verification_record_value | length > 0)) |
    [.domain, .dns_record_value, $fqdn, .verification_record_value] | @tsv
  else error("Missing or changed Railway binding") end')
test "$(wc -l <<<"$records")" -eq 1
while IFS=$'\t' read -r domain target label proof; do
  check_answer "$domain" CNAME "$target."
  check_answer "$label" TXT "\"$proof\""
done <<<"$records"

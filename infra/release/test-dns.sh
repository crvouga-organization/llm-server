#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Use a shell function in a subshell to keep DNS lookups offline.
script=$PWD/scripts/check-dns.sh
cd "$tmp"
echo '{"services":{"llm-proxy":{"port":8080}}}' > hosting.json
dig() {
  case "${*: -2}" in
    'llm-proxy.chrisvouga.dev. CNAME') echo web.up.railway.app. ;;
    '_railway-verify.llm-proxy.chrisvouga.dev. TXT') echo '"proof"' ;;
    *) return 1 ;;
  esac
}
sleep() { :; }
export -f dig sleep
binding='{"domain":"llm-proxy.chrisvouga.dev","status":{"verified":true,"verificationDnsHost":"_railway-verify.llm-proxy","verificationToken":"proof","dnsRecords":[{"recordType":"DNS_RECORD_TYPE_CNAME","purpose":"DNS_RECORD_PURPOSE_TRAFFIC_ROUTE","requiredValue":"web.up.railway.app"}]}}'
plan_binding() {
  jq -cn --argjson binding "$1" '
    {data:{serviceInstance:{domains:{customDomains:[$binding]}}}} as $response |
    {prior_state:{values:{root_module:{resources:[
      {mode:"data",address:"data.graphql_query.binding",values:{query_response:($response|tojson)}}]}}}}'
}
plan_binding "$binding" | bash "$script"
for edit in '.status.verified=false' '.domain="wrong.example.com"' '.status.dnsRecords=[]' \
  '.status.dnsRecords += .status.dnsRecords' '.status.dnsRecords[0].requiredValue="other.up.railway.app"' \
  '.status.verificationDnsHost="_railway-verify.other"' '.status.verificationToken="bad"'; do
  if plan_binding "$(jq -c "$edit" <<<"$binding")" | bash "$script" 2>/dev/null; then echo "Bad binding accepted $edit" >&2; exit 1; fi
done
if plan_binding "$binding" | jq 'del(.prior_state.values.root_module.resources[])' | bash "$script" 2>/dev/null; then exit 1; fi
echo 'Independent proxy DNS verification passed.'

# Review the binding first. Only then are the provider's DNS values known.
def host: "llm-proxy.chrisvouga.dev";
def domain:
  .address == "railway_custom_domain.proxy" and
  .change.importing == null and
  (.change.after | .domain == host and .target_port == 8080 and
   .service_id == $service and .environment_id == $environment);
def record($label; $id; $type; $name; $content):
  .address == ("cloudflare_dns_record." + $label) and
  .change.importing.id == ($zone + "/" + $id) and
  (.change.actions == ["update"] or .change.actions == ["no-op"]) and
  all(.change.before, .change.after;
    .id == $id and .zone_id == $zone and .type == $type and .name == $name and
    .ttl == 1 and .proxied != true) and
  .change.after.content == $content and
  ((.change.before | del(.content, .modified_on)) == (.change.after | del(.content, .modified_on)));

.errored == false and (.resource_drift // []) == [] and
(.resource_changes | type == "array") and
all(.resource_changes[]; .mode == "managed" and .previous_address == null) and
all(.checks[]?; .status == "pass" or
  ($phase == "bind" and .address.to_display == "railway_custom_domain.proxy" and .status == "unknown")) and
if $phase == "bind" then
  (.resource_changes | length == 1) and
  all(.resource_changes[]; domain and .change.actions == ["create"])
elif $phase == "adopt" then
  (.resource_changes | length == 3) and $traffic != $verification and
  any(.resource_changes[]; domain and .change.actions == ["no-op"]) and
  ([.resource_changes[] | select(domain) | .change.after][0] as $d |
    ($d.dns_record_value | endswith(".up.railway.app")) and
    ($d.verification_record_value | length > 0) and
    ($d.verification_host_label == "_railway-verify.llm-proxy" or $d.verification_host_label == ("_railway-verify." + host)) and
    any(.resource_changes[]; record("traffic"; $traffic; "CNAME"; host; $d.dns_record_value)) and
    any(.resource_changes[]; record("verification"; $verification; "TXT"; ("_railway-verify." + host); $d.verification_record_value)))
else false end

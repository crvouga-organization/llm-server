# For this existing service, permit only the two in-place rollout changes.
def service: "module.internal_service[\"llm-proxy\"].";
def expected: [
  (service + "graphql_mutation.regions"),
  (service + "graphql_mutation.image"),
  (service + "graphql_mutation.settings")
];
# Inspect the saved plan in memory. Never log resource values or user inputs.
def allowed:
  (.address | type == "string" and length > 0) and
  .previous_address == null and .change.importing == null and
  (.change.actions as $actions |
    if .mode == "managed" then
      $actions == ["no-op"] or $actions == ["create"] or $actions == ["update"]
    elif .mode == "data" then
      $actions == ["read"] or $actions == ["no-op"]
    else false end);

.format_version == "1.2" and .errored == false and
(.resource_changes | type == "array" and length > 0) and
any(.resource_changes[]; .mode == "managed") and
all(.resource_changes[]; allowed) and
all(.resource_drift[]?; allowed) and
all(.checks[]?; .status == "pass" or .status == "unknown") and
all(.resource_changes[]; .mode == "managed") and
([.resource_changes[] | .address] | sort) == (expected | sort) and
all(.resource_changes[] | select(.mode == "managed");
    .change.actions == ["no-op"] or
    (.change.actions == ["update"] and
     (.address == (service + "graphql_mutation.image") or
      .address == (service + "graphql_mutation.settings"))))

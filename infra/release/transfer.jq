# Compare both transfer plans with the same independently verified snapshot.
def service: "module.internal_service[\"llm-proxy\"].";
def admin: ["railway_project.this", (service+"railway_service.this"),
  (service+"railway_variable_collection.this")];
def operations: ["image", "settings", "regions"] | map(service + "graphql_mutation." + .);
def unchanged: .change.actions == ["no-op"] and .change.before == .change.after;
def identity:
  .address as $a | .change.before.id == $original.ids[$a] and
  ($original.ids[$a] | type == "string" and length > 0);
def drift:
  .address as $a | .change.before as $b | .change.after as $c |
  $phase == "release" and .change.actions == ["update"] and identity and
  if $a == (service+"railway_service.this") then
    $c.source_image == $original.image and ($b + {source_image:$original.image}) == $c
  elif $a == (service+"graphql_mutation.settings") then
    $b.query_response_input_key_map as $old | $c.query_response_input_key_map as $new |
    ($b + {query_response_input_key_map:$new}) == $c and ($old|keys) == ($new|keys) and
    all($old | keys[]; . as $key | $old[$key] == $new[$key] or
      ((["healthcheckTimeout","drainingSeconds","startCommand"] | index($key)) != null and
      $c.mutation_variables[$key] == "null"))
  else false end;
.format_version == "1.2" and .errored == false and
($phase == "release" or $phase == "adopt") and
all(.checks[]?; .status == "pass") and
($original.ids | keys) == ((admin + operations) | sort) and
([.resource_changes[].address] | sort) == (if $phase == "release" then (admin + operations) else admin end | sort) and
all(.resource_changes[];
  .address as $a |
  .mode == "managed" and .previous_address == null and identity and
  if $phase == "release" then
    .change.importing == null and
    (if (admin | index($a)) != null then
      .change.actions == ["forget"] and .change.after == null
    else unchanged end)
  else
    unchanged and .change.importing.id == $original.imports[$a] and
    (.change.importing.id | type == "string" and length > 0)
  end) and
all(.resource_drift[]?; drift) and
(.output_changes.database_url |
  if $phase == "release" then
    .actions == ["delete"] and .before_sensitive == true and .before == env.TF_VAR_database_url and .after == null
  else
    .actions == ["create"] and .after_sensitive == true and .after == env.TF_VAR_database_url and .before == null
  end) and
(env.TF_VAR_database_url | type == "string" and length > 0) and
all((.output_changes // {} | to_entries | map(select(.key != "database_url")))[];
  .value.actions == ["no-op"] or
  ($phase == "adopt" and .value.actions == ["create"] and
    (.key == "project_id" or .key == "services") and .value.after == $original.outputs[.key]))

# The independent identity snapshot is supplied privately by the operator.
# The original role URI is read from a protected file, never a CLI argument.
def resource($address):
  [.resource_changes[] | select(.address == $address)] | if length == 1 then .[0] else error("Unexpected resource set") end;

def existing($label; $id):
  resource($label) as $r |
  $r.change.actions == ["no-op"] and $r.change.after.id == $id and
  $r.change.after.database == $db.database and $r.change.after.organization == $db.organization and
  (($r.change.importing.id | fromjson) ==
    ({organization:$db.organization, database:$db.database, id:$id} +
     (if $label == "planetscale_postgres_branch_role.app" then {branch:"main"} else {} end)));

def transfer($label; $id):
  resource($label) as $r |
  $r.change.before.id == $id and $r.change.before.database == $db.database and
  $r.change.before.organization == $db.organization and
  $r.change.actions == ["forget"] and $r.change.after == null;

.format_version == "1.2" and .errored == false and
($db.branch_id != $db.role_id) and
all([$db.organization, $db.database, $db.branch_id, $db.role_id, $url][]; type == "string" and length > 0) and
all(.checks[]?; .status == "pass") and
all(.output_changes[]?; .actions == ["no-op"]) and
all(.resource_changes[]; .mode == "managed" and .previous_address == null) and
if $phase == "adopt" then
  (.resource_changes | length) == 3 and (.resource_drift // [] | length) == 0 and
  existing("planetscale_postgres_branch.main"; $db.branch_id) and
  existing("planetscale_postgres_branch_role.app"; $db.role_id) and
  (resource("planetscale_postgres_branch.main").change.after |
    .name == "main" and .region == "us-east" and .cluster_size == "PS_5_AWS_ARM" and
    (.major_version == null or .major_version == "18")) and
  (resource("planetscale_postgres_branch_role.app").change.after |
    .branch == "main" and .name == "app" and .inherited_roles == ["postgres"]) and
  (resource("github_actions_secret.connection").change |
    .actions == ["create"] and .before == null and .importing == null and
    .after.repository == $repo and .after.secret_name == "PROJECT_DATABASE_URL" and .after.value == $url)
elif $phase == "release" then
  transfer("planetscale_postgres_branch.this[0]"; $db.branch_id) and
  transfer("planetscale_postgres_branch_role.app[0]"; $db.role_id) and
  .output_changes.database_url.before == $url and .output_changes.database_url.after == $url and
  ([.resource_changes[] | select(.change.actions == ["forget"])] | length) == 2 and
  all(.resource_changes[];
    .change.importing == null and (.change.actions == ["no-op"] or .change.actions == ["forget"])) and
  all(.resource_drift[]?; .change.actions == ["update"] and
    (.type == "railway_service" or .type == "graphql_mutation"))
else false end

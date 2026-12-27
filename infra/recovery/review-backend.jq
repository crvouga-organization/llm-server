def bucket: "crvouga-organization-llm-server-tofu-state";
def row($address): .resource_changes[] | select(.address == $address);
def actions($address): row($address).change.actions;
def exact($expected):
  ([.resource_changes[].address] | sort) == ($expected | sort) and
  all(.resource_changes[];
    .mode == "managed" and .previous_address == null and
    (.change.importing == null or ($phase == "import" and .address == "cloudflare_r2_bucket.state")));
def credential($address; $name):
  row($address) |
  .change.actions == ["create"] and .change.before == null and
  .change.after.secret_name == $name and .change.after.repository == "llm-server";
def scoped:
  row("cloudflare_account_token.state").change as $token |
  $token.actions == ["create"] and $token.before == null and
  $token.after.account_id == $account and $token.after.name == (bucket + "-backend") and
  ($token.after.policies | length == 1) and
  ($token.after.policies[0] |
    .effect == "allow" and (.permission_groups | map(.id)) == [$permission] and
    (.resources | fromjson) == {("com.cloudflare.edge.r2.bucket." + $account + "_default_" + bucket):"*"});
.errored == false and (.resource_drift // []) == [] and
.variables.account_id.value == $account and
($account | test("^[0-9a-f]{32}$")) and
(row("cloudflare_r2_bucket.state").change |
  .actions == ["no-op"] and .before == .after and
  .after.name == bucket and .after.account_id == $account and .after.jurisdiction == "default") and
(if $phase == "import" then
   exact(["cloudflare_r2_bucket.state"]) and
   row("cloudflare_r2_bucket.state").change.importing.id == ($account + "/" + bucket + "/default") and
   any(.checks[]; .address.to_display == "var.account_id" and .status == "pass") and
   all(.checks[]; .status == "pass" or (.status == "unknown" and
     (.address.to_display | IN("var.project_key","var.operator_key","cloudflare_account_token.state",
                              "data.cloudflare_account_api_token_permission_groups_list.objects")) and
     ((.instances // []) | length == 0)))
 elif $phase == "access" then
   exact(["cloudflare_r2_bucket.state", "cloudflare_account_token.state",
          "github_actions_secret.project", "github_actions_secret.access", "github_actions_secret.secret"]) and
   credential("github_actions_secret.project"; "PROJECT_STATE_PASSPHRASE") and
   (.variables.project_key.value | test("^[a-f0-9]{96}$")) and
   row("github_actions_secret.project").change.after.value == .variables.project_key.value and
   ($permission | test("^[0-9a-f]{32}$")) and scoped and
   credential("github_actions_secret.access"; "PROJECT_STATE_ACCESS_KEY_ID") and
   credential("github_actions_secret.secret"; "PROJECT_STATE_SECRET_ACCESS_KEY") and
   all(.checks[]; .status == "pass" or
     (.status == "unknown" and .address.to_display == "cloudflare_account_token.state"))
 else false end)

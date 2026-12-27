# Require a fresh addition. The independent input and the plan stay in memory.
.variables.credential.value as $input |
.errored == false and (.resource_drift // []) == [] and
(.output_changes // {}) == {} and all(.checks[]; .status == "pass") and
($input == (env.TF_VAR_credential | fromjson)) and
($input.token | type == "string" and length > 0) and
(.resource_changes | length) == 1 and
(.resource_changes[0] |
 .address == "github_actions_secret.release" and .mode == "managed" and
 .type == "github_actions_secret" and .previous_address == null and
 .change.importing == null and .change.before == null and
 .change.actions == ["create"] and .change.after.repository == "llm-server" and
 .change.after.secret_name == "RAILWAY_RELEASE" and .change.after_sensitive.value == true and
 (.change.after.value | fromjson) == $input)

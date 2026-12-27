# This project already exists. Preserve the original Railway identities.
variable "existing" {
  type = object({
    project_id     = string
    environment_id = string
    service_id     = string
  })
  default = null
}

locals {
  adoption = var.existing == null ? {} : { llm-proxy = var.existing }
}

import {
  for_each = local.adoption
  to       = railway_project.this
  id       = each.value.project_id
}
import {
  for_each = local.adoption
  to       = module.internal_service[each.key].railway_service.this
  id       = each.value.service_id
}
import {
  for_each = local.adoption
  to       = module.internal_service[each.key].railway_variable_collection.this
  id       = "${each.value.service_id}:production:${join(":", sort(nonsensitive(keys(local.variables[each.key]))))}"
}

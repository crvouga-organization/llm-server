# Only the existing site and its release operations belong to this root.
variable "credential" {
  type = object({
    token           = string
    token_id        = string
    project_id      = string
    environment_id  = string
    service_id      = string
    domain_id       = string
    manifest_sha256 = string
  })
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.credential.token)) > 0 && alltrue([for key, id in var.credential : can(regex("^[0-9a-f-]{36}$", id)) if !contains(["token", "manifest_sha256"], key)])
    error_message = "Provide the verified project credential and all binding IDs."
  }
  validation {
    condition     = var.credential.manifest_sha256 == filesha256("${path.module}/../../hosting.json")
    error_message = "The manifest changed. Reconcile runtime settings with the operator before releasing."
  }
}

variable "image_tag" {
  type = string
  validation {
    condition     = can(regex("^[a-f0-9]{40}$", var.image_tag))
    error_message = "Release only a full Git revision."
  }
}
variable "image_owner" {
  type = string
  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9_-]*$", var.image_owner))
    error_message = "Use the existing Docker Hub namespace."
  }
}

locals {
  manifest = jsondecode(file("${path.module}/../../hosting.json"))
  service  = local.manifest.services.llm-proxy
  ids      = nonsensitive({ for key, value in var.credential : key => value if !contains(["token", "manifest_sha256"], key) })
  image    = "docker.io/${var.image_owner}/llm-server-llm-proxy:${var.image_tag}"
}

# Compare the credential to the independently recorded project, service and
# Railway domain. A project token can read only its own environment.
data "graphql_query" "binding" {
  query_variables = {
    sid = local.ids.service_id
    eid = local.ids.environment_id
  }
  query = <<-GRAPHQL
    query Scope($sid: String!, $eid: String!) {
      projectToken { id projectId environmentId }
      serviceInstance(serviceId: $sid, environmentId: $eid) {
        serviceId environmentId serviceName
        domains {
          customDomains {
            id domain projectId environmentId serviceId targetPort
            status { verified verificationDnsHost verificationToken dnsRecords { recordType requiredValue purpose } }
          }
        }
      }
    }
  GRAPHQL
}

locals {
  binding  = jsondecode(data.graphql_query.binding.query_response).data
  instance = local.binding.serviceInstance
  domain   = one(local.instance.domains.customDomains)
}

module "internal_service" {
  for_each       = { llm-proxy = local.service }
  source         = "./rollout"
  service_id     = local.ids.service_id
  environment_id = local.ids.environment_id
  image          = local.image
  region         = "us-west2"
  service = merge(each.value, {
    railway = merge(try(each.value.railway, {}), { health_check = try(each.value.health_check, true) })
  })
}

removed {
  from = railway_project.this
  lifecycle { destroy = false }
}

output "project_id" {
  value = local.ids.project_id
  precondition {
    condition = (
      length(local.manifest.services) == 1 &&
      can(local.service.build) && !can(local.service.image) &&
      !can(local.service.aliases) && !can(local.service.secrets) &&
      !can(local.service.hostname) && local.service.health_path == "/ready" && local.service.port == 8080 &&
      local.service.env.PORT == tostring(local.service.port) &&
      local.binding.projectToken.id == local.ids.token_id &&
      local.binding.projectToken.projectId == local.ids.project_id &&
      local.binding.projectToken.environmentId == local.ids.environment_id &&
      local.instance.serviceId == local.ids.service_id &&
      local.instance.environmentId == local.ids.environment_id &&
      local.instance.serviceName == "llm-proxy" &&
      local.domain.id == local.ids.domain_id &&
      local.domain.domain == "llm-proxy.chrisvouga.dev" &&
      local.domain.serviceId == local.ids.service_id &&
      local.domain.projectId == local.ids.project_id &&
      local.domain.environmentId == local.ids.environment_id &&
      local.domain.targetPort == local.service.port && local.domain.status.verified
    )
    error_message = "Manifest, project token, service identity or verified domain differs from the approved deployment."
  }
}

output "services" {
  value = { llm-proxy = {
    hostname    = null
    health_path = try(local.service.health_path, "/")
    image       = local.image
  } }
}

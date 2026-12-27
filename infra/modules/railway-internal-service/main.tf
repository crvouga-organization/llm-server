# A Railway service reachable only over the project's private network
# (<service id>.railway.internal): no custom domain and no DNS record.
# The scoped release owns deployment settings and image updates.
terraform {
  required_providers {
    railway = { source = "terraform-community-providers/railway", version = "= 0.6.2" }
  }
}

variable "project_id" { type = string }
variable "environment_id" { type = string }
variable "service" { type = any }
variable "image" { type = string }
variable "region" { type = string }
variable "variables" {
  type      = map(string)
  sensitive = true
}

resource "railway_service" "this" {
  name         = var.service.id
  project_id   = var.project_id
  source_image = var.image
  regions      = [{ region = var.region, num_replicas = try(var.service.railway.replicas, 1) }]
  volume       = try(var.service.railway.volume, null)
  lifecycle {
    # The scoped rollout owns the deployed image. Railway reads a
    # volume back as null, so an imported service would otherwise plan a
    # replacement; a volume is set only when the service is created.
    # Railway 0.6.2 ignores replica updates. As for identity services,
    # set regions on creation and let the settings mutation update them.
    ignore_changes  = [source_image, volume, regions]
    prevent_destroy = true
    precondition {
      condition     = try(var.service.railway.volume, null) == null || try(var.service.railway.replicas, 1) == 1
      error_message = "A volume-backed service must run exactly one replica."
    }
    precondition {
      condition     = try(var.service.hostname, null) == null && try(var.service.railway.registry, null) == null
      error_message = "An internal service has no hostname and pulls a public image."
    }
  }
}

resource "railway_variable_collection" "this" {
  service_id     = railway_service.this.id
  environment_id = var.environment_id
  variables      = [for name, value in var.variables : { name = name, value = value }]
}

output "id" { value = railway_service.this.id }
output "variable_names" { value = sort(nonsensitive(keys(var.variables))) }

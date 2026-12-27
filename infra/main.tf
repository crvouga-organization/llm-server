locals {
  services = var.manifest.services
  public   = { for name, service in local.services : name => service if try(service.hostname, null) != null }
  internal = { for name, service in local.services : name => service if try(service.hostname, null) == null }

  secret_refs = { for name, service in local.services : name => try(tomap(service.secrets), { for key in try(service.secrets, []) : key => key }) }

  database_enabled = var.database_name != ""
  storage_enabled  = var.bucket_name != ""

  database_url = local.database_enabled ? "postgres://${urlencode(planetscale_postgres_branch_role.app[0].username)}:${urlencode(planetscale_postgres_branch_role.app[0].password)}@${planetscale_postgres_branch_role.app[0].access_host_url}/${planetscale_postgres_branch_role.app[0].database_name}?sslmode=require" : null

  variables = { for name, service in local.services : name => merge(
    { for key, value in try(service.env, {}) : key => tostring(value) },
    { for env, key in local.secret_refs[name] : env => var.app_secrets[key] },
    local.database_enabled ? { DATABASE_URL = local.database_url } : {},
    local.storage_enabled ? merge(
      {
        S3_BUCKET            = var.bucket_name
        S3_ENDPOINT          = "https://${var.cloudflare_account_id}.r2.cloudflarestorage.com"
        S3_REGION            = "auto"
        S3_ACCESS_KEY_ID     = cloudflare_account_token.app[0].id
        S3_SECRET_ACCESS_KEY = sha256(cloudflare_account_token.app[0].value)
      },
      { for env, standard in var.storage_env : env => lookup({
        S3_BUCKET            = var.bucket_name
        S3_ENDPOINT          = "https://${var.cloudflare_account_id}.r2.cloudflarestorage.com"
        S3_REGION            = "auto"
        S3_ACCESS_KEY_ID     = cloudflare_account_token.app[0].id
        S3_SECRET_ACCESS_KEY = sha256(cloudflare_account_token.app[0].value)
      }, standard) }
    ) : {},
    var.otel != null && try(service.observability, true) ? {
      OTEL_SERVICE_NAME           = name
      OTEL_EXPORTER_OTLP_ENDPOINT = var.otel.endpoint
      OTEL_EXPORTER_OTLP_HEADERS  = var.otel.headers
      OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf"
      OTEL_RESOURCE_ATTRIBUTES    = var.otel.resource_attributes
    } : {}
  ) }

  images = { for name, service in local.services : name =>
    try(service.image, "docker.io/${var.image_owner}/${var.image_prefix}-${name}:${var.image_tag}")
  }

  module_services = { for name, service in local.services : name => merge(service, {
    id          = name
    port        = tonumber(service.port)
    health_path = try(service.health_path, "/")
    railway     = merge(try(service.railway, {}), { health_check = try(service.health_check, true) })
  }) }

  aliases = merge([for name, service in local.public : {
    for alias in try(service.aliases, []) : alias.hostname => merge(alias, { service = name })
  }]...)

  alias_zones = merge(var.zones, { for name, zone in data.cloudflare_zone.alias : name => zone.id })
}

resource "railway_project" "this" {
  name = var.project_name
  lifecycle { prevent_destroy = true }
}

resource "planetscale_postgres_branch" "this" {
  count         = local.database_enabled ? 1 : 0
  organization  = var.postgres_organization
  database      = var.database_name
  name          = "main"
  region        = var.postgres_region
  cluster_size  = var.postgres_cluster_size
  major_version = 18
  lifecycle { prevent_destroy = true }
}

resource "planetscale_postgres_branch_role" "app" {
  count           = local.database_enabled ? 1 : 0
  organization    = var.postgres_organization
  database        = var.database_name
  branch          = planetscale_postgres_branch.this[0].name
  name            = "app"
  inherited_roles = ["postgres"]
  lifecycle {
    prevent_destroy = true
    postcondition {
      condition     = !strcontains(self.access_host_url, "://") && !strcontains(self.access_host_url, "/")
      error_message = "PlanetScale access_host_url must be a host so the connection URI can be assembled."
    }
  }
}

resource "cloudflare_r2_bucket" "app" {
  count      = local.storage_enabled ? 1 : 0
  account_id = var.cloudflare_account_id
  name       = var.bucket_name
  lifecycle { prevent_destroy = true }
}

data "cloudflare_api_token_permission_groups_list" "r2" {
  count = local.storage_enabled ? 1 : 0
  name  = "Workers R2 Storage Bucket Item Write"
}

resource "cloudflare_account_token" "app" {
  count      = local.storage_enabled ? 1 : 0
  account_id = var.cloudflare_account_id
  name       = "${var.project_name}-object-store"
  policies = [{
    effect            = "allow"
    permission_groups = [{ id = one(data.cloudflare_api_token_permission_groups_list.r2[0].result).id }]
    resources         = jsonencode({ "com.cloudflare.edge.r2.bucket.${var.cloudflare_account_id}_default_${cloudflare_r2_bucket.app[0].name}" = "*" })
  }]
}

module "service" {
  for_each       = local.public
  source         = "./modules/railway-service"
  project_id     = railway_project.this.id
  environment_id = railway_project.this.default_environment.id
  zone_id        = var.zones[var.primary_zone]
  region         = var.region
  service        = local.module_services[each.key]
  image          = local.images[each.key]
  variables      = local.variables[each.key]
}

module "internal_service" {
  for_each       = local.internal
  source         = "./modules/railway-internal-service"
  project_id     = railway_project.this.id
  environment_id = railway_project.this.default_environment.id
  region         = var.region
  service        = local.module_services[each.key]
  image          = local.images[each.key]
  variables      = local.variables[each.key]
}

data "cloudflare_zone" "alias" {
  for_each = toset([for alias in local.aliases : alias.zone if !contains(keys(var.zones), alias.zone)])
  filter   = { name = each.key }
}

resource "railway_custom_domain" "alias" {
  for_each       = local.aliases
  domain         = each.key
  environment_id = railway_project.this.default_environment.id
  service_id     = module.service[each.value.service].id
  target_port    = local.module_services[each.value.service].port
}

resource "cloudflare_dns_record" "alias" {
  for_each = local.aliases
  zone_id  = local.alias_zones[each.value.zone]
  name     = each.key
  type     = "CNAME"
  content  = railway_custom_domain.alias[each.key].dns_record_value
  ttl      = 1
  proxied  = try(each.value.proxied, false)
}

resource "cloudflare_dns_record" "alias_verification" {
  for_each = local.aliases
  zone_id  = local.alias_zones[each.value.zone]
  name     = railway_custom_domain.alias[each.key].verification_host_label
  type     = "TXT"
  content  = railway_custom_domain.alias[each.key].verification_record_value
  ttl      = 1
}

output "project_id" { value = railway_project.this.id }
output "services" {
  value = { for name, service in local.module_services : name => {
    hostname    = try(service.hostname, null)
    health_path = service.health_path
    image       = local.images[name]
  } }
}
output "database_url" {
  value     = local.database_url
  sensitive = true
}
output "bucket_name" {
  value = local.storage_enabled ? cloudflare_r2_bucket.app[0].name : null
}

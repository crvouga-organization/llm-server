variable "repository" {
  type        = string
  description = "owner/name of this repository."
  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.repository))
    error_message = "Use owner/name."
  }
}

variable "image_tag" {
  type        = string
  description = "Revision of every image this run built from the repository."
}

variable "manifest" {
  type        = any
  description = "This repository's hosting.json (hosting.schema.json)."
  validation {
    condition = alltrue([for name, service in try(var.manifest.services, {}) :
      can(regex("^[a-z][a-z0-9-]{0,62}$", name)) &&
      (try(service.image, null) == null) != (try(service.build, null) == null) &&
      can(tonumber(service.port))
    ])
    error_message = "Each service needs a lowercase name, exactly one of build or image, and a port."
  }
  validation {
    condition     = length(try(var.manifest.services, {})) > 0
    error_message = "Declare at least one service."
  }
  validation {
    condition = (
      length(setsubtract(keys(var.manifest), keys(jsondecode(file("${path.module}/../hosting.schema.json")).properties))) == 0 &&
      alltrue([for service in values(try(var.manifest.services, {})) :
        length(setsubtract(keys(service), keys(jsondecode(file("${path.module}/../hosting.schema.json"))["$defs"].service.properties))) == 0
      ])
    )
    error_message = "hosting.json has a field hosting.schema.json does not define."
  }
}

# Secrets declared in hosting.json, supplied by the deploy workflow from
# this repository's own GitHub secrets. Names are the document keys; the
# manifest maps environment variables to them.
variable "app_secrets" {
  type      = map(string)
  sensitive = true
  default   = {}
}

variable "railway_token" {
  type      = string
  sensitive = true
}
variable "cloudflare_api_token" {
  type      = string
  sensitive = true
  default   = null
  validation {
    condition = var.cloudflare_api_token != null ? length(trimspace(var.cloudflare_api_token)) > 0 : (
      var.bucket_name == "" &&
      alltrue([for s in try(var.manifest.services, {}) : try(s.hostname, null) == null && length(try(s.aliases, [])) == 0])
    )
    error_message = "Tokenless releases must leave DNS and storage administration to the operator."
  }
}
variable "cloudflare_account_id" {
  type        = string
  description = "Cloudflare account id owning the DNS zones in var.zones."
}
variable "planetscale_service_token_id" {
  type      = string
  sensitive = true
}
variable "planetscale_service_token" {
  type      = string
  sensitive = true
}

variable "project_name" {
  type        = string
  description = "Railway project name for this repository."
}
variable "region" {
  type        = string
  default     = "us-west2"
  description = "Railway region."
}
variable "image_owner" {
  type        = string
  description = "Docker Hub namespace used in image names (the Docker Hub username)."
}
variable "image_prefix" {
  type        = string
  description = "Docker Hub prefix: images are docker.io/<namespace>/<prefix>-<service>:<tag>."
}

variable "zones" {
  type        = map(string)
  description = "DNS zones this repository manages hostnames in: zone name => Cloudflare zone id."
  default     = {}
}
variable "primary_zone" {
  type        = string
  default     = ""
  description = "Zone (key of var.zones) for services' hostnames. Empty: no public hostnames."
}

variable "postgres_organization" {
  type        = string
  description = "PlanetScale organization for this repository's database."
}
variable "postgres_region" {
  type    = string
  default = "us-east"
}
variable "postgres_cluster_size" {
  type        = string
  default     = "PS_5_AWS_ARM"
  description = "PlanetScale Postgres branch cluster size."
}
variable "database_name" {
  type        = string
  default     = ""
  description = "PlanetScale database name. Empty: this repository uses no database."
}

variable "bucket_name" {
  type        = string
  default     = ""
  description = "R2 bucket name. Empty: this repository uses no object storage."
}

variable "storage_env" {
  type        = map(string)
  default     = {}
  description = "Rename the injected S3_* values: environment variable => one of S3_BUCKET, S3_ENDPOINT, S3_REGION, S3_ACCESS_KEY_ID, S3_SECRET_ACCESS_KEY."
}

variable "otel" {
  type = object({
    endpoint            = string
    headers             = string
    resource_attributes = string
  })
  default     = null
  description = "Observability ingest for this repository (its own stack/credential). Null: no OTEL injection."
}

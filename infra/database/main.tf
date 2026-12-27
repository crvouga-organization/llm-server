# Private operator state. Never initialize this root in a release job.
terraform {
  required_version = "~> 1.13.0"
  required_providers {
    github      = { source = "integrations/github", version = "= 6.13.0" }
    planetscale = { source = "planetscale/planetscale", version = "= 1.12.0" }
  }
  backend "local" {}
  encryption {
    key_provider "pbkdf2" "database" { passphrase = var.database_key }
    method "aes_gcm" "database" { keys = key_provider.pbkdf2.database }
    state {
      method   = method.aes_gcm.database
      enforced = true
    }
    plan {
      method   = method.aes_gcm.database
      enforced = true
    }
  }
}

provider "github" { owner = "crvouga-organization" }
provider "planetscale" {}

variable "database_key" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.database_key)) >= 32
    error_message = "Use an independent database state key."
  }
}

variable "identity" {
  type = object({
    organization = string
    database     = string
    branch_id    = string
    role_id      = string
  })
  nullable = false
  validation {
    condition     = alltrue([for v in values(var.identity) : length(trimspace(v)) > 0]) && var.identity.branch_id != var.identity.role_id
    error_message = "Provide the verified organization, database and two distinct live IDs."
  }
}

# Import cannot retrieve the existing password. Obtain it from the verified
# pre-transfer backup and compare the full connection before applying.
variable "role_password" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(var.role_password) > 0 && var.role_password != var.database_key
    error_message = "Use the original role credential, separate from the state key."
  }
}

import {
  to = planetscale_postgres_branch.main
  id = jsonencode({
    organization = var.identity.organization
    database     = var.identity.database
    id           = var.identity.branch_id
  })
}

resource "planetscale_postgres_branch" "main" {
  organization = var.identity.organization
  database     = var.identity.database
  name         = "main"
  region       = "us-east"
  cluster_size = "PS_5_AWS_ARM"
  # Import omits the create-only major_version. Declaring it on the
  # imported branch forces replacement. Verify the live server separately.
  lifecycle {
    prevent_destroy = true
    postcondition {
      condition     = self.id == var.identity.branch_id && (self.major_version == null || self.major_version == "18")
      error_message = "The branch ID must match the existing deployment."
    }
  }
}

import {
  to = planetscale_postgres_branch_role.app
  id = jsonencode({
    organization = var.identity.organization
    database     = var.identity.database
    branch       = "main"
    id           = var.identity.role_id
  })
}

resource "planetscale_postgres_branch_role" "app" {
  organization    = var.identity.organization
  database        = var.identity.database
  branch          = planetscale_postgres_branch.main.name
  name            = "app"
  inherited_roles = ["postgres"]
  lifecycle {
    prevent_destroy = true
    postcondition {
      condition     = self.id == var.identity.role_id && can(regex("^[a-z0-9.-]+[.]psdb[.]cloud$", self.access_host_url))
      error_message = "The role and direct PlanetScale hostname must match the deployed database."
    }
  }
}

locals {
  role = planetscale_postgres_branch_role.app
  url  = "postgres://${urlencode(local.role.username)}:${urlencode(var.role_password)}@${local.role.access_host_url}/${local.role.database_name}?sslmode=require"
}

resource "github_actions_secret" "connection" {
  repository  = "llm-server"
  secret_name = "PROJECT_DATABASE_URL"
  value       = local.url
  lifecycle { prevent_destroy = true }
}

mock_provider "railway" {
  mock_resource "railway_project" {
    defaults = {
      id                  = "12345678-1234-4234-8234-123456789012"
      default_environment = { id = "12345678-1234-4234-8234-123456789013", name = "production" }
    }
  }
  mock_resource "railway_service" {
    defaults = { id = "12345678-1234-4234-8234-123456789014" }
  }
  mock_resource "railway_custom_domain" {
    defaults = {
      dns_record_value          = "service.up.railway.app"
      verification_host_label   = "_railway-verify.app.example.com"
      verification_record_value = "verification-value"
    }
  }
}
mock_provider "graphql" {}
mock_provider "cloudflare" {
  mock_data "cloudflare_zone" {
    defaults = { id = "zone-other" }
  }
  mock_data "cloudflare_api_token_permission_groups_list" {
    defaults = { result = [{ id = "group-id", name = "Workers R2 Storage Bucket Item Write", scopes = [] }] }
  }
}
mock_provider "planetscale" {}

variables {
  database_url          = "postgres://app.abc:pw@db.example.psdb.cloud/appdb?sslmode=require"
  state_passphrase      = "test-only-passphrase-of-at-least-32-characters"
  repository            = "owner/app"
  image_tag             = "revision"
  railway_token         = "railway-token"
  cloudflare_api_token  = "cloudflare-token"
  cloudflare_account_id = "account"
  project_name          = "app"
  image_owner           = "owner"
  image_prefix          = "app"
  bucket_name           = "app-bucket"
  zones                 = { "example.com" = "zone-primary" }
  primary_zone          = "example.com"
  app_secrets           = { SESSION_SECRET = "session" }
  manifest = {
    services = {
      web = {
        build       = { dockerfile = "./Dockerfile", context = "." }
        hostname    = "web.example.com"
        aliases     = [{ hostname = "www.example.app", zone = "example.app", proxied = true }]
        port        = 8080
        health_path = "/health"
        railway     = { sleep = false }
        env         = { PORT = 8080, MODE = "production" }
        secrets     = ["SESSION_SECRET"]
      }
      sidecar = {
        image = "ghcr.io/vendor/sidecar:1.0.0"
        port  = 4848
      }
    }
  }
}

run "hosts_the_manifest_with_own_resources" {
  command = plan
  assert {
    condition     = module.service["web"].id != null && length(module.service) == 1 && length(module.internal_service) == 1
    error_message = "Services with a hostname are public; the others are internal."
  }
  assert {
    condition     = local.images["web"] == "docker.io/owner/app-web:revision" && local.images["sidecar"] == "ghcr.io/vendor/sidecar:1.0.0"
    error_message = "Built services use this repository's registry and run revision; others keep their image."
  }
  assert {
    condition     = nonsensitive(local.variables["web"]).DATABASE_URL == "postgres://app.abc:pw@db.example.psdb.cloud/appdb?sslmode=require"
    error_message = "DATABASE_URL comes from this repository's own PlanetScale branch."
  }
  assert {
    condition     = nonsensitive(local.variables["web"]).S3_BUCKET == "app-bucket" && nonsensitive(local.variables["web"]).SESSION_SECRET == "session"
    error_message = "Variables combine env, this repository's secrets and its own storage/database."
  }
  assert {
    condition     = !contains(keys(nonsensitive(local.variables["web"])), "OTEL_EXPORTER_OTLP_ENDPOINT")
    error_message = "No OTEL injection when otel is null."
  }
  assert {
    condition     = cloudflare_dns_record.alias["www.example.app"].zone_id == "zone-other" && cloudflare_dns_record.alias["www.example.app"].proxied
    error_message = "Aliases resolve existing application-owned zones."
  }
  assert {
    condition     = length(cloudflare_r2_bucket.app) == 1
    error_message = "Only the declared bucket is part of storage administration."
  }
}

run "rejects_ambiguous_services" {
  command = plan
  variables {
    manifest = { services = { web = { image = "x", build = { dockerfile = "Dockerfile" }, port = 80 } } }
  }
  expect_failures = [var.manifest]
}

run "rejects_unknown_fields" {
  command = plan
  variables {
    manifest = { services = { web = { image = "x", port = 80, platform = ["DATABASE_URL"] } } }
  }
  expect_failures = [var.manifest]
}

run "release_proxy_without_dns_credentials" {
  command = plan
  variables {
    cloudflare_api_token = null
    primary_zone         = ""
    zones                = {}
    manifest             = jsondecode(file("../hosting.json"))
    bucket_name          = ""
  }
  assert {
    condition     = length(module.service) == 0 && length(module.internal_service) == 1 && length(local.aliases) == 0
    error_message = "Proxy releases must leave public routing with its operator root."
  }
  assert {
    condition     = local.module_services["llm-proxy"].health_path == "/ready" && local.module_services["llm-proxy"].railway.health_check
    error_message = "The staged proxy must reach the restored configuration and upstream models before deployment succeeds."
  }
  assert {
    condition     = nonsensitive(local.variables["llm-proxy"]).DATABASE_URL == "postgres://app.abc:pw@db.example.psdb.cloud/appdb?sslmode=require"
    error_message = "The proxy must receive the dedicated database role."
  }
}


run "rejects_dns_in_tokenless_release" {
  command = plan
  variables {
    cloudflare_api_token = null
    bucket_name          = ""
  }
  expect_failures = [var.cloudflare_api_token]
}

run "rejects_storage_in_tokenless_release" {
  command = plan
  variables {
    cloudflare_api_token = null
    manifest             = jsondecode(file("../hosting.json"))
  }
  expect_failures = [var.cloudflare_api_token]
}

run "rejects_blank_api_token" {
  command = plan
  variables {
    cloudflare_api_token = " "
  }
  expect_failures = [var.cloudflare_api_token]
}

run "rejects_missing_database" {
  command = plan
  variables { database_url = "" }
  expect_failures = [var.database_url]
}

run "rejects_plain_database_connection" {
  command = plan
  variables { database_url = "postgres://app:pw@db.example.psdb.cloud/appdb" }
  expect_failures = [var.database_url]
}

run "rejects_unrelated_database_host" {
  command = plan
  variables { database_url = "postgres://app:pw@other.example.com/appdb?sslmode=require" }
  expect_failures = [var.database_url]
}

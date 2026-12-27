# This repository's own hosting, planned from its own hosting.json.
# Everything here is owned by this repository: its Railway project, its
# PlanetScale database, its R2 bucket, its state. Nothing is read from,
# written to, or delegated to any other repository or shared service.
terraform {
  required_version = "~> 1.13.0"
  required_providers {
    railway     = { source = "terraform-community-providers/railway", version = "= 0.6.2" }
    graphql     = { source = "sullivtr/graphql", version = "= 2.6.2" }
    cloudflare  = { source = "cloudflare/cloudflare", version = "= 5.26.0" }
    planetscale = { source = "planetscale/planetscale", version = "= 1.12.0" }
  }
  backend "s3" {}
  encryption {
    key_provider "pbkdf2" "state" { passphrase = var.state_passphrase }
    method "aes_gcm" "state" { keys = key_provider.pbkdf2.state }
    state {
      method   = method.aes_gcm.state
      enforced = true
    }
    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "railway" { token = var.railway_token }
provider "graphql" {
  url     = "https://backboard.railway.app/graphql/v2"
  headers = { Authorization = "Bearer ${var.railway_token}" }
}
provider "cloudflare" { api_token = var.cloudflare_api_token }
provider "planetscale" {
  service_token_id = var.planetscale_service_token_id
  service_token    = var.planetscale_service_token
}

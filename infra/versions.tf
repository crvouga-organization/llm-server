# Operator-only service administration. The release uses the existing project bucket.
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
  backend "local" {}
}

provider "railway" { token = var.railway_token }
provider "graphql" {
  url     = "https://backboard.railway.app/graphql/v2"
  headers = { Authorization = "Bearer ${var.railway_token}" }
}
provider "cloudflare" { api_token = var.cloudflare_api_token }
# Required for a one-time operator transfer. Routine releases supply no API token.
provider "planetscale" {}

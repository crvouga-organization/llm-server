mock_provider "railway" {
  mock_resource "railway_service" {
    defaults = { id = "12345678-1234-4234-8234-123456789014" }
  }
}

variables {
  project_id     = "12345678-1234-4234-8234-123456789012"
  environment_id = "12345678-1234-4234-8234-123456789013"
  region         = "us-east4"
  image          = "ghcr.io/example/sidecar:1.2.3"
  variables      = { PORT = "4848", UPSTREAM_DB = "test-credential" }
  service = {
    id          = "sidecar"
    internal    = true
    port        = 4848
    health_path = "/keepalive"
    railway = {
      sleep                  = false
      replicas               = 1
      volume                 = { name = "sidecar-data", mount_path = "/data" }
      health_timeout_seconds = 600
    }
  }
}

run "private_service" {
  command = plan
  assert {
    condition     = railway_service.this.source_image == "ghcr.io/example/sidecar:1.2.3" && railway_service.this.volume.mount_path == "/data"
    error_message = "The image and the volume must be owned by OpenTofu."
  }
}

run "same_variables_as_public_services" {
  command = plan
  assert {
    condition = (
      railway_service.this.name == "sidecar" &&
      railway_variable_collection.this.service_id == railway_service.this.id &&
      railway_variable_collection.this.environment_id == var.environment_id &&
      regex("(?s)resource \"railway_variable_collection\" .*?\\n\\}", file("./main.tf")) ==
      regex("(?s)resource \"railway_variable_collection\" .*?\\n\\}", file("../railway-service/main.tf"))
    )
    error_message = "The operator must preserve the same variable bindings on both service types."
  }
}

run "rejects_hostname" {
  command = plan
  variables {
    service = {
      id       = "sidecar"
      internal = true
      hostname = "sidecar.example.com"
      port     = 4848
    }
  }
  expect_failures = [railway_service.this]
}

run "volume_rejects_multiple_writers" {
  command = plan
  variables {
    service = {
      id       = "sidecar"
      internal = true
      port     = 4848
      railway = {
        replicas = 2
        volume   = { name = "sidecar-data", mount_path = "/data" }
      }
    }
  }
  expect_failures = [railway_service.this]
}

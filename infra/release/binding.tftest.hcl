# Exercise the actual binding check after the mock read completes.
mock_provider "railway" {}
mock_provider "graphql" {
  mock_data "graphql_query" {
    defaults = {
      query_response = <<-JSON
        {
          "data": {
            "projectToken": {
              "id": "12345678-1234-4234-8234-123456789011",
              "projectId": "12345678-1234-4234-8234-123456789012",
              "environmentId": "12345678-1234-4234-8234-123456789013"
            },
            "serviceInstance": {
              "serviceId": "12345678-1234-4234-8234-123456789014",
              "environmentId": "12345678-1234-4234-8234-123456789013",
              "serviceName": "llm-proxy",
              "domains": {
                "customDomains": [
                  {
                    "id": "12345678-1234-4234-8234-123456789015",
                    "domain": "llm-proxy.chrisvouga.dev",
                    "projectId": "12345678-1234-4234-8234-123456789012",
                    "environmentId": "12345678-1234-4234-8234-123456789013",
                    "serviceId": "12345678-1234-4234-8234-123456789014",
                    "targetPort": 8080,
                    "status": {
                      "verified": true
                    }
                  }
                ]
              }
            }
          }
        }
      JSON
    }
  }
}

variables {
  image_owner      = "example"
  image_tag        = "0123456789abcdef0123456789abcdef01234567"
  state_passphrase = "fixture-only-project-passphrase-for-tests"
  credential = {
    token           = "fixture"
    token_id        = "12345678-1234-4234-8234-123456789011"
    project_id      = "12345678-1234-4234-8234-123456789012"
    environment_id  = "12345678-1234-4234-8234-123456789013"
    service_id      = "12345678-1234-4234-8234-123456789014"
    domain_id       = "12345678-1234-4234-8234-123456789015"
    manifest_sha256 = filesha256("../../hosting.json")
  }
}

run "approved_manifest" {
  command = plan
  assert {
    condition     = output.project_id == "12345678-1234-4234-8234-123456789012"
    error_message = "The approved binding must authorize this manifest."
  }
}

run "different_manifest" {
  command = plan
  variables {
    credential = {
      token           = "fixture"
      token_id        = "12345678-1234-4234-8234-123456789011"
      project_id      = "12345678-1234-4234-8234-123456789012"
      environment_id  = "12345678-1234-4234-8234-123456789013"
      service_id      = "12345678-1234-4234-8234-123456789014"
      domain_id       = "12345678-1234-4234-8234-123456789015"
      manifest_sha256 = "0000000000000000000000000000000000000000000000000000000000000000"
    }
  }
  expect_failures = [var.credential]
}

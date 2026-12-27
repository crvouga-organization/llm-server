variable "state_passphrase" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.state_passphrase)) >= 32
    error_message = "Use at least 32 characters."
  }
}

variable "previous_state_passphrase" {
  type      = string
  sensitive = true
  nullable  = false
  validation {
    condition     = length(trimspace(var.previous_state_passphrase)) >= 32 && var.previous_state_passphrase != var.state_passphrase
    error_message = "The migration needs the previous key and a different new key."
  }
}

terraform {
  encryption {
    key_provider "pbkdf2" "project" { passphrase = var.state_passphrase }
    method "aes_gcm" "project" { keys = key_provider.pbkdf2.project }
    # Read the previous encrypted state during the transition. All writes,
    # including saved plans, use the independently backed-up project key.
    key_provider "pbkdf2" "state" { passphrase = var.previous_state_passphrase }
    method "aes_gcm" "state" { keys = key_provider.pbkdf2.state }
    state {
      method   = method.aes_gcm.project
      enforced = true
      fallback { method = method.aes_gcm.state }
    }
    plan {
      method   = method.aes_gcm.project
      enforced = true
    }
  }
}

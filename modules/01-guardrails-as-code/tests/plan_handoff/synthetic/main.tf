# Synthetic plan source. Built-in provider only: no Azure, no credentials, no real IDs.
# Every "CANARY" string must be in the raw plan and must never reach the log.
variable "revision" {
  type    = string
  default = "one"
}

variable "fail" {
  type    = bool
  default = false
}

variable "secret" {
  type      = string
  sensitive = true
  default   = "CANARY-sensitive"
}

resource "terraform_data" "plain" {
  input = "CANARY-plain-${var.revision}"

  lifecycle {
    precondition {
      condition     = !var.fail
      error_message = "CANARY-diagnostic"
    }
  }
}

resource "terraform_data" "sensitive" {
  input = var.secret
}

resource "terraform_data" "keyed" {
  for_each = toset(["/subscriptions/CANARY-key"])
  input    = each.value
}

output "id" {
  value = "CANARY-output-${var.revision}"
}

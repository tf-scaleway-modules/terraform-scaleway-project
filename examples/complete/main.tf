# Complete: a project and the budget of the organization with two alerts and
# two notification targets. A Scaleway budget covers the WHOLE organization:
# keep this budget in one module call per organization. Recipients here are
# reserved example.com addresses and a webhook on a host without DNS record, so
# nothing is delivered; the budget is disabled so no alert can fire. Use team
# aliases and a real webhook in production, and set enabled = true.

variable "name" {
  description = "Name of the project."
  type        = string
  default     = "tfmod-project-it-example"
}

variable "with_budget" {
  description = "Creates the organization budget, its alerts and notifications. Scaleway allows ONE budget per organization (budget_single_per_organization): set false in an organization that already has one."
  type        = bool
  default     = true
}

variable "webhook_url" {
  description = "Webhook URL of the budget notification (sensitive, stored in state)."
  type        = string
  default     = "https://hooks.tfmod-it.leminnov.net/budget"
  sensitive   = true
}

module "project" {
  source = "../../"

  name        = var.name
  description = "Complete example of the project module"

  budget = var.with_budget ? {
    consumption_limit = 1
    enabled           = false
    alerts = {
      warn     = { threshold = 80 }
      critical = { threshold = 100 }
    }
  } : null

  budget_notifications = {
    for k, n in {
      finops = {
        alert           = "warn"
        email_addresses = ["finops@example.com"]
        webhook_urls    = []
      }
      ops = {
        alert           = "critical"
        email_addresses = []
        webhook_urls    = [var.webhook_url]
      }
    } : k => n if var.with_budget
  }
}

# Grant a team access to this project only, with the scaleway-iam module:
#
# module "iam" {
#   source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-iam.git?ref=vX.Y.Z"
#   ...
#   policies = {
#     team = {
#       name      = "team-a-project-manager"
#       group_key = "team"
#       rules     = [{ permission_set_names = ["ProjectManager"], project_ids = [module.project.project_id] }]
#     }
#   }
# }

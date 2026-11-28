# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                                    PROJECT                                   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

variable "name" {
  description = "Name of the Scaleway project. Must start with a letter, contain only letters, numbers and hyphens, and be 1 to 63 characters long. `default` is refused: this module never manages the default project of an organization. Renaming updates the project in place."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{0,62}$", var.name))
    error_message = "name must start with a letter, contain only letters, numbers and hyphens, and be 1 to 63 characters long."
  }

  validation {
    condition     = lower(var.name) != "default"
    error_message = "name must not be \"default\": this module does not manage the default project of an organization."
  }
}

variable "description" {
  description = "Description of the project, at most 255 characters."
  type        = string
  default     = ""

  validation {
    condition     = length(var.description) <= 255
    error_message = "description must be at most 255 characters long."
  }
}

variable "organization_id" {
  description = "Scaleway Organization ID (UUID) of the project. `null` uses the organization of the provider configuration, and the organization actually used is exposed by the `organization_id` output. WARNING: changing it REPLACES the project (it is deleted if empty, the destroy fails otherwise). With a `budget`, it must be the organization of the provider's default project (see `budget`)."
  type        = string
  default     = null

  validation {
    condition     = var.organization_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.organization_id))
    error_message = "organization_id must be a UUID or null."
  }
}

# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                                    BUDGET                                    ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

variable "budget" {
  description = <<-EOT
    Optional billing budget; `null` creates none. budget_single_per_organization: a Scaleway budget covers the WHOLE ORGANIZATION, not this project, and the API allows ONE budget per organization ("Budget limit of 1 per organization reached"): only one module instance may own it, and removing `budget` (or that instance) DELETES the organization budget, its alerts and its notifications. An organization that already has a budget cannot create this one (import it first). NOT exercised against the real API in v1.0.0 (unit-tested only). The provider reads alerts and notifications back through its default organization, so the provider must target the organization of the project: the module refuses (plan-time precondition) an `organization_id` that differs from the organization of the provider's default project, and the provider must have a default project and `SCW_DEFAULT_ORGANIZATION_ID` set to that organization.
    `consumption_limit` is a whole number of euros (1 to 1000000), `enabled` switches alerting on or off, `alerts` is a map keyed by a stable label whose `threshold` is an integer percentage of the limit (1 to 100, unique across alerts). Recipients go in `budget_notifications`.
  EOT
  type = object({
    consumption_limit = number
    enabled           = optional(bool, true)
    alerts = optional(map(object({
      threshold = number
    })), {})
  })
  default = null

  validation {
    condition     = var.budget == null || (var.budget.consumption_limit == floor(var.budget.consumption_limit) && var.budget.consumption_limit >= 1 && var.budget.consumption_limit <= 1000000)
    error_message = "budget.consumption_limit must be a whole number of euros from 1 to 1000000."
  }

  validation {
    condition = var.budget == null || alltrue([
      for a in values(var.budget.alerts) : a.threshold == floor(a.threshold) && a.threshold >= 1 && a.threshold <= 100
    ])
    error_message = "budget.alerts thresholds must be whole numbers from 1 to 100 (percent of the limit)."
  }

  validation {
    condition     = var.budget == null || length(distinct([for a in values(var.budget.alerts) : a.threshold])) == length(var.budget.alerts)
    error_message = "budget.alerts thresholds must be unique."
  }

  validation {
    condition     = var.budget == null || alltrue([for k in keys(var.budget.alerts) : k != ""])
    error_message = "budget.alerts keys must not be empty."
  }
}

variable "budget_notifications" {
  description = <<-EOT
    Notification targets of the budget alerts, keyed by a stable label: `alert` is a key of `budget.alerts`; `email_addresses`, `sms_phone_numbers` (E.164, for example +33612345678) and `webhook_urls` (`https://`) are sets, at least one non-empty per entry. Requires `budget`. SENSITIVE and stored in state: a webhook URL may carry a token and emails and phone numbers are personal data, and the provider has no write-only argument for them. Prefer team aliases and revocable webhooks.
  EOT
  type = map(object({
    alert             = string
    email_addresses   = optional(set(string), [])
    sms_phone_numbers = optional(set(string), [])
    webhook_urls      = optional(set(string), [])
  }))
  default   = {}
  sensitive = true

  validation {
    condition     = length(var.budget_notifications) == 0 || var.budget != null
    error_message = "budget_notifications requires budget."
  }

  validation {
    condition = var.budget == null || alltrue([
      for n in values(var.budget_notifications) : contains(keys(var.budget.alerts), n.alert)
    ])
    error_message = "Every budget_notifications entry must reference a key of budget.alerts in its alert attribute."
  }

  validation {
    condition = alltrue([
      for n in values(var.budget_notifications) : length(n.email_addresses) + length(n.sms_phone_numbers) + length(n.webhook_urls) > 0
    ])
    error_message = "Every budget_notifications entry needs at least one email address, phone number or webhook URL."
  }

  validation {
    condition = alltrue(flatten([
      for n in values(var.budget_notifications) : [for e in n.email_addresses : can(regex("^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", e))]
    ]))
    error_message = "email_addresses must be email addresses."
  }

  validation {
    condition = alltrue(flatten([
      for n in values(var.budget_notifications) : [for p in n.sms_phone_numbers : can(regex("^\\+[1-9][0-9]{6,14}$", p))]
    ]))
    error_message = "sms_phone_numbers must be in E.164 format, for example +33612345678."
  }

  validation {
    condition = alltrue(flatten([
      for n in values(var.budget_notifications) : [for u in n.webhook_urls : can(regex("^https://[^[:space:]]+$", u))]
    ]))
    error_message = "webhook_urls must start with https://."
  }
}

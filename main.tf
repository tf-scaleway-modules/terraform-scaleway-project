# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                                    PROJECT                                   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# delete_with_resources is deliberately never set: the provider default (false)
# makes the destroy of a non-empty project fail, which is the safe outcome.
# DEVIATION(terraform-security): lifecycle.prevent_destroy cannot take a variable,
# so the guard against destroying an empty project is documentation (README,
# SECURITY.md), not code.
resource "scaleway_account_project" "this" {
  name            = var.name
  description     = var.description
  organization_id = var.organization_id
}

# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                                    BUDGET                                    ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# The provider reads budget alerts and notifications back through its default
# organization only: an alert of another organization would be dropped from the
# state on every refresh and recreated on every apply. The default project of the
# provider (no argument) gives that organization.
data "scaleway_account_project" "provider_default" {
  count = var.budget == null ? 0 : 1
}

resource "scaleway_billing_budget" "this" {
  count = var.budget == null ? 0 : 1

  organization_id   = data.scaleway_account_project.provider_default[0].organization_id
  consumption_limit = var.budget.consumption_limit
  enabled           = var.budget.enabled

  lifecycle {
    precondition {
      condition     = var.organization_id == null || var.organization_id == data.scaleway_account_project.provider_default[0].organization_id
      error_message = "budget requires the project organization to be the organization of the provider's default project: set organization_id to that organization or leave it null, and set SCW_DEFAULT_ORGANIZATION_ID to it (the provider reads alerts back through its default organization)."
    }

    precondition {
      condition     = scaleway_account_project.this.organization_id == data.scaleway_account_project.provider_default[0].organization_id
      error_message = "The created project is not in the organization of the provider's default project, so the budget alerts could not be read back: configure the provider for the organization of the project."
    }
  }
}

resource "scaleway_billing_budget_alert" "this" {
  for_each = var.budget == null ? {} : var.budget.alerts

  budget_id = scaleway_billing_budget.this[0].id
  threshold = each.value.threshold
}

# The API takes exactly one kind of recipient per notification: one resource
# per kind. The keys are the caller's labels, not secrets.
locals {
  email_keys   = nonsensitive([for k, n in var.budget_notifications : k if length(n.email_addresses) > 0])
  sms_keys     = nonsensitive([for k, n in var.budget_notifications : k if length(n.sms_phone_numbers) > 0])
  webhook_keys = nonsensitive([for k, n in var.budget_notifications : k if length(n.webhook_urls) > 0])
}

# DEVIATION(terraform-security): recipients land in state, the billing
# notification has no write-only argument (provider 2.93.0); the input is sensitive.
resource "scaleway_billing_budget_alert_notification" "email" {
  for_each = toset(local.email_keys)

  budget_alert_id = scaleway_billing_budget_alert.this[var.budget_notifications[each.key].alert].id
  email_addresses = var.budget_notifications[each.key].email_addresses
}

resource "scaleway_billing_budget_alert_notification" "sms" {
  for_each = toset(local.sms_keys)

  budget_alert_id   = scaleway_billing_budget_alert.this[var.budget_notifications[each.key].alert].id
  sms_phone_numbers = var.budget_notifications[each.key].sms_phone_numbers
}

resource "scaleway_billing_budget_alert_notification" "webhook" {
  for_each = toset(local.webhook_keys)

  budget_alert_id = scaleway_billing_budget_alert.this[var.budget_notifications[each.key].alert].id
  webhook_urls    = var.budget_notifications[each.key].webhook_urls
}

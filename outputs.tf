# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                                    OUTPUTS                                   ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

output "project_id" {
  description = "The ID of the Scaleway project, for example to scope an IAM policy of the scaleway-iam module."
  value       = scaleway_account_project.this.id
}

output "project_name" {
  description = "The name of the Scaleway project."
  value       = scaleway_account_project.this.name
}

output "organization_id" {
  description = "The ID of the organization of the project."
  value       = scaleway_account_project.this.organization_id
}

output "created_at" {
  description = "Creation date of the project (ISO 8601)."
  value       = scaleway_account_project.this.created_at
}

output "budget_id" {
  description = "The ID of the organization budget, null without a budget."
  value       = one(scaleway_billing_budget.this[*].id)
}

output "budget_alert_ids" {
  description = "IDs of the budget alerts keyed like budget.alerts, empty without a budget."
  value       = { for k, a in scaleway_billing_budget_alert.this : k => a.id }
}

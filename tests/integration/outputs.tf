output "project_id" {
  description = "The ID of the project."
  value       = module.project.project_id
}

output "organization_id" {
  description = "The organization of the project."
  value       = module.project.organization_id
}

output "budget_id" {
  description = "The ID of the organization budget."
  value       = module.project.budget_id
}

output "budget_alert_ids" {
  description = "IDs of the budget alerts."
  value       = module.project.budget_alert_ids
}

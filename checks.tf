# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              PLAN-TIME CHECKS                                ║
# ║                                                                              ║
# ║  Warnings for legal but risky configurations. They never block the plan.     ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

check "budget_disabled" {
  assert {
    condition     = var.budget == null || var.budget.enabled
    error_message = "The budget is disabled: its alerts never fire. Set budget.enabled = true unless this is intended."
  }
}

check "alert_without_notification" {
  assert {
    condition = var.budget == null || alltrue([
      for k in keys(var.budget.alerts) : contains(nonsensitive([for n in values(var.budget_notifications) : n.alert]), k)
    ])
    error_message = "A budget alert has no entry in budget_notifications: it fires and notifies nobody."
  }
}

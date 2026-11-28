mock_provider "scaleway" {
  mock_resource "scaleway_account_project" {
    defaults = {
      id         = "11111111-2222-3333-4444-555555555555"
      created_at = "2026-01-01T00:00:00Z"
    }
  }

  # organization_id of the data source is Optional and not Computed in provider
  # 2.93.0, so a mock cannot set it: it stays null here and the guards are
  # exercised through the project side (override_resource). The real value is
  # asserted by tests/integration/run.sh.
  mock_data "scaleway_account_project" {
    defaults = {
      id = "99999999-2222-3333-4444-555555555555"
    }
  }

  mock_resource "scaleway_billing_budget" {
    defaults = {
      id = "22222222-2222-3333-4444-555555555555"
    }
  }

  mock_resource "scaleway_billing_budget_alert" {
    defaults = {
      id = "33333333-2222-3333-4444-555555555555"
    }
  }
}

variables {
  name = "test-project"
}

# ------------------------------------------------------------------------------
# Happy paths
# ------------------------------------------------------------------------------

run "project_only" {
  command = apply

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }


  assert {
    condition     = scaleway_account_project.this.name == "test-project" && scaleway_account_project.this.description == ""
    error_message = "Project name and empty description expected."
  }

  assert {
    condition     = length(scaleway_billing_budget.this) == 0 && length(data.scaleway_account_project.provider_default) == 0
    error_message = "No billing resource and no provider-default lookup without a budget."
  }

  assert {
    condition     = output.project_id == "11111111-2222-3333-4444-555555555555" && output.project_name == "test-project"
    error_message = "project_id and project_name outputs."
  }

  assert {
    condition     = output.budget_id == null && length(output.budget_alert_ids) == 0 && output.organization_id == null
    error_message = "budget outputs are empty without a budget."
  }

  assert {
    condition     = output.created_at == "2026-01-01T00:00:00Z"
    error_message = "created_at output."
  }
}

run "description_and_organization_passthrough" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id = "11111111-2222-3333-4444-555555555555"
    }
  }

  variables {
    description     = "Team A"
    organization_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
  }

  assert {
    condition     = scaleway_account_project.this.description == "Team A" && scaleway_account_project.this.organization_id == "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    error_message = "description and organization_id are sent to the project."
  }
}

run "budget_without_alerts" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 100 }
  }

  assert {
    condition = (
      scaleway_billing_budget.this[0].consumption_limit == 100 &&
      scaleway_billing_budget.this[0].enabled &&
      length(scaleway_billing_budget_alert.this) == 0
    )
    error_message = "Budget enabled by default, no alert."
  }
}

run "budget_alerts_and_notifications" {
  command = apply

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }


  variables {
    budget = {
      consumption_limit = 100
      alerts = {
        warn     = { threshold = 80 }
        critical = { threshold = 100 }
      }
    }
    budget_notifications = {
      ops = {
        alert           = "warn"
        email_addresses = ["finops@example.com"]
        webhook_urls    = ["https://hooks.example.com/budget"]
      }
      page = {
        alert             = "critical"
        sms_phone_numbers = ["+33612345678"]
      }
    }
  }

  assert {
    condition     = length(scaleway_billing_budget_alert.this) == 2 && scaleway_billing_budget_alert.this["warn"].threshold == 80 && scaleway_billing_budget_alert.this["critical"].threshold == 100
    error_message = "One alert per key."
  }

  assert {
    condition     = length(scaleway_billing_budget_alert_notification.email) == 1 && length(scaleway_billing_budget_alert_notification.webhook) == 1 && length(scaleway_billing_budget_alert_notification.sms) == 1
    error_message = "One notification resource per kind with recipients."
  }

  assert {
    condition     = output.budget_id == "22222222-2222-3333-4444-555555555555" && length(output.budget_alert_ids) == 2 && output.budget_alert_ids["warn"] == "33333333-2222-3333-4444-555555555555"
    error_message = "budget outputs."
  }
}

# ------------------------------------------------------------------------------
# Rejected inputs
# ------------------------------------------------------------------------------

run "reject_name_characters" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    name = "team a!"
  }

  expect_failures = [var.name]
}

run "reject_name_default" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    name = "Default"
  }

  expect_failures = [var.name]
}

run "reject_description_too_long" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    description = join("", [for i in range(256) : "x"])
  }

  expect_failures = [var.description]
}

run "reject_organization_id" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id = "11111111-2222-3333-4444-555555555555"
    }
  }

  variables {
    organization_id = "not-a-uuid"
  }

  expect_failures = [var.organization_id]
}

run "reject_limit_zero" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 0 }
  }

  expect_failures = [var.budget]
}

run "reject_limit_fractional" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 1.5 }
  }

  expect_failures = [var.budget]
}

run "reject_threshold_zero" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { a = { threshold = 0 } } }
  }

  expect_failures = [var.budget]
}

run "reject_threshold_101" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { a = { threshold = 101 } } }
  }

  expect_failures = [var.budget]
}

run "reject_threshold_fractional" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { a = { threshold = 50.5 } } }
  }

  expect_failures = [var.budget]
}

run "reject_duplicate_thresholds" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { a = { threshold = 80 }, b = { threshold = 80 } } }
  }

  expect_failures = [var.budget]
}

run "reject_empty_alert_key" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { "" = { threshold = 80 } } }
  }

  expect_failures = [var.budget]
}

run "reject_notification_without_budget" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget_notifications = { ops = { alert = "warn", email_addresses = ["finops@example.com"] } }
  }

  expect_failures = [var.budget_notifications]
}

run "reject_notification_unknown_alert" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
    budget_notifications = {
      ops = { alert = "nope", email_addresses = ["finops@example.com"] }
    }
  }

  expect_failures = [var.budget_notifications]
}

run "reject_notification_without_recipient" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
    budget_notifications = {
      ops = { alert = "warn" }
    }
  }

  expect_failures = [var.budget_notifications]
}

run "reject_bad_email" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
    budget_notifications = {
      ops = { alert = "warn", email_addresses = ["not-an-email"] }
    }
  }

  expect_failures = [var.budget_notifications]
}

run "reject_bad_phone" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
    budget_notifications = {
      ops = { alert = "warn", sms_phone_numbers = ["0612345678"] }
    }
  }

  expect_failures = [var.budget_notifications]
}

run "reject_http_webhook" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
    budget_notifications = {
      ops = { alert = "warn", webhook_urls = ["http://hooks.example.com/x"] }
    }
  }

  expect_failures = [var.budget_notifications]
}

# ------------------------------------------------------------------------------
# Organization guard (fail closed)
# ------------------------------------------------------------------------------

run "reject_budget_organization_mismatch" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id = "11111111-2222-3333-4444-555555555555"
    }
  }

  variables {
    organization_id = "bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee"
    budget          = { consumption_limit = 10 }
  }

  expect_failures = [scaleway_billing_budget.this]
}

run "reject_budget_project_in_other_organization" {
  command = plan

  variables {
    budget = { consumption_limit = 10 }
  }

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      organization_id = "cccccccc-bbbb-cccc-dddd-eeeeeeeeeeee"
    }
  }

  expect_failures = [scaleway_billing_budget.this]
}

run "organization_mismatch_ignored_without_budget" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id = "11111111-2222-3333-4444-555555555555"
    }
  }

  variables {
    organization_id = "bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee"
  }

  assert {
    condition     = scaleway_account_project.this.organization_id == "bbbbbbbb-bbbb-cccc-dddd-eeeeeeeeeeee"
    error_message = "Without a budget any organization is accepted."
  }
}

# ------------------------------------------------------------------------------
# Checks
# ------------------------------------------------------------------------------

run "check_budget_disabled" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, enabled = false }
  }

  expect_failures = [check.budget_disabled]
}

run "check_alert_without_notification" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
  }

  expect_failures = [check.alert_without_notification]
}

run "checks_clean" {
  command = plan

  override_resource {
    target = scaleway_account_project.this
    values = {
      id              = "11111111-2222-3333-4444-555555555555"
      created_at      = "2026-01-01T00:00:00Z"
      organization_id = null
    }
  }

  variables {
    budget = { consumption_limit = 10, alerts = { warn = { threshold = 80 } } }
    budget_notifications = {
      ops = { alert = "warn", webhook_urls = ["https://hooks.example.com/x"] }
    }
  }
}

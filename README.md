<p align="center">
  <img src="https://raw.githubusercontent.com/tf-scaleway-modules/.github/main/profile/assets/modules/tf-scaleway-project-logo.png" alt="TF Scaleway Project" width="600">
</p>

# Scaleway Project Terraform Module

[![License: Apache 2.0][apache-shield]][apache]
[![OpenTofu | Terraform >= 1.11][terraform-badge]][terraform-url]
[![Scaleway provider ~> 2.89][scaleway-badge]][scaleway-url]
[![Latest release][release-badge]][release-url]

A Terraform/OpenTofu module for a Scaleway landing-zone building block: one project, and optionally the cost guard-rail of the organization (a billing budget with alert thresholds and notification targets). It never deletes a project that still holds resources, and keeps recipients out of outputs.

## Features

- **One project**: `name`, `description`, `organization_id`; the default project is refused by name
- **Data-safe destroy**: `delete_with_resources` is never set, so destroying a non-empty project fails
- **Optional organization budget**: limit, alert thresholds and email, SMS or webhook notifications
- **Fail-closed organization guard**: a budget is refused when the project is not in the organization the provider reads alerts back through
- **Plan-time guards**: validations plus the `budget_disabled` and `alert_without_notification` warnings

## Quick Start

### Prerequisites

- OpenTofu >= 1.11.0 or Terraform >= 1.11.0
- A Scaleway account with API credentials for the `scaleway/scaleway` provider (`~> 2.89`; the billing budget resources exist from 2.77.0)
- With a budget: a provider default project and `SCW_DEFAULT_ORGANIZATION_ID` set to the organization of the project

### A project

```hcl
module "project" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-project.git?ref=v1.0.0"

  name        = "team-a"
  description = "Workloads of team A"
}
```

### A project and the organization budget

```hcl
module "project" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-project.git?ref=v1.0.0"

  name = "team-a"

  budget = {
    consumption_limit = 500 # euros, whole numbers
    alerts = {
      warn     = { threshold = 80 }
      critical = { threshold = 100 }
    }
  }

  budget_notifications = {
    finops = { alert = "warn", email_addresses = ["finops@example.com"] }
    ops    = { alert = "critical", webhook_urls = [var.ops_webhook_url] } # sensitive, https only
  }
}
```

### Grant a team access to the project

This module creates no IAM. Use the sibling [scaleway-iam](https://github.com/tf-scaleway-modules/terraform-scaleway-iam) module with the `project_id` output:

```hcl
module "iam" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-iam.git?ref=vX.Y.Z"
  # ... groups, then a policy whose rule is scoped to this project:
  # rules = [{ permission_set_names = ["ProjectManager"], project_ids = [module.project.project_id] }]
}
```

## Budgets are organization-wide

A Scaleway budget covers the whole organization, not the project, and **the API allows one budget per organization** ("Budget limit of 1 per organization reached"). So:

- One dedicated module instance owns the organization budget. Removing `budget` (or destroying that instance) **deletes the organization budget with its alerts and notifications**.
- An organization that already has a budget cannot create a second one: import the existing one into the module, or leave `budget = null`.
- The provider reads alerts and notifications back through its default organization. The module refuses (plan time) an `organization_id` that is not the organization of the provider's default project, and refuses at apply time a project created in another organization; set `SCW_DEFAULT_ORGANIZATION_ID` to the organization of the project. Without it the alerts would be dropped from state and recreated on every apply. With `organization_id = null` the project-versus-budget check can only run at apply time (the project organization is unknown at plan), i.e. after the project exists; set `organization_id` explicitly to have it refused at plan time.
- The budget only alerts; it does not stop anything.
- **Not exercised against the real API in v1.0.0.** The organization used for the release tests already had a budget, so the budget, alert and notification path is covered by the unit suite (mock provider) and plan-only runs, not by an apply. Treat it as unverified until an organization without a budget has run `tests/integration` with the budget enabled (see [TESTING.md](TESTING.md)).

## Destroying a project

`tofu destroy` deletes an **empty** project irreversibly. The module never sets `delete_with_resources`, so a project that still holds any resource (even one created outside Terraform) is kept and the destroy fails with the provider error: this is the safe outcome. `lifecycle.prevent_destroy` cannot take a variable, so there is no opt-in flag (`DEVIATION(terraform-security)`); for production, protect the module call with a plan-time policy or remove it from the state (`tofu state rm`) before a teardown. Never import the default project into this module (the `name` validation refuses `default`, but an imported id is invisible to it).

### Replacement and removal (data loss)

| Change | Result |
|--------|--------|
| `organization_id` | project **replaced** (deleted if empty, the destroy fails otherwise) |
| `name`, `description` | updated in place |
| `budget` set to `null`, or module removed | the organization budget, its alerts and notifications are **deleted** |
| `budget.alerts` key removed | that alert and its notifications are deleted |
| `budget_notifications` entry removed | those recipients stop being notified |

### Dangling DNS and access

Destroying a project does not touch DNS records, IAM policies or API keys that still point at it: removing them is the caller's job.

### What lands in state

The project and budget attributes, thresholds and **the notification recipients** (emails, phone numbers, webhook URLs): the provider has no write-only argument for them (`DEVIATION(terraform-security)`). `budget_notifications` is `sensitive` (masked in plan output) and no output exposes a recipient, but the state and any saved plan file must be encrypted and treated as secrets; prefer team aliases and revocable webhooks. See [SECURITY.md](SECURITY.md).

### Input reference

| Input | Notes |
|-------|-------|
| `name` | Required; letters, digits, hyphens, 1 to 63; `default` refused |
| `description`, `organization_id` | Optional; `organization_id` `null` uses the provider organization; changing it replaces the project |
| `budget` | `null` (default) creates nothing; `consumption_limit` (whole euros), `enabled` (default `true`), `alerts` (map of `threshold` 1 to 100, unique) |
| `budget_notifications` | Sensitive map: `alert` (key of `budget.alerts`) plus sets `email_addresses`, `sms_phone_numbers` (E.164), `webhook_urls` (`https://`) |

Outputs: `project_id`, `project_name`, `organization_id`, `created_at`, `budget_id`, `budget_alert_ids`.

## Examples

- [Minimal](./examples/minimal/) - one project
- [Complete](./examples/complete/) - project, disabled budget with two alerts, harmless notifications (example.com address, webhook on a host without DNS record)

## Compatibility

Records what was applied against a real account before each release (see [TESTING.md](TESTING.md)).

| Module | OpenTofu | Terraform | Provider | Examples applied |
|--------|----------|-----------|----------|------------------|
| 1.0.0 | 1.13.10 (validate, unit tests, integration, examples); Terraform 1.17.2 validates the module and examples | 1.17.2 (validate only) | 2.93.0 | Applied 2026-11-28 in fr-par: integration fixture `owner` and `examples/complete`, both project only (`WITH_BUDGET=0`): project created and read back, empty second plan, destroyed, project gone, the organization budgets byte-identical (normalised) before and after. **Budget, alerts and notifications: NOT applied** (the organization already has its single budget; the API refuses a second one), unit-tested only; `least` mode untested |

CI validates the module and every example on OpenTofu and Terraform and runs the unit suite on OpenTofu.

## Testing

See [TESTING.md](TESTING.md): `mise run test` (unit), `mise run test-integration` (real account).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11.0 |
| <a name="requirement_scaleway"></a> [scaleway](#requirement\_scaleway) | ~> 2.89 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_scaleway"></a> [scaleway](#provider\_scaleway) | ~> 2.89 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [scaleway_account_project.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/account_project) | resource |
| [scaleway_billing_budget.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/billing_budget) | resource |
| [scaleway_billing_budget_alert.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/billing_budget_alert) | resource |
| [scaleway_billing_budget_alert_notification.email](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/billing_budget_alert_notification) | resource |
| [scaleway_billing_budget_alert_notification.sms](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/billing_budget_alert_notification) | resource |
| [scaleway_billing_budget_alert_notification.webhook](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/billing_budget_alert_notification) | resource |
| [scaleway_account_project.provider_default](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/data-sources/account_project) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_budget"></a> [budget](#input\_budget) | Optional billing budget; `null` creates none. budget\_single\_per\_organization: a Scaleway budget covers the WHOLE ORGANIZATION, not this project, and the API allows ONE budget per organization ("Budget limit of 1 per organization reached"): only one module instance may own it, and removing `budget` (or that instance) DELETES the organization budget, its alerts and its notifications. An organization that already has a budget cannot create this one (import it first). NOT exercised against the real API in v1.0.0 (unit-tested only). The provider reads alerts and notifications back through its default organization, so the provider must target the organization of the project: the module refuses (plan-time precondition) an `organization_id` that differs from the organization of the provider's default project, and the provider must have a default project and `SCW_DEFAULT_ORGANIZATION_ID` set to that organization.<br/>`consumption_limit` is a whole number of euros (1 to 1000000), `enabled` switches alerting on or off, `alerts` is a map keyed by a stable label whose `threshold` is an integer percentage of the limit (1 to 100, unique across alerts). Recipients go in `budget_notifications`. | <pre>object({<br/>    consumption_limit = number<br/>    enabled           = optional(bool, true)<br/>    alerts = optional(map(object({<br/>      threshold = number<br/>    })), {})<br/>  })</pre> | `null` | no |
| <a name="input_budget_notifications"></a> [budget\_notifications](#input\_budget\_notifications) | Notification targets of the budget alerts, keyed by a stable label: `alert` is a key of `budget.alerts`; `email_addresses`, `sms_phone_numbers` (E.164, for example +33612345678) and `webhook_urls` (`https://`) are sets, at least one non-empty per entry. Requires `budget`. SENSITIVE and stored in state: a webhook URL may carry a token and emails and phone numbers are personal data, and the provider has no write-only argument for them. Prefer team aliases and revocable webhooks. | <pre>map(object({<br/>    alert             = string<br/>    email_addresses   = optional(set(string), [])<br/>    sms_phone_numbers = optional(set(string), [])<br/>    webhook_urls      = optional(set(string), [])<br/>  }))</pre> | `{}` | no |
| <a name="input_description"></a> [description](#input\_description) | Description of the project, at most 255 characters. | `string` | `""` | no |
| <a name="input_name"></a> [name](#input\_name) | Name of the Scaleway project. Must start with a letter, contain only letters, numbers and hyphens, and be 1 to 63 characters long. `default` is refused: this module never manages the default project of an organization. Renaming updates the project in place. | `string` | n/a | yes |
| <a name="input_organization_id"></a> [organization\_id](#input\_organization\_id) | Scaleway Organization ID (UUID) of the project. `null` uses the organization of the provider configuration, and the organization actually used is exposed by the `organization_id` output. WARNING: changing it REPLACES the project (it is deleted if empty, the destroy fails otherwise). With a `budget`, it must be the organization of the provider's default project (see `budget`). | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_budget_alert_ids"></a> [budget\_alert\_ids](#output\_budget\_alert\_ids) | IDs of the budget alerts keyed like budget.alerts, empty without a budget. |
| <a name="output_budget_id"></a> [budget\_id](#output\_budget\_id) | The ID of the organization budget, null without a budget. |
| <a name="output_created_at"></a> [created\_at](#output\_created\_at) | Creation date of the project (ISO 8601). |
| <a name="output_organization_id"></a> [organization\_id](#output\_organization\_id) | The ID of the organization of the project. |
| <a name="output_project_id"></a> [project\_id](#output\_project\_id) | The ID of the Scaleway project, for example to scope an IAM policy of the scaleway-iam module. |
| <a name="output_project_name"></a> [project\_name](#output\_project\_name) | The name of the Scaleway project. |
<!-- END_TF_DOCS -->

## License

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for details.

Copyright 2026 - This module is independently maintained and not affiliated with Scaleway.

## Disclaimer

This module is provided "as is" without warranty of any kind. Always test in non-production environments first.

---

[apache-shield]: https://img.shields.io/badge/License-Apache%202.0-blue
[apache]: https://opensource.org/licenses/Apache-2.0
[terraform-badge]: https://img.shields.io/badge/OpenTofu%20%7C%20Terraform-%E2%89%A5%201.11-7B42BC
[terraform-url]: https://opentofu.org
[scaleway-badge]: https://img.shields.io/badge/Scaleway%20provider-~%3E%202.89-4F0599
[scaleway-url]: https://registry.terraform.io/providers/scaleway/scaleway/latest
[release-badge]: https://img.shields.io/github/v/release/tf-scaleway-modules/terraform-scaleway-project?sort=semver&logo=github
[release-url]: https://github.com/tf-scaleway-modules/terraform-scaleway-project/releases

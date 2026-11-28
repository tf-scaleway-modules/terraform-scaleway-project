## Why

A landing zone starts with a dedicated Scaleway project per workload or team, and with a cost guard-rail before anything is deployed. Hand-written `scaleway_account_project` and `scaleway_billing_budget*` code tends to forget that budgets are organization-wide, to ship alerts that notify nobody, to put webhook tokens in plain variables, and to let `delete_with_resources` slip in and wipe a project.

## What Changes

First release, semver **major 1.0.0** (initial release, `terraform-versioning`); nothing existing changes.

- One `scaleway_account_project.this`: `name`, `description`, `organization_id`. `delete_with_resources` is never exposed (provider default `false`): destroying a non-empty project fails, which is the safe outcome. The default project is never created, imported or deleted by the module.
- Optional cost control (`budget = null` by default): one `scaleway_billing_budget.this` (`consumption_limit` in whole euros, `enabled`), alert thresholds in `budget.alerts` (`scaleway_billing_budget_alert`), and notification targets in a separate sensitive input `budget_notifications` (`scaleway_billing_budget_alert_notification`: email, SMS or webhook). **Budgets are organization-wide, not per project**: the budget uses the organization of the project and the module says so in every description and in the README.
- No IAM baseline: access to the project is granted by the sibling `scaleway-iam` module, fed with the `project_id` output (documented composition, no overlap).
- Inputs: `name`, `description`, `organization_id`, `budget`, `budget_notifications`. Outputs: `project_id`, `project_name`, `organization_id`, `created_at`, `budget_id`, `budget_alert_ids`.
- Guards: validations on name (and refusing `default`), UUID, budget limit, thresholds (unique, 1 to 100), notification recipients (email, E.164 phone, https URL) and their link to an existing alert; checks `budget_disabled` and `alert_without_notification`.
- Testing: unit suite (`tofu test`, mock provider), a real-account fixture `tests/integration/` (owner and least modes, throwaway project and budget), examples, README compatibility table filled after the real run.
- Repository kit copied from `scaleway-redis`.
- State: no credential. State holds the project and budget attributes, thresholds and the notification recipients; webhook URLs may embed a token and email addresses and phone numbers are personal data: the provider has no write-only argument for them, so they are in state and the plan (documented `DEVIATION(terraform-security)`).

## Capabilities

### New Capabilities

- `module-contract`: tool and provider floors, no provider/backend block, input and output contract, defaults, types, what lands in state, sensitive input, unit, integration and CI test contract.
- `project`: the single Scaleway project, name and organization validation, refusal of the default project name, data-safe destroy, composition with `scaleway-iam`.
- `budgets`: the optional organization-wide budget, alert thresholds, notification targets, their validations, the provider-organization requirement and the warning checks.

### Modified Capabilities

None.

## Impact

- New HCL in the repo root (`versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `checks.tf`), `tests/main.tftest.hcl`, `examples/minimal`, `examples/complete`, `tests/integration`, README.
- Depends on provider `scaleway/scaleway ~> 2.89` and OpenTofu/Terraform >= 1.11.0.
- A real-account test (Phase C) creates and destroys a free project and a free budget in the real organization, with a disabled budget and a notification target that sends nothing; no cost.
- Standards applied: `quality-simplicity`, `quality-efficiency`, `quality-security`, `quality-production-readiness`, `terraform-providers`, `terraform-security`, `terraform-versioning`.

# Security

## Reporting a vulnerability

Do not open a public issue. Report it privately through
[GitHub private vulnerability reporting](https://github.com/tf-scaleway-modules/terraform-scaleway-project/security/advisories/new).
See the [organization security policy](https://github.com/tf-scaleway-modules/.github/blob/main/SECURITY.md)
for scope and response times.

## What lands in state

| Item | In state | In plan file | Mitigation |
|------|----------|--------------|------------|
| Project `name`, `description`, `organization_id`, ids | Yes (not secret) | Yes | None needed |
| Budget limit, `enabled`, alert thresholds | Yes (not secret) | Yes | None needed |
| `budget_notifications` recipients (emails, phone numbers, webhook URLs) | **Yes**: the billing notification resource has no write-only argument in provider v2.93.0 (`grep WriteOnly internal/services/billing/*.go` is empty) | Yes | Input is `sensitive` (masked in plan output), no output exposes it; encrypt the state, treat plan files as secrets; do not put a long-lived token in a webhook URL if the receiver supports a revocable one (`DEVIATION(terraform-security)`) |

Emails and phone numbers are personal data: put team aliases, not personal mailboxes, in `budget_notifications`.

State must be stored encrypted with restricted access. `*.tfstate*`, `*.tfvars` and plan files must never be committed.

## Destroying a project

Destroying the module deletes the project when it is empty, which is irreversible. The module never sets `delete_with_resources`, so a project that still holds resources is kept and the destroy fails with the provider error: that is the intended safe outcome. `lifecycle.prevent_destroy` cannot take a variable, so the module cannot offer an opt-in flag (`DEVIATION(terraform-security)`); for production, wrap the module call in a root configuration protected by a plan-time policy, or `tofu state rm` before a teardown. Never import the default project into this module.

## Budgets are organization-wide

A Scaleway budget covers the whole organization and the API allows one per organization. One module instance owns it: removing `budget` deletes the organization budget with its alerts and notifications. The provider reads alerts and notifications back through its default organization, so the module fails closed (two preconditions) when the project is not in the organization of the provider's default project, instead of letting alerts be dropped from state and recreated on every apply. With `organization_id = null` the project-versus-budget precondition is only evaluated at apply (after the project exists); set `organization_id` to get a plan-time refusal.

The budget, alert and notification path was not exercised against the real API in v1.0.0 (unit-tested only). The integration run never touches a pre-existing budget: it snapshots the organization budgets (ids, limits, thresholds, recipients, never printed), identifies its own budget by id from the state, and fails when the budgets differ from the snapshot after the destroy.

## Least privilege for the integration test

The `least` mode of `tests/integration/run.sh` uses keys limited to the IAM permission sets `ProjectManager` and `BillingManager` (names verified with `scw iam permission-set list` on 2026-11-28). Both are **organization-scoped**: Scaleway offers no project-scoped permission set for projects or budgets, so the keys can manage every project and budget of the organization; keep them in a dedicated sandbox organization. Recipients used by the tests are `finops@example.com` and a webhook on a host without DNS record under `tfmod-it.leminnov.net`; no SMS and no real mailbox. Until the least-privilege keys exist the mode prints `SKIPPED`. The CI keys (`SCW_*` and `SCW_*_LEAST`) are secrets of the GitHub environment `scaleway-sandbox` (restricted to `main` and `v*` tags), which only the `integration` workflow declares, rotated at least yearly, and never printed or passed on a command line.

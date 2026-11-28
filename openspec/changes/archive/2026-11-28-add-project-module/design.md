# Design

## Context

Provider `scaleway/scaleway` v2.93.0 (source read in `internal/services/account` and `internal/services/billing`):

| Resource / argument | Facts from the source | Introduced |
|---|---|---|
| `scaleway_account_project` `name` | Optional + Computed (generated when null), updated in place | long before 2.89 |
| `description` | Optional, in place | idem |
| `organization_id` | Optional + Computed, **ForceNew**, UUID validated | idem |
| `delete_with_resources` | Optional, default `false`; plain delete first, falls back to delete-with-resources only when true; documented as permanent | not used by the module |
| `scaleway_billing_budget` `consumption_limit` (Required, int, euros), `enabled` (Optional, default true), `organization_id` (Optional + Computed, UUID) | **organization scope: no project argument**. Update sends only limit and enabled: a changed `organization_id` would not be applied (no RequiresReplace) | resource added in provider **v2.77.0** (feat billing budget, #4116); present in the 2.89.0 registry docs |
| `scaleway_billing_budget_alert` `budget_id` (Required, UUID), `threshold` (Required, 0 to 100) | Read lists budgets of the **provider default organization** and searches the alert there; not found = removed from state | present in 2.89.0 (exact first release not verified; floor is the family floor) |
| `scaleway_billing_budget_alert_notification` `budget_alert_id`, exactly one of `sms_phone_numbers`, `email_addresses`, `webhook_urls` (sets) | Read lists budgets of the provider default organization; `type` computed; no WriteOnly argument (`grep WriteOnly internal/services/billing` is empty) | present in 2.89.0 (idem) |

Provider floor: `~> 2.89` (family floor). The lowest provider that has every resource used is 2.77.0 for the budget and a later one, not verified, for alerts and notifications; 2.89.0 is verified to hold all three resources.

## Goals / Non-Goals

**Goals:** one project; optional organization budget with alerts and notifications; data-safe by default; simple inputs; empty second plan.

**Non-Goals:** IAM (application, group, policy, API key) stays in `scaleway-iam`; no `delete_with_resources`; no per-project budget (the API has none); no import or management of the default project; no consumption or invoice data sources; no tags (the project resource has none).

## Decisions

1. **Five inputs.** `name` (required), `description` (`""`), `organization_id` (`null`), `budget` (`null`, object `consumption_limit`, `enabled = true`, `alerts = map(object({ threshold }))`), `budget_notifications` (`{}`, sensitive map of `{ alert, email_addresses, sms_phone_numbers, webhook_urls }`, sets default empty). Maps keyed by a stable reference (`for_each`), singletons named `this`.
2. **Budget organization = organization of the provider's default project, fail closed.** `data.scaleway_account_project.provider_default` (no argument, `count = 0` without a budget; read-checked against the real provider: it resolves the default project and its `organization_id` at plan time) gives the organization; `scaleway_billing_budget.this.organization_id` takes it, so the provider's no-op update on `organization_id` never produces a perpetual diff. Because alerts and notifications are read back through the provider's default organization (otherwise dropped from state on refresh and recreated on every apply), two preconditions on `scaleway_billing_budget.this` refuse: (a) `var.organization_id` set and different from that organization (plan time), (b) the created project in another organization (apply time, before the budget is created). The provider must have a default project and `SCW_DEFAULT_ORGANIZATION_ID` set to that organization. `organization_id` of that data source is Optional and not Computed in 2.93.0, so a mock cannot set it: unit tests cover (a) with the variable and (b) with an overridden project, and `run.sh` proves (a) with a real plan-only negative run.
3. **IAM stays in `scaleway-iam`.** A group plus policy scoped to one project is already a use case of that module: `module "iam" { ... project_ids = [module.project.project_id] }` (documented in the README). Rejected: a built-in group/policy (duplicates `scaleway-iam`, widens the permission surface of a "project" module, adds ForceNew-free but identity-bearing resources).
4. **Destroy safety.** `lifecycle.prevent_destroy` cannot take a variable (`DEVIATION(terraform-security)`): documented guidance is (a) the module never sets `delete_with_resources`, so the API refuses to delete a non-empty project and the destroy fails with the provider error; (b) callers who want a hard guard add a plan-time policy or wrap the module call and `tofu state rm` before a teardown; (c) never `import` the default project into this module (the module refuses the name `default`, validation `project_name`, but cannot see an imported id). A project that is empty IS deleted by `destroy`: it is destructive and not reversible.
5. **Notifications are a separate sensitive input** because a webhook URL may carry a token and emails/phones are personal data. `for_each` over a sensitive map is rejected by the language, so the keys go through `nonsensitive(keys(...))` (keys are the caller's labels, not secrets). Three resources (`email`, `sms`, `webhook`) each over the entries that have a non-empty set of that kind, because the API takes exactly one kind per notification. Values still land in state: `DEVIATION(terraform-security)`, no write-only argument exists (schema evidence above). Terraform masks them in plan output; the state must be encrypted.
6. **Secure defaults.** `budget = null` creates nothing (no surprise cost object); a created budget is `enabled = true`; thresholds default to nothing (the caller chooses), the `alert_without_notification` check warns about alerts that notify nobody; webhook URLs must be `https://`.
7. **Validations and guards** (each has a scenario and a unit run): `name` (letters, digits, hyphens, starts with a letter, 1 to 63, not `default` case-insensitive); `description` length <= 255; `organization_id` UUID or null; `budget.consumption_limit` integer 1 to 1000000; thresholds integers 1 to 100 and unique across alerts; alert keys not empty; `budget_notifications.*.alert` must be a key of `budget.alerts` (and `budget` not null); each entry has at least one recipient; emails match a basic address pattern; phones match E.164; webhook URLs start with `https://` and are unique per set. Checks: `budget_disabled` (budget exists but `enabled = false`), `alert_without_notification` (an alert with no entry in `budget_notifications`).
8. **No perpetual diff.** `organization_id` is Optional+Computed; `null` sends nothing and reads back the real value. Thresholds and limits are integers read back as sent; recipients are sets compared by value (the provider returns them as sent; verified in Phase C, including the `https://` form of webhook URLs and the E.164 form of phones). `enabled` is always sent.
9. **State migration.** New module, nothing to migrate. A caller adopting an existing project uses `import` on `module.x.scaleway_account_project.this` (not the default project).

10. **Shared singleton (P3).** The API allows ONE budget per organization (observed in Phase C: `Budget limit of 1 per organization reached`). `run.sh` snapshots the organization budgets (normalised: ids, limits, thresholds, recipients; never printed), aborts unless `BUDGET_PREEXISTING_OK=1`, re-checks right before the apply, identifies its own budget by id from the state, and FAILS after destroy when the project or budget still exists or the organization budgets differ from the snapshot. `WITH_BUDGET=0` runs the project only.
11. **Destructive edits (P6).** Documented in the input descriptions and a README table: `organization_id` replaces the project; removing `budget`, an alert key or a notification entry deletes the organization budget, the alert or its recipients; destroying the module deletes an empty project and the organization budget.
12. **Recipients (P5).** Tests and the complete example use `finops@example.com` and a webhook on a host without DNS record under `tfmod-it.leminnov.net`; never SMS, never a real mailbox; the budget is disabled.

## Risks / Trade-offs

- Budgets are organization-wide and limited to one per organization: one module instance owns it; removing `budget` deletes it. An organization that already has a budget cannot create one (import it).
- Alert/notification Read uses the provider default organization: wrong organization is refused by the guard (Decision 2).
- The budget, alert and notification path was NOT applied against a real API in v1.0.0 (the organization already holds its single budget, which is never touched); it is covered by unit tests only, and `run.sh` is ready for an organization without a budget. Decision of the maintainer: keep it in v1.0.0, documented as unverified.
- Notification recipients in state (Decision 5).
- Whether the billing API validates a webhook URL by calling it is unknown; the target is a host with no DNS record, so nothing is delivered either way.
- Least privilege cannot be project-scoped: `ProjectManager` and `BillingManager` are organization-scoped permission sets (verified with `scw iam permission-set list`), so the `least` mode is documented as organization-wide and SKIPPED without its keys.

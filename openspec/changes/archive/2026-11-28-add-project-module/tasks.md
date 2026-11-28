# Tasks

## 1. Module code

- [x] 1.1 `versions.tf`: `required_version = ">= 1.11.0"`, provider `scaleway/scaleway` `~> 2.89`, no `provider`/`backend` block
- [x] 1.2 `variables.tf`: the 5 inputs of the `module-contract` spec with `description` and `type`, the validations of the `project` and `budgets` specs (name, description, organization_id, limit, thresholds unique, alert keys, notification link/recipients/formats), `budget_notifications` `sensitive`
- [x] 1.3 `main.tf`: `scaleway_account_project.this`, `scaleway_billing_budget.this` (organization of the project), `scaleway_billing_budget_alert.this` (for_each alerts), `scaleway_billing_budget_alert_notification.{email,sms,webhook}` (for_each over `nonsensitive(keys())`); `# DEVIATION(terraform-security)` for recipients in state and for `prevent_destroy`; the provider-organization requirement is a guard (data source `provider_default` plus two preconditions), not a deviation
- [x] 1.4 `checks.tf`: `budget_disabled`, `alert_without_notification`
- [x] 1.5 `outputs.tf`: `project_id`, `project_name`, `organization_id`, `created_at`, `budget_id`, `budget_alert_ids`; no recipient output

## 2. Unit tests (`tests/main.tftest.hcl`, mock provider)

- [x] 2.1 Happy paths: project only, budget without alerts, budget with two alerts, email + webhook + SMS notifications, passthrough of organization and description, outputs asserted (including `null`/`{}` without a budget)
- [x] 2.2 One `expect_failures` run per validation: name chars, name `default`, description 256, organization_id, limit 0 and 1.5, threshold 0/101/50.5, duplicate thresholds, notification with unknown alert, notification without budget, no recipient, bad email, bad phone, `http://` webhook
- [x] 2.3 One run per check (`budget_disabled`, `alert_without_notification`) asserting the warning, and a clean run where none warns

## 3. Examples

- [x] 3.1 `examples/minimal` (`versions.tf`, `providers.tf`, `main.tf`, `outputs.tf`): one project, no budget
- [x] 3.2 `examples/complete`: project, budget with two alerts and a webhook notification built from a variable, plus a commented-out composition with `scaleway-iam` (`project_ids = [module.project.project_id]`); names `tfmod-project-it-*`

## 4. Integration fixture and CI

- [x] 4.1 `tests/integration/` (`main.tf` (variable `with_budget`), `providers.tf`, `versions.tf` with empty `backend "local"`, `outputs.tf`, `run.sh`): project `tfmod-project-it-<suffix>` and a disabled budget (limit 1 euro) with alerts 80 and 100 and a webhook notification on a host with no DNS record under `tfmod-it.leminnov.net`; modes `owner` and `least` as in `scaleway-redis` (`set -euo pipefail; set +x`, EXIT/INT/TERM traps, unique suffix, credentials never in argv)
- [x] 4.2 `run.sh` assertions with `scw` JSON: `scw account project get` (name, description, organization), `scw billing budget get` (limit, enabled false, alerts 80 and 100, webhook notification type); a random SENTINEL embedded in the webhook URL path is searched with `grep -qF -f` (positive control first) in the run logs and the outputs (must be absent) and reported as present in state (documented DEVIATION, asserted so a provider change that stops storing it is noticed); `plan -detailed-exitcode` == 0; destroy; leftover listing by name with `scw account project list` and `scw billing budget list` (the budget has no name: listed by organization before/after), "listing failed" when `scw` fails
- [x] 4.3 `mise.toml` tasks `test-integration` identical to the kit; `.github/workflows/integration.yml` adapted (timeout 30m)
- [x] 4.4 `TESTING.md` and `SECURITY.md`: what lands in state, destroy safety, organization-wide budget, exact least-privilege permission sets (`ProjectManager`, `BillingManager`, organization-scoped, verified with `scw iam permission-set list`), CI variables protected, masked and scoped to `scaleway-sandbox`

## 5. Documentation

- [x] 5.1 `README.md` in the family format (header, badges, `?ref=v1.0.0`, compatibility table, composition with `scaleway-iam`, destroy-safety and organization-wide budget sections, ending as the family README), `AGENTS.md`
- [x] 5.2 Commit subject that reads as the CHANGELOG line; README compatibility table filled after Phase C

## 6. Verification (Phase B)

- [x] 6.1 `tofu fmt -check -recursive`; `tofu`/`terraform init -backend=false && validate` (root, examples, tests/integration); `tflint --init && tflint --recursive`; `tofu test`; `mise run scan`; `bash -n` and `shellcheck` on `run.sh`; `pre-commit run -a` twice (`git add -N .` first, `git reset -q` after); `mise run spec-validate`

## 7. Real-account test (Phase C, user-approved)

- [x] 7.1 Preflight in `run.sh`: snapshot of the organization budgets (normalised, identified by id), abort unless `BUDGET_PREEXISTING_OK=1`, re-check right before the apply, post-destroy FAIL when the project or budget remains or the budgets differ; plan-only negative run proving the organization guard
- [x] 7.2 Result: the API allows ONE budget per organization ("Budget limit of 1 per organization reached") and the organization already has one (never touched): the budget path could not be applied. Maintainer decision: keep it in v1.0.0, documented as unverified; `WITH_BUDGET=0` (fixture and `examples/complete`) runs the project only
- [x] 7.3 Real runs, project only: `MODE=owner WITH_BUDGET=0` and `MODE=complete WITH_BUDGET=0` (create, read back, empty second plan, destroy, project gone, budgets identical to the snapshot); `MODE=least` SKIPPED; no cost
- [x] 7.4 README compatibility table filled (provider 2.93.0, OpenTofu 1.13.10, 2026-11-28) with the budget path stated as not applied; change archived

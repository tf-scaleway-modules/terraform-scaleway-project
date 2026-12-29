# Testing

Two suites: unit tests that never contact Scaleway, and an integration fixture that applies the module to a real account. Run the cheap checks first.

## Format, lint, validate, scan

```sh
tofu fmt -check -recursive
tflint --init && tflint --recursive
tofu init -backend=false && tofu validate
for d in examples/*/ tests/integration/; do (cd "$d" && tofu init -backend=false && tofu validate); done
mise run scan     # trivy config and trivy fs, as the Trivy CI job
```

`pre-commit run -a` runs the formatting and lint hooks and regenerates the terraform-docs block of the README.

## Unit tests

```sh
mise run test     # tofu test
```

`tests/main.tftest.hcl` uses `mock_provider "scaleway"`: no account, no key, no network beyond `tofu init`. It covers the project and the budget resources (arguments, organization passthrough, alerts, one notification resource per kind), one rejected-input run per validation block, one run per `check` in `checks.tf` plus a clean configuration, and the outputs.

## Integration tests

`tests/integration/` applies the module to a real Scaleway account. It is run by `mise run test-integration` and by the `integration` GitHub workflow, never by the unit suite. `tests/integration/run.sh` has two modes:

| Mode | Keys | What it proves |
|------|------|----------------|
| `owner` | `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` | (budget path only without `WITH_BUDGET=0`) Plan and apply of a throwaway project and a disabled budget (alerts 80 and 100, one webhook notification); the server reports the project name, description and organization, the budget limit, `enabled = false`, both thresholds and the notification type; the webhook sentinel is in no output or log; the second plan is empty; destroy; the project is gone and no budget of the run is left |
| `least` | `SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`; prints `SKIPPED` when unset | The same flow with `ProjectManager` and `BillingManager` (organization-scoped, see `SECURITY.md`) |

Every name carries the prefix `tfmod-project-it-<suffix>` (the GitHub run ID or the epoch, then the mode). The run destroys what it created on exit, also on failure or interruption (`EXIT`, `INT`, `TERM`). The leftover check only lists and never deletes; if a destroy fails, `run.sh` prints the listing and the path of the kept state.

The webhook target is a host with no DNS record under `tfmod-it.leminnov.net`, so nothing is ever delivered; the budget is disabled so no alert can fire; the email is `finops@example.com`; no SMS.

**One budget per organization.** The API refuses a second budget ("Budget limit of 1 per organization reached"). Budgets, alerts and notifications have no name or tag, so `run.sh`:

- snapshots the organization budgets before anything is created and aborts when one exists unless `BUDGET_PREEXISTING_OK=1` is set (they are never touched), re-checks the snapshot right before the apply, and identifies its own budget by id from the state;
- after the destroy, FAILS (not only lists) when the project still exists, its budget still exists, or the organization budgets differ from the snapshot;
- needs `SCW_DEFAULT_ORGANIZATION_ID` (the provider reads alerts back through it) and proves with a plan-only negative run that another `organization_id` is refused.

An organization that already holds a budget cannot run the budget path at all: `WITH_BUDGET=0` (also for `MODE=complete`) runs the project only (budgets still snapshotted and verified unchanged). **For v1.0.0 the budget, alert and notification path was NOT exercised against the real API**: it is covered by the unit suite (mock provider) and the plan-only organization guard run. Run `MODE=owner` without `WITH_BUDGET=0` in an organization without a budget, and `BUDGET_PREEXISTING_OK` unset, before relying on it.

`examples/complete` is the broad scenario and is applied before a release: `tofu apply`, `tofu plan -detailed-exitcode` must exit 0, `tofu destroy`. The README compatibility table records the versions and date.

### Cost and duration

A project and a budget are free; one `owner` run takes under a minute.

### Running in CI

The workflow `.github/workflows/integration.yml` needs `SCW_ACCESS_KEY`, `SCW_SECRET_KEY`, `SCW_DEFAULT_PROJECT_ID` and `SCW_DEFAULT_ORGANIZATION_ID` (and optionally `SCW_ACCESS_KEY_LEAST` and `SCW_SECRET_KEY_LEAST`) as **secrets of the GitHub environment `scaleway-sandbox`**, created by a maintainer. The environment is restricted to the `main` branch and `v*` tags (deployment branches and tags), so a pull request or any other ref never receives the keys, and only the integration job declares it: no other job (pre-commit, changelog check, release) can read them. The workflow never runs on pull requests. Without the secrets it shows the test job as skipped, with a `SKIPPED` warning. It runs with `WITH_BUDGET=0` (project only, budgets snapshotted and verified unchanged): the sandbox organization already holds its single budget and the API refuses a second one, so the budget path is not exercised by CI either. It runs on release tags, on pushes to `main` that change `*.tf` or `tests/**`, weekly (Monday 03:17 UTC) and on manual dispatch, one run at a time (`concurrency: scaleway-sandbox`), with `tofu` and `scw` downloaded and checksum-verified.

### Running locally

Pass the keys for the command only, from your secret store or `mise.local.toml` (gitignored), never through a committed file:

```sh
SCW_DEFAULT_ORGANIZATION_ID=<organization id> SCW_DEFAULT_PROJECT_ID=<project id> SCW_ACCESS_KEY=<key> SCW_SECRET_KEY=<secret> mise run test-integration
```

`MODE=owner tests/integration/run.sh` runs one mode.

## Known limitations

- Alerts and notifications are read through the provider default organization: run the fixture with `SCW_DEFAULT_ORGANIZATION_ID` set to the organization of the credentials.
- The unit suite cannot set `organization_id` of the `scaleway_account_project` data source (Optional, not Computed in provider 2.93.0): it stays null in the mock, and the organization guard is covered through the project side plus the real negative run of `run.sh`.
- No unit test can prove that a webhook URL is accepted or returned unchanged by the API: only the integration run does.

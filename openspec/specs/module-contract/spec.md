# module-contract Specification

## Purpose
Supported tool and provider versions, input and output contract, what lands in state, and the unit, integration and CI test contract of the module.

## Requirements

### Requirement: Supported tool and provider versions
The module SHALL declare `required_version = ">= 1.11.0"` and the provider `scaleway/scaleway` with version constraint `~> 2.89` in `versions.tf`, the family floor: all three billing resources are present in 2.89.0 and the budget resource exists from 2.77.0. Both OpenTofu and Terraform SHALL accept the module at that floor.

#### Scenario: Older OpenTofu or Terraform
- **WHEN** the module is initialised with OpenTofu or Terraform older than 1.11.0
- **THEN** initialisation fails on the `required_version` constraint

#### Scenario: Provider constraint
- **WHEN** the module is initialised
- **THEN** the `scaleway/scaleway` provider is selected within `~> 2.89`

#### Scenario: Terraform consumer
- **WHEN** the module and each example under `examples/` are initialised with `terraform init -backend=false` and checked with `terraform validate` on Terraform 1.11.0 or later
- **THEN** validation succeeds, exactly as with OpenTofu

### Requirement: No provider or backend configuration
The module SHALL NOT contain a `provider` block or a `backend` block; the caller configures the Scaleway provider. Only the examples and the integration fixture declare a provider, each in its own `providers.tf`.

#### Scenario: Caller owns the provider
- **WHEN** a caller uses the module
- **THEN** the provider configuration comes from the caller, and the module only declares `required_providers`

### Requirement: Inputs, types and defaults
The module SHALL expose 5 inputs, of which only `name` is required: `name` (`string`), `description` (`string`, default `""`), `organization_id` (`string`, default `null`), `budget` (object, default `null`) and `budget_notifications` (map of objects, default `{}`, `sensitive`). No input is typed `any` and every input has a description.

#### Scenario: Only the name set
- **WHEN** the caller sets only `name`
- **THEN** one project is planned and no budget, alert or notification

#### Scenario: Missing name
- **WHEN** the caller omits `name`
- **THEN** the configuration is rejected because the variable has no value

#### Scenario: Wrong type
- **WHEN** the caller passes a string to `budget`
- **THEN** the configuration is rejected with a type error

### Requirement: Outputs
The module SHALL expose `project_id`, `project_name`, `organization_id`, `created_at`, `budget_id` and `budget_alert_ids`. `budget_id` is `null` and `budget_alert_ids` is `{}` without a budget. No output carries a notification recipient.

#### Scenario: Project only
- **WHEN** no budget is configured
- **THEN** `project_id` is the project id, `budget_id` is `null` and `budget_alert_ids` is empty

#### Scenario: Budget with alerts
- **WHEN** a budget with two alerts is configured
- **THEN** `budget_id` is set and `budget_alert_ids` holds one id per alert key

### Requirement: What lands in state
The state SHALL hold the project and budget attributes, thresholds and the notification recipients (email addresses, phone numbers, webhook URLs). The provider has no write-only argument for them, so this is a documented `DEVIATION(terraform-security)`: `budget_notifications` is `sensitive` (masked in plan output), SECURITY.md says the state must be encrypted, and no output exposes a recipient.

#### Scenario: Recipients masked
- **WHEN** a plan includes a webhook URL
- **THEN** the plan output shows `(sensitive value)` for it and no module output carries it

### Requirement: Test contract
The repository SHALL provide a unit suite `tests/main.tftest.hcl` (mock provider) with a rejected-input run per validation, a run per check and asserted outputs, and `examples/minimal` and `examples/complete`, each with its own `providers.tf`.

#### Scenario: Unit suite without an account
- **WHEN** `tofu test` runs
- **THEN** it needs no credential and no network beyond `tofu init`

### Requirement: Integration contract
An integration fixture `tests/integration/` driven by `run.sh` SHALL run modes `owner` and `least` (the latter printing `SKIPPED` without its keys) with throwaway names `tfmod-project-it-<suffix>`: plan, apply, server-side assertions with `scw`, empty second plan, destroy, leftover listing.

#### Scenario: Least keys absent
- **WHEN** `MODE=least tests/integration/run.sh` runs without `SCW_ACCESS_KEY_LEAST`
- **THEN** it prints `SKIPPED` and exits 0

#### Scenario: Interrupted integration run
- **WHEN** the run receives INT or TERM or fails
- **THEN** it destroys what it created, exits non-zero and never reports PASS

### Requirement: CI workflows
The GitHub workflows SHALL run fmt, `validate-opentofu` (including `tofu test`), `validate-examples`, tflint, `security-trivy` and the OpenSpec validation on pull requests and pushes to `main`. The `integration` workflow SHALL never run on pull requests, SHALL use the secrets of the environment `scaleway-sandbox`, SHALL run project only (`WITH_BUDGET=0`) and SHALL skip without the secrets or without `SCW_DEFAULT_ORGANIZATION_ID`.

#### Scenario: Secrets absent
- **WHEN** the `scaleway-sandbox` secrets or `SCW_DEFAULT_ORGANIZATION_ID` are not set
- **THEN** the `integration` workflow prints `SKIPPED` and succeeds

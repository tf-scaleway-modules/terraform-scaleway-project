# budgets Specification

## Purpose
The optional organization-wide billing budget with its alert thresholds and notification targets, their validations and the warnings about risky configurations.

## ADDED Requirements

### Requirement: Optional organization budget
With `budget = null` (default) the module SHALL create no billing resource. With a budget it SHALL create one `scaleway_billing_budget.this` with `consumption_limit` (whole euros, 1 to 1000000) and `enabled` (default `true`).

#### Scenario: No budget
- **WHEN** `budget` is null
- **THEN** no `scaleway_billing_*` resource is planned

#### Scenario: Budget in the project organization
- **WHEN** a budget with `consumption_limit = 100` is set
- **THEN** the budget is planned with the organization of the provider's default project and `enabled = true`

#### Scenario: Limit out of range
- **WHEN** `consumption_limit = 0` or `1.5`
- **THEN** the configuration is rejected

### Requirement: Organization guard
The budget SHALL use the organization of the provider's default project and the module SHALL refuse (fail closed) a project in another organization, because the provider reads alerts and notifications back through its default organization.

#### Scenario: Organization mismatch
- **WHEN** `organization_id` is set to an organization other than the one of the provider's default project, or the created project is in another organization
- **THEN** the plan (respectively the apply, before the budget is created) fails on a precondition of the budget

#### Scenario: Guard silent without a budget
- **WHEN** `budget` is null and `organization_id` is any UUID
- **THEN** no organization precondition applies

### Requirement: Organization-wide budget documentation
The documentation SHALL state that a Scaleway budget covers the whole organization, not the project, that the API allows one budget per organization, that one module instance owns it, and that removing `budget` deletes it.

#### Scenario: README and input description
- **WHEN** a reader opens the README or the `budget` input description
- **THEN** both state the organization scope, the one-budget limit (`budget_single_per_organization`) and the deletion on removal

### Requirement: Verification status is stated
For v1.0.0 the budget, alert and notification path SHALL be documented (README, SECURITY.md, TESTING.md, the `budget` input description and the compatibility table) as covered by unit tests only and not exercised against the real API, because the organization used for the release tests already held its single budget.

#### Scenario: Compatibility table
- **WHEN** a reader checks the compatibility table of the README
- **THEN** it records the project-only real runs and says the budget path was not applied

### Requirement: Alert thresholds
`budget.alerts` SHALL be a map keyed by a non-empty label whose value holds an integer `threshold` from 1 to 100 (percentage of the limit); thresholds SHALL be unique across the map. One `scaleway_billing_budget_alert` is created per key.

#### Scenario: Two alerts
- **WHEN** alerts `warn = 80` and `critical = 100` are set
- **THEN** two alerts are planned and `budget_alert_ids` has keys `warn` and `critical`

#### Scenario: Invalid threshold
- **WHEN** a threshold is `0`, `101` or `50.5`
- **THEN** the configuration is rejected

#### Scenario: Duplicate thresholds
- **WHEN** two alerts both use `80`
- **THEN** the configuration is rejected

### Requirement: Notification targets
`budget_notifications` SHALL be a sensitive map whose entries name an existing alert key (`alert`) and hold sets `email_addresses`, `sms_phone_numbers` and `webhook_urls` (default empty), at least one non-empty. One notification resource SHALL be created per entry and per kind with recipients, because the API takes one kind per notification. A notification requires a budget.

#### Scenario: Email and webhook on one alert
- **WHEN** one entry sets one email and one webhook for alert `warn`
- **THEN** two notification resources are planned for that alert and no output exposes the recipients

#### Scenario: Unknown alert
- **WHEN** an entry references an alert key that is not in `budget.alerts`, or `budget` is null
- **THEN** the configuration is rejected

#### Scenario: No recipient
- **WHEN** an entry has three empty sets
- **THEN** the configuration is rejected

### Requirement: Recipient formats
Emails SHALL look like addresses, phone numbers SHALL be E.164 (`+` and 7 to 15 digits) and webhook URLs SHALL start with `https://`.

#### Scenario: Bad recipient

- **WHEN** an email has no `@`, a phone has no `+` prefix, or a webhook URL is `http://...`
- **THEN** the configuration is rejected

### Requirement: Warning checks
The module SHALL raise the check `budget_disabled` when a budget exists with `enabled = false` and the check `alert_without_notification` when an alert has no entry in `budget_notifications`. Checks warn and never block the plan.

#### Scenario: Disabled budget
- **WHEN** `budget.enabled = false`
- **THEN** the plan raises `budget_disabled`

#### Scenario: Silent alert
- **WHEN** alert `warn` has no notification entry
- **THEN** the plan raises `alert_without_notification`

#### Scenario: Clean configuration
- **WHEN** the budget is enabled and every alert has a notification
- **THEN** no check warns

### Requirement: Stable second plan
After apply, a second plan SHALL be empty: limits and thresholds are integers, recipients are sets, `enabled` is always sent.

#### Scenario: Second plan
- **WHEN** the module with a budget, two alerts and a webhook notification is applied twice
- **THEN** the second plan reports no change

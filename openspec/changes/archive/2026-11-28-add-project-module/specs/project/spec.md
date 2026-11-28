# project Specification

## Purpose
The single Scaleway project created by the module: its name, description and organization, its data-safe destruction and its composition with the IAM module.

## ADDED Requirements

### Requirement: One project
The module SHALL create exactly one `scaleway_account_project` named `this`, with `name`, `description` and `organization_id` (`null` uses the organization of the provider credentials and reads it back, no diff). The module SHALL NOT set `delete_with_resources`.

#### Scenario: Minimal project
- **WHEN** the caller sets `name = "team-a"`
- **THEN** a project named `team-a` with an empty description is planned and a second plan is empty after apply

#### Scenario: Organization change
- **WHEN** the caller changes `organization_id` of an existing project
- **THEN** the plan shows the project replaced (`forces replacement`), documented in the README

### Requirement: Name validation
`name` SHALL start with a letter, contain only letters, digits and hyphens, be 1 to 63 characters long and SHALL NOT be `default` (any case), so the module never claims the default project.

#### Scenario: Invalid characters
- **WHEN** `name = "team a!"`
- **THEN** the configuration is rejected by the `name` validation

#### Scenario: Default name
- **WHEN** `name = "Default"`
- **THEN** the configuration is rejected with a message that the default project is not managed by this module

### Requirement: Description and organization validation
`description` SHALL be at most 255 characters and `organization_id` SHALL be `null` or a UUID.

#### Scenario: Long description
- **WHEN** `description` has 256 characters
- **THEN** the configuration is rejected

#### Scenario: Invalid organization
- **WHEN** `organization_id = "not-a-uuid"`
- **THEN** the configuration is rejected

### Requirement: Data-safe destruction
Destroying the module SHALL fail on a project that still contains resources (the module never deletes resources it does not own) and SHALL delete an empty project, which is irreversible. The README and SECURITY.md SHALL document this, that `lifecycle.prevent_destroy` cannot be driven by a variable (`DEVIATION(terraform-security)`) and how a caller guards a production project, and that the default project must never be imported into the module.

#### Scenario: Non-empty project
- **WHEN** `tofu destroy` runs while the project holds a resource
- **THEN** the provider reports the project as still in use and the project is kept

### Requirement: Composition with IAM
The module SHALL NOT create IAM resources; its `project_id` output SHALL be usable as the project scope of the `scaleway-iam` module, shown in the README.

#### Scenario: Project id output
- **WHEN** the project is created
- **THEN** `project_id` equals the id of the project and can be passed to another module

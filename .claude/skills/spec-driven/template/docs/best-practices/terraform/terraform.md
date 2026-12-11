---
type: Rulebook
title: Terraform best practices
description: "Terraform for coding agents: HashiCorp's style guide, module design, version pinning, state, secrets, validation, refactoring and tests."
sources:
  - id: tf-style
    resource: https://developer.hashicorp.com/terraform/language/style
    title: Style Guide
  - id: tf-modules
    resource: https://developer.hashicorp.com/terraform/language/modules/develop
    title: Creating Modules
  - id: tf-module-structure
    resource: https://developer.hashicorp.com/terraform/language/modules/develop/structure
    title: Standard Module Structure
  - id: tf-module-composition
    resource: https://developer.hashicorp.com/terraform/language/modules/develop/composition
    title: Module Composition
  - id: tf-version-constraints
    resource: https://developer.hashicorp.com/terraform/language/expressions/version-constraints
    title: Version constraints
  - id: tf-lock-file
    resource: https://developer.hashicorp.com/terraform/language/files/dependency-lock
    title: Dependency Lock File
  - id: tf-variables
    resource: https://developer.hashicorp.com/terraform/language/values/variables
    title: Use input variables to add module arguments
  - id: tf-variable-block
    resource: https://developer.hashicorp.com/terraform/language/block/variable
    title: variable block reference
  - id: tf-output-block
    resource: https://developer.hashicorp.com/terraform/language/block/output
    title: output block reference
  - id: tf-remote-state
    resource: https://developer.hashicorp.com/terraform/language/state/remote
    title: "State: Remote Storage"
  - id: tf-state-locking
    resource: https://developer.hashicorp.com/terraform/language/state/locking
    title: "State: Locking"
  - id: tf-backend-s3
    resource: https://developer.hashicorp.com/terraform/language/backend/s3
    title: "Backend Type: s3"
  - id: tf-sensitive
    resource: https://developer.hashicorp.com/terraform/language/manage-sensitive-data
    title: Manage sensitive data in your configuration
  - id: tf-write-only
    resource: https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only
    title: Use temporary write-only arguments
  - id: tf-validate
    resource: https://developer.hashicorp.com/terraform/language/validate
    title: Validate your configuration
  - id: tf-refactoring
    resource: https://developer.hashicorp.com/terraform/language/modules/develop/refactoring
    title: Refactor modules
  - id: tf-import
    resource: https://developer.hashicorp.com/terraform/language/import
    title: Import resources overview
  - id: tf-tests
    resource: https://developer.hashicorp.com/terraform/language/tests
    title: Tests
  - id: tf-module-providers
    resource: https://developer.hashicorp.com/terraform/language/modules/develop/providers
    title: Providers Within Modules
  - id: tf-backend
    resource: https://developer.hashicorp.com/terraform/language/backend
    title: Backend block configuration overview
  - id: tf-changelog-1-10
    resource: https://github.com/hashicorp/terraform/blob/v1.10/CHANGELOG.md
    title: Terraform v1.10 CHANGELOG
  - id: tf-changelog-1-11
    resource: https://github.com/hashicorp/terraform/blob/v1.11/CHANGELOG.md
    title: Terraform v1.11 CHANGELOG
  - id: tf-changelog-1-15
    resource: https://github.com/hashicorp/terraform/blob/v1.15/CHANGELOG.md
    title: Terraform v1.15 CHANGELOG
stale_after: 2027-12-11T00:00:00Z
---
# Terraform Best Practices — Agent Reference

> Token-efficient rulebook for LLM coding agents writing or refactoring Terraform configuration (HCL, Terraform 1.x). Distilled from HashiCorp's own documentation: the Terraform style guide[^tf-style], the module-development guide[^tf-modules], and the language reference pages each section cites. Each section is self-contained; load only the sections the task needs. Rules are imperative; ✅ = do, 🔴 = don't.

## How to use this doc
- Find the relevant section ID(s) in the Index below and read only those. Sections cross-link by ID (e.g. "see §6").
- When a rule conflicts with existing code, follow the rule unless the user says otherwise, and flag the conflict.
- **A rule tagged with a version (e.g. "v1.10+") applies only when the *lowest* version the configuration's `required_version` admits is at least that version** — `>= 1.5` admits 1.15, but a caller on 1.9 is still allowed, so a v1.10+ feature would break it. Read the `terraform` block before using the feature. If the floor is older, either raise it as a deliberate, reviewed change or do without; in a reusable module, raising the floor is a breaking change for its callers. "Below vN" in a rule means a floor below vN.
- **OpenTofu projects:** this doc cites Terraform's documentation, and OpenTofu's version numbers are its own. Before relying on any version-tagged feature, confirm in OpenTofu's documentation that the project's OpenTofu floor supports it, and expect small differences in the other direction too (§9 has one).
- This doc governs the Terraform layer only. What a resource *is* (a Lambda's shape, a container image) lives in that domain's rulebook — route through `best-practices/INDEX.md`.

## Index
- **§1 Formatting & validation** — `fmt`, `validate`, a linter, comment style.
- **§2 Files & naming** — the standard file names; naming resources, variables, outputs and locals.
- **§3 Block layout** — indentation, alignment, argument and meta-argument order, block order.
- **§4 Variables, outputs & locals** — type and description on everything; nullable; when to expose a variable.
- **§5 Providers** — one file, a default configuration, aliases.
- **§6 Version pinning & the lock file** — `~>` in root modules, `>=` in reusable ones, commit `.terraform.lock.hcl`.
- **§7 Modules** — when to write one, standard structure, flat composition, dependency inversion.
- **§8 count & for_each** — which to use, conditional creation.
- **§9 State** — remote, locked, encrypted, never shared whole; the S3 backend.
- **§10 Secrets & sensitive values** — what `sensitive` does not do; `ephemeral` and write-only arguments.
- **§11 Validation & checks** — validation, preconditions, postconditions, check blocks — which for what.
- **§12 Refactoring & import** — `moved` blocks, `import` blocks.
- **§13 Testing** — `terraform test`, plan-mode unit tests, mocks.
- **§14 Repository, environments & workflow** — what to commit, one state per environment, repo boundaries.

---

## §1 Formatting & validation
- ✅ Run `terraform fmt` and `terraform validate` before every commit; a Git pre-commit hook or a CI step is the place for both.[^tf-style]
- ✅ `terraform fmt` formats only the current directory by default — run `terraform fmt -recursive` when modules live in subdirectories.[^tf-style]
- ✅ `terraform validate` is safe to run often. It does **not** check provider-specific argument values, so a clean `validate` is not a clean `plan`.[^tf-style]
- ✅ Terraform has no built-in linter; use TFLint (or the project's configured linter) for the organization's rules.[^tf-style]
- ✅ Comment with `#`, for single and multi-line comments. 🔴 Not `//` or `/* */` — supported for backward compatibility, not idiomatic.[^tf-style]

## §2 Files & naming
- ✅ Use the standard file names[^tf-style]:

  | File | Holds |
  |---|---|
  | `terraform.tf` | a `terraform` block with `required_version` and `required_providers` (§6) |
  | `providers.tf` | every `provider` block — **root modules only** (§5) |
  | `backend.tf` | a second `terraform` block holding only the `backend` (§9); a configuration may have several `terraform` blocks |
  | `main.tf` | resources and data sources (and nested module calls) |
  | `variables.tf` | every `variable`, alphabetical |
  | `outputs.tf` | every `output`, alphabetical |
  | `locals.tf` | locals referenced from more than one file |
  | `override.tf` | overrides — sparingly, with a comment on the original definition |

- ✅ As `main.tf` grows, split it into files by concern (`network.tf`, `storage.tf`, `compute.tf`). Whatever the split, a maintainer must find any resource or data block immediately.[^tf-style]
- ✅ Resource names are **nouns**, words separated by underscores, and **do not repeat the resource type**; quote type and name.[^tf-style] ✅ `resource "aws_instance" "web_api"`. 🔴 `resource "aws_instance" "aws_instance_web"`, 🔴 `"web-api"`.
- ✅ Variables, outputs and locals: unique, descriptive nouns, words separated by underscores.[^tf-style]

## §3 Block layout
- ✅ Indent two spaces per nesting level. Align the `=` of consecutive single-line arguments at the same level.[^tf-style]
- ✅ Inside a block, arguments first, then nested blocks, one blank line between the groups.[^tf-style]
- ✅ Resource argument order[^tf-style]:
  1. `count` or `for_each`
  2. resource-specific non-block arguments
  3. resource-specific block arguments
  4. `lifecycle`, if needed
  5. `depends_on`, if needed

  Separate the meta-arguments from the rest with a blank line.
- ✅ One blank line between top-level blocks. Nested blocks of the same type that belong together (several `provisioner` blocks) need no blank line between them.[^tf-style]
- 🔴 Don't interleave blocks of different types unless they form a semantic family (e.g. `root_block_device`, `ebs_block_device`, `ephemeral_block_device`).[^tf-style]
- ✅ Order top-level blocks so the file builds on itself: data sources before the resources that reference them, and a resource after the resources it references.[^tf-style]

## §4 Variables, outputs & locals
- ✅ Every variable has a `type` and a `description`; an optional variable has a reasonable `default`.[^tf-style] Argument order: `type`, `description`, `default`, `sensitive`, then `validation` blocks.[^tf-style]
- ✅ Expose a variable only for a value that changes between deployments. Variables for everything make the configuration harder to read.[^tf-style]
- ✅ Prefer a precise type over `any`: with no `type`, a variable accepts any value.[^tf-variable-block] For a structured input, use an `object({...})` naming only the attributes the module needs (§7).[^tf-module-composition]
- ✅ `nullable` defaults to `true`, which lets a caller pass `null` and **override the default**. Set `nullable = false` on any variable for which null is never a valid value.[^tf-variable-block]
- ✅ Give every output a `description`, and a `type` constraint (v1.15+); order `type`, `description`, `value`, `sensitive`.[^tf-style][^tf-output-block][^tf-changelog-1-15] Below v1.15 an output takes no `type` — omit it. Most reusable modules have a floor below v1.15 (§6), so they omit it.
- ✅ Use `locals` sparingly. A local used in several files goes in `locals.tf`; otherwise at the top of the file that uses it.[^tf-style]
- ✅ Root-module values, highest precedence first: `-var`/`-var-file` (and HCP Terraform variables), `*.auto.tfvars` in lexical order, `terraform.tfvars.json`, `terraform.tfvars`, `TF_VAR_*` environment variables, then the `default`. Use a variable definition file rather than flags or environment variables for complex values.[^tf-variables]
- 🔴 Never commit a `.tfvars` file that carries a secret (§14).[^tf-variables]

## §5 Providers
This section is for **root modules**. A reusable module configures no providers at all — see the last bullet.

- ✅ Define every provider configuration in one file, always including a **default** (un-aliased) configuration, defined first.[^tf-style]
- ✅ In an aliased provider block, `alias` is the first argument. Select an instance with the `provider` meta-argument on a resource and the `providers` meta-argument on a module call.[^tf-style]
- 🔴 **No `provider` block in a module meant to be called by others** (its `examples/` and its `.tftest.hcl` files are callers, and may configure providers). It declares what it needs in `required_providers` (a `>=` minimum, §6), declares any extra configuration names with `configuration_aliases`, and receives aliased configurations from the caller's `providers = { … }` map — they are never inherited automatically. A module that contains provider configurations cannot be called with `count`, `for_each` or `depends_on`.[^tf-module-providers]
- 🔴 Never put credentials in a provider block. Supply them through the provider's environment variables, dynamic provider credentials, or a secrets manager (§10).[^tf-style]

## §6 Version pinning & the lock file
- ✅ Pin Terraform, provider and module versions.[^tf-style] One `terraform` block in `terraform.tf` carries `required_version` and `required_providers`.[^tf-style]
- ✅ **Root modules** bound each provider above and below with `~>`. **Reusable modules** constrain only the minimum (`>=`) Terraform and provider versions, so callers can upgrade freely.[^tf-version-constraints]
- ✅ Know what `~>` admits: only the right-most component may increment — `~> 1.0.4` allows `1.0.10` but not `1.1.0`; `~> 1.1` allows `1.10` but not `2.0`. A pre-release (`1.2.0-beta`) matches only an exact constraint.[^tf-version-constraints]
- ✅ Pin a third-party module that underpins your infrastructure to an exact version, so updates land when you choose; use a range only for modules your organization releases with semantic-versioning discipline.[^tf-version-constraints] The `version` argument applies to registry modules only — Terraform ignores it for a local path.[^tf-style]
- ✅ **Commit `.terraform.lock.hcl`** (Terraform 0.14+) so dependency changes go through review. It is per configuration, written by `terraform init` in the root module's directory.[^tf-lock-file]
- ✅ The lock file records **providers only**. Terraform always takes the newest module version a constraint admits, so pin a module exactly if it must not move.[^tf-lock-file]
- ✅ Upgrade providers deliberately with `terraform init -upgrade`, then review and commit the lock-file diff.[^tf-lock-file]
- ✅ When providers install from a filesystem or network mirror, the lock file records checksums for the current platform only — run `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 …` for every platform that runs Terraform (CI and laptops).[^tf-lock-file]

## §7 Modules
- ✅ **Write a module only when it raises the level of abstraction** — a new architectural concept built from several resource types. Over-using modules makes configuration harder to understand.[^tf-modules]
- 🔴 No thin wrapper around a single resource type. If the module is hard to name differently from its main resource, use the resource directly.[^tf-modules]
- ✅ **Keep the tree flat:** usually one level of child modules, composed in the root module with expressions (`module.network.vpc_id`). Nested modules should not call each other into a deep tree.[^tf-module-composition][^tf-module-structure]
- ✅ **Dependency inversion:** a module receives what it depends on (VPC and subnet IDs) as input variables rather than creating it. Keep modules small.[^tf-module-composition]
- 🔴 No module that detects whether an object exists and creates it if not. Accept the object as an input (an `object` type with only the attributes needed) and let the caller pass a managed resource or a data source.[^tf-module-composition]
- ✅ Document what a module assumes and guarantees, and enforce it with `validation` and `precondition` blocks (§11).[^tf-module-composition]
- ✅ Standard structure for a reusable module[^tf-module-structure]:
  - `main.tf`, `variables.tf` and `outputs.tf` at the root, even if empty, plus a `README.md` — and always a `LICENSE`, even one that is not open source.
  - Every variable and output carries a one- or two-sentence description.
  - Nested modules under `modules/`, called with relative paths (`./modules/consul-cluster`). A nested module with a README is for external use; one without is internal.
  - Examples under `examples/`, whose `source` is the address an external caller would use, not a relative path.
- ✅ Local modules live at `./modules/<module_name>`. Prefer a registry (with versions) where one is available; name a registry module's repository `terraform-<PROVIDER>-<NAME>`.[^tf-style]
- ✅ A **data-only** module (data sources, no resources) is worth writing only when it adds abstraction over how data is fetched.[^tf-module-composition]

## §8 count & for_each
- ✅ `count` when the instances are nearly identical; `for_each` when some arguments need distinct values that cannot be derived from an integer.[^tf-style]
- ✅ Conditional creation: `count = var.enable_metrics ? 1 : 0`.[^tf-style]
- ✅ Use meta-arguments in moderation, and comment any whose effect is not obvious.[^tf-style]
- ✅ Adding `count` or `for_each` to a resource that already exists changes its address — write a `moved` block (§12).[^tf-refactoring]

## §9 State
- ✅ **Use remote state** for anything more than one person or pipeline touches. Local state is a plaintext file on disk, and with it only one person can run Terraform at a time.[^tf-remote-state][^tf-sensitive]
- ✅ Treat state as a secret: store it remotely, encrypted at rest, behind access controls, with audit logging of access.[^tf-sensitive]
- ✅ Use a backend that **locks**. 🔴 Don't pass `-lock=false` — HashiCorp does not recommend it. Use `terraform force-unlock <LOCK_ID>` only to release your own lock after automatic unlocking failed.[^tf-state-locking]
- ✅ Avoid sharing whole state files between configurations; read another configuration's values through provider data sources (or `tfe_outputs` on HCP Terraform).[^tf-style]
- ✅ **S3 backend:**
  - Locking is opt-in: set `use_lockfile = true` (S3-native locking; it defaults to `false`).[^tf-backend-s3] It first shipped in v1.10 and became generally available in v1.11.[^tf-changelog-1-10][^tf-changelog-1-11]
  - Pick by the floor (see *How to use*):
    - **v1.11+:** `use_lockfile = true` alone. 🔴 DynamoDB-based locking (`dynamodb_table`) is **deprecated** — don't add it to a new backend; during a migration, both may be set at once.[^tf-backend-s3][^tf-changelog-1-11]
    - **v1.10:** S3-native locking exists but became generally available only in v1.11[^tf-changelog-1-11]; with both set, locks are taken from both sources.[^tf-changelog-1-10] Set both `use_lockfile = true` and `dynamodb_table` (the template's own recommendation).
    - **Below v1.10:** `dynamodb_table` is the only S3 locking there is — use it rather than run unlocked.[^tf-changelog-1-10]
  - Set `encrypt = true`, and enable versioning on the bucket.[^tf-backend-s3]
  - Supply credentials through environment variables. Credentials hard-coded or passed with `-backend-config` are written to the `.terraform` directory and to plan files.[^tf-backend-s3]
- 🔴 **A `backend` block cannot refer to variables, locals or data-source attributes** — Terraform rejects `bucket = var.state_bucket`. Write literal values, or leave arguments out (a *partial configuration*) and supply them at `terraform init` with `-backend-config=<file>`; don't pass secrets as `-backend-config="KEY=VALUE"`, which lands in shell history.[^tf-backend] (OpenTofu relaxes this; a Terraform project may not rely on it.)

## §10 Secrets & sensitive values
- ✅ `sensitive = true` (v0.15+) on a variable or output **only redacts** it from CLI output and the HCP Terraform UI; expressions that use it are redacted too.[^tf-sensitive]
- 🔴 Don't treat `sensitive` as protection: the value is still stored in plaintext in state and in plan files, and `terraform output -json` or `-raw` prints it.[^tf-sensitive]
- ✅ To keep a secret **out of state and plan**, mark the variable (or child-module output) `ephemeral = true` (v1.10+), together with `sensitive = true`.[^tf-sensitive]
  - An ephemeral value may be referenced only from locals, other ephemeral variables, ephemeral child-module outputs, write-only arguments, `ephemeral` blocks, provider configuration, and provisioner and connection blocks.
  - 🔴 A **root** module output cannot be ephemeral.
- ✅ Generate or fetch a secret with an `ephemeral` resource block (v1.10+), and pass it to a **write-only argument** (v1.11+), which is never stored in state or plan. Write-only arguments are conventionally suffixed `_wo` (the AWS provider's `password_wo`), but the names are provider-specific.[^tf-sensitive][^tf-write-only]
- ✅ Terraform cannot see a write-only value change. To push a new value, **increment** its paired version argument (e.g. `password_wo_version`).[^tf-write-only]
- ✅ Ephemeral resources and write-only arguments are provider-specific — check the provider's registry page before designing on one.[^tf-sensitive]
- ✅ Provider credentials come from provider-specific environment variables, dynamic provider credentials, or a secrets manager — never long-lived static credentials in code. A value read from a secrets manager through an ordinary data source still lands in state in plaintext.[^tf-style]

## §11 Validation & checks
Each mechanism has a job; pick by what fails and when[^tf-validate]:

| Mechanism | Since | Runs | On failure | Use for |
|---|---|---|---|---|
| `validation` in a `variable` | v0.13 | before the plan | blocks | input format and range |
| `precondition` (in a resource's or data source's `lifecycle`, or in an `output`) | v1.2 | while planning | blocks | assumptions, checked before the object is created |
| `postcondition` in `lifecycle` | v1.2 | after plan/apply of that object | halts downstream; does **not** undo what already happened | guarantees about what was created |
| `check` block | v1.5 | last step of plan/apply | warns, continues | ongoing conditions outside Terraform's control |

- ✅ Every one of them carries an `error_message`.[^tf-validate]
- ✅ Add a `validation` block only when a variable has a genuinely restrictive requirement.[^tf-style]
- ✅ These check the **infrastructure**; they are not tests of the configuration's logic (§13).[^tf-style]

## §12 Refactoring & import
- ✅ **Rename or move with a `moved` block** (v1.1+). Without it, Terraform destroys the object at the old address and creates a new one.[^tf-refactoring]

  ```hcl
  moved {
    from = aws_instance.a
    to   = aws_instance.b
  }
  ```

- ✅ Write the `moved` block explicitly even where Terraform would infer the move (adding `count` to a resource).[^tf-refactoring]
- ✅ Keep historical `moved` blocks, chaining them (`a → b`, then `b → c`). Removing one from a shared module is a breaking change; in a private module it is safe only once every user has applied the new version.[^tf-refactoring]
- 🔴 A `moved` block cannot turn a managed resource into a data source, and a module may move only its own objects and its children's.[^tf-refactoring]
- ✅ **Import with an `import` block** plus a `resource` block at the matching address, then `terraform apply`. To draft the resource block, run `terraform plan -generate-config-out=<file>` and review what it writes.[^tf-import]

## §13 Testing
- ✅ Write tests for modules with `terraform test` (v1.6+), in files ending `.tftest.hcl`, and run them as a pre-merge or CI step.[^tf-tests][^tf-style]
- ✅ A `run` block defaults to `command = apply`, which **creates real infrastructure**. Use `command = plan` for unit-style tests that create nothing; reserve `apply` runs for integration tests with an account and a budget for them.[^tf-tests]
- ✅ Mock providers (v1.7+) to exercise logic without creating infrastructure.[^tf-tests]
- ✅ Assert with an `assert` block — `condition` and `error_message`, one argument per line (a single-line block may hold only one argument). Use `expect_failures` to prove a validation or precondition fires — mainly with `command = plan`, since under `apply` a planning failure fails the run.[^tf-tests]
- 🔴 Don't switch provider configurations between `apply` runs in one file: resources one created may be unusable by the other.[^tf-tests]

## §14 Repository, environments & workflow
- ✅ **Commit:** all `.tf` files, `.terraform.lock.hcl`, `.gitignore`, and a `README.md` describing the configuration, its inputs and its outputs.[^tf-style]
- 🔴 **Never commit:** `terraform.tfstate` or `terraform.tfstate.*`, `.terraform.tfstate.lock.info`, the `.terraform/` directory, saved plan files (`-out`), or `.tfvars` files that carry secrets. Put them in `.gitignore`.[^tf-style]
- ✅ `main` is the source of truth for every environment; work on short-lived branches merged by pull request.[^tf-style]
- ✅ **One state per environment.** Without HCP Terraform, use a directory per environment (`dev`, `staging`, `prod`), each with its own `backend.tf` (literal values or a partial configuration, §9) and `variables.tf`, calling shared local modules. With HCP Terraform, use a workspace per environment, and split a large codebase across several workspaces to keep state small.[^tf-style]
- ✅ Keep infrastructure configuration apart from module code; give a widely shared module its own repository so it is versioned on its own. Group configuration into repositories of related resources to limit the blast radius of a failure. A monorepo works only if CI plans just the directories that changed.[^tf-style]
- ✅ Read the plan before every apply, and apply the plan that was reviewed — a saved plan file, never committed. (This one is the template's own rule, not a HashiCorp citation.)

---

## Sources

[^tf-style]: Style Guide
[^tf-modules]: Creating Modules
[^tf-module-structure]: Standard Module Structure
[^tf-module-composition]: Module Composition
[^tf-version-constraints]: Version constraints
[^tf-lock-file]: Dependency Lock File
[^tf-variables]: Use input variables to add module arguments
[^tf-variable-block]: variable block reference
[^tf-output-block]: output block reference
[^tf-remote-state]: State: Remote Storage
[^tf-state-locking]: State: Locking
[^tf-backend-s3]: Backend Type: s3
[^tf-sensitive]: Manage sensitive data in your configuration
[^tf-write-only]: Use temporary write-only arguments
[^tf-validate]: Validate your configuration
[^tf-refactoring]: Refactor modules
[^tf-import]: Import resources overview
[^tf-tests]: Tests
[^tf-module-providers]: Providers Within Modules
[^tf-backend]: Backend block configuration overview
[^tf-changelog-1-10]: Terraform v1.10 CHANGELOG
[^tf-changelog-1-11]: Terraform v1.11 CHANGELOG
[^tf-changelog-1-15]: Terraform v1.15 CHANGELOG

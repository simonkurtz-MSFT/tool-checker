# Contributing to Tool Checker

Thank you for improving Tool Checker. Contributions should keep checks safe,
predictable, and usable on the platforms they claim to support.

## Before you start

- Use PowerShell 7 or later to run Tool Checker. The test suite requires
  PowerShell 7.4 or later and [Pester](https://pester.dev/) 6.2.0.
- Do not include credentials, private registry URLs, or other secrets in issues,
  tests, configuration, or command output.
- Open a Tool Catalog Addition issue before adding a new tool so its release
  source, platform support, and update behavior can be reviewed.

Install the pinned test dependency from a registered PowerShell repository:

```powershell
Install-PSResource -RequiredResourceFile ./RequiredResources.psd1 -Scope CurrentUser
```

## Add a tool catalog entry

Prefer a `standard` entry in [tool-checker.json](tool-checker.json). Standard
entries use the shared command detection, version parsing, release lookup, and
update framework. Use a `custom` entry only when that framework cannot model
the tool, such as a tool that manages several installed release channels.

1. Choose a stable catalog ID made of lowercase letters, numbers, and hyphens.
2. Add a unique human-readable `Name` and the fields required for the selected
   check type. See the [usage and configuration reference](docs/reference.md#configuration).
3. Use an authoritative release API or package registry for `ApiUrl` and link
   to official release notes when available.
4. Provide non-interactive install and update commands for each supported OS
   and architecture. Omit unsupported platform keys instead of adding commands
   that have not been verified.
   Set `InstallUnattended` and `UpdateUnattended` to describe each operation
   separately, using `WindowsInstallUnattended` / `WindowsUpdateUnattended` when
   needed. Use `false` (also the default) if input, agreements, sudo credentials,
   or elevation prompts may be required; silent installer flags alone do not
   guarantee unattended execution. These flags prioritize interactive bulk actions
   and gate `-Unattended` execution; they do not suppress prompts or authorize
   registry repairs and duplicate cleanup.
   Optional `InstallMethods` and `UpdateMethods` replace the respective legacy
   command for matching platforms and try up to five methods in array order.
   Declare each method's executor and unattended safety independently; a chain
   is unattended-safe only when every applicable method explicitly is. Use
   fallbacks only when retrying after a failed method is safe.
   Methods inherit planned action arguments; method-specific values override
   them. Use `{command}` to retain a dynamically planned command. An executor
   that verifies an installation independently may return `VerifiedVersion`
   alongside `Output` and `ExitCode` for side-by-side installation verification.
   Set `InstallMayRequireTerminalRestart` when installation may require a PATH
   update or a new terminal; use `WindowsInstallMayRequireTerminalRestart` for a
   Windows-specific override. For updates that may change command resolution,
   opt in separately with `UpdateMayRequireTerminalRestart` or
   `WindowsUpdateMayRequireTerminalRestart`. Omitted values default to `false`.
5. Set `ProductionReleasesOnly` deliberately. Keep it enabled unless users are
   expected to track prerelease versions.
6. Add or update focused Pester coverage. Put new custom checks in
   a file directly under `tools/` and declare its filename with `ToolFile`,
   starting from the tool-specific template below.
7. Update the catalog ID list in the [reference](docs/reference.md#tool-selection-and-registry-policy)
   and any affected [README](README.md) descriptions. When adding or removing a tool, keep the example
   selection in [.env.example](.env.example) aligned with the catalog. If a
   local `.env` exists, ask its owner whether to update their selection; do not
   change it without approval.

When proposing a tool, include sanitized examples of its installed-version
output and upstream release response. The configured parser must extract a
version that Tool Checker can compare consistently.

### Catalog schema

[tool-checker.schema.json](tool-checker.schema.json) defines the catalog's authoring
contract. The catalog's relative `$schema` reference enables VS Code completion,
hover descriptions, and validation without additional editor configuration.
Keep the catalog strict JSON and update the schema and
[infra/tests/schema.Tests.ps1](infra/tests/schema.Tests.ps1) whenever adding or changing fields.
Unknown properties are rejected to catch spelling mistakes; new custom-tool
properties must be declared in the schema as well.

Validate locally with PowerShell's built-in validator:

```powershell
Get-Content ./tool-checker.json -Raw | Test-Json -SchemaFile ./tool-checker.schema.json
Invoke-Pester ./infra/tests/schema.Tests.ps1
```

The schema validates structure, types, supported values, filenames, and check-type
requirements. Defaults are annotations; the configuration reader still applies them.
It does not load definitions or execute commands. Runtime validation remains responsible
for file existence, unique display names, declared package-manager dependencies,
custom `RequiredProperties`, and available entry points. Schema validation is an
editor/test gate, not a new startup dependency. JSON property names use the exact
catalog casing, including lowercase `enabled`.

## Tool-specific file template

Keep cooldown policy in the catalog: `settings.CooldownDays` supplies the default
and `settings.MaximumCooldownDays` supplies the maximum. Both are required; do not
add script fallbacks or upper-bound constants. Runtime `-CooldownDays` overrides a
tool's optional `CooldownDays`, which overrides the catalog default.
The configuration reader validates all values against the catalog maximum through
`Assert-CooldownDays`, including catalog values overridden at runtime. The schema
validates types; cross-field upper bounds are enforced at runtime.
Use each configuration's resolved `CooldownDays` in tools and workers.
Cover alternate catalog defaults and maxima, zero overrides, and worker propagation.

For dated candidates, call `Set-ToolReleaseInformation` before registering updates.
`Register-ToolUpdate` rejects rows marked non-installable, keeping cooldown-blocked
releases out of both interactive and automatic updates.

Use [tools/_tool-template.ps1](tools/_tool-template.ps1) when extracting or adding
tool-unique behavior. Prefer `tools/<catalog-id>.ps1` and explicitly set
`"ToolFile": "<catalog-id>.ps1"` in its catalog entry. Filenames may differ from
catalog IDs; the loader never infers them. Keep specialized checks, parsing, refresh handlers, and
action routines together; keep orchestration in
[tool-checker.ps1](tool-checker.ps1) and shared registry behavior in
[infra/registry.ps1](infra/registry.ps1). Shared console rendering belongs in
[infra/output.ps1](infra/output.ps1), and configuration handling belongs in
[infra/configuration.ps1](infra/configuration.ps1). Standard entries without specialized
behavior do not need a tool file.

Give each script a concise purpose comment. Explain non-obvious parsing assumptions,
state ownership, scope/worker boundaries, eligibility decisions, and action side
effects beside the relevant code. Avoid line-by-line narration and keep comments
current when behavior moves. Keep catalog field explanations in the configuration
reference rather than adding comments to strict JSON.

The template is scaffolding, not a registered tool. After catalog selection and
defaults, the main script registers functions only from declared `ToolFile` files
for selected, enabled entries, in catalog-ID order. `ToolFile` must be a .ps1
filename directly under `tools/`, not a path or the template. Invalid filenames
and missing declared files fail startup. Registry keys remain catalog IDs.
Unselected, disabled, undeclared, and template files are not loaded. Omit
`ToolFile` when no specialized file is needed. Standard tools without a file
continue through the shared framework. Files must define functions only.
Parallel workers receive the same per-tool definition registry, so
tool-local helpers do not need separate dependency-list entries. Shared worker
helpers in the explicitly loaded infrastructure files still belong in the
`Get-ParallelCheckFunctionBlock` allowlist; the worker definition closure tests in
[infra/tests/architecture.Tests.ps1](infra/tests/architecture.Tests.ps1) report any
infrastructure helper a checker reaches that the allowlist omits.

Use the same public names in every tool file: `Test-Tool`, `Refresh-ToolStatus`,
`Invoke-ToolInstall`, `Invoke-ToolUpdate`, `Get-ToolOutcome`, and `Compare-ToolVersions`. Implement only the entry points the
tool needs, in a `#region Public entry points` block. A `custom` catalog entry must
declare a `ToolFile` that defines `Test-Tool`. Keep private functions in
`#region Private helpers`; prefer tool-qualified names for clarity.

Call public functions through `Invoke-ToolEntryPoint`, specifying the catalog ID,
entry-point name, and an optional arguments hashtable. For example:

```powershell
Invoke-ToolEntryPoint -ToolId 'nodejs' -EntryPoint 'Test-Tool' -Arguments @{ Progress = '1/1' }
```

The dispatcher dot-sources only that tool's definitions into its local call scope,
then invokes the entry point. Repeated names cannot overwrite another tool or
leak into the caller. Helpers remain accessible within the tool call, but other
tools must not call them. Shared state is initialized by the entry point;
tool isolation does not require PowerShell modules.

Shared version rules live in [infra/versions.ps1](infra/versions.ps1). Use
`Test-UpdateAvailable -ToolName ...` or `Compare-OwnedToolVersions -ToolName ...`
for update decisions; these select the owner's optional `Compare-ToolVersions`
override before the default `Compare-SemanticVersions`. The public override accepts
string parameters `Version1`, `Version2`, `Version1Source`, and `Version2Source`
and must return exactly one integer: `-1` (older), `0` (equivalent), or `1` (newer).
Keep it pure: no API calls, state mutations, or actions. Delegate ordinary cases
to `Compare-SemanticVersions`, not back to the owner-aware dispatcher.
Both latest-column status comparisons use this same override. Standard tools can
declare a `ToolFile` containing only the comparison entry point without replacing
their standard checks. For example, [tools/git.ps1](tools/git.ps1) treats
`2.55.0.windows.3` and `2.55.0.3` as equivalent while preserving revision ordering
and the original version strings for display.
Standard checks record `InstalledVersionSource` and `LatestVersionSource` in
owner-keyed `ToolState`: `command`, `api`, or the package-manager filename.
Custom checks may supply the same metadata; sources can be empty. Planning,
update-command selection, and table status use the same comparison policy.
Raw package sorting may still call `Compare-SemanticVersions` directly.

All custom checks now live in their catalog-declared tool files: Node.js, .NET
SDK, Python, Python Install Manager, global npm packages, Azure CLI extensions,
pnpm, PowerShell, and WSL. Azure CLI and Bicep have refresh-only files; uv has its
Windows installer. Azure Developer CLI has a source-aware version comparison file.
Tools handled entirely by catalog data need no file.

pnpm reuses the standard npm release plan, then selects a pinned `pnpm self-update`
when the active command is directly under `PNPM_HOME` or its `bin` directory.
Other locations retain the npm update command. Refresh reads the active command,
not a potentially shadowed npm-global package. Cover these paths, cooldown
blocking, and check-only behavior in synthetic selected-only workers.

For a newly installed custom tool without existing inventory,
`Refresh-ToolVersion -InitializeInventory` runs `Test-Tool` in check-only mode to
create the tool's own rows. Otherwise, it calls a loaded `Refresh-ToolStatus`
automatically, passing the optional `[string]$ToolName` parameter. A handler may
refresh one row or its whole inventory. Dynamic SDK, Python, and npm rows route to
their owning tool.
No `RefreshMethod` field or named-handler switch is needed. Specialized actions
remain behind the shared dispatcher and approval gates.
Python refresh uses the same `py list` parser as discovery, queries legacy launcher
rows for their runtime patch version, and falls back to `python`/`python3` when
no launcher exists. Preserve release metadata and verify the refreshed version
against the planned Python update target.

Keep cross-tool npm release metadata helpers in [infra/PackageManagers/npm.ps1](infra/PackageManagers/npm.ps1), declared through
`PackageManagerFiles`. In particular, a pnpm-only selection must not depend on the global npm tool file.
An npm-managed tool can opt into `InstalledVersionPackageManager: "npm.ps1"` to
read its exact global package version during discovery and refresh, falling back
to its CLI parser when npm metadata is unavailable. Copilot CLI and pnpm use
the active command instead, because package metadata can differ from what runs.
Copilot checks GitHub releases and updates through `copilot update stable`;
npm remains its fresh-install mechanism and read-only package inventory source.
Catalog tools with `NpmPackageName` can separately opt into
`InstallationsPackageManager: "npm.ps1"` to discover global npm and pnpm copies.
Standard checks (including check-only) and refresh store `Installations` and
`ResolvedCommandPath` in owner-keyed `ToolState`; workers preserve these records.
The results table displays manager-reported versions and paths only when a tool
has multiple found installations. Duplicate discovery offers one recommended
cleanup action for the older copy, preferring the package manager outside the
configured update command when versions match. Each found record carries the
`RemoveCommand` supplied by its package manager; generic planning and rendering
use it as-is and skip records without one. Cleanup always requires explicit
approval, including with `-Force`. Discovery does not change the installed-version
source or update commands.
The shipped opt-ins are ncu, pnpm, and GitHub Copilot CLI, not arbitrary global packages.
Use catalog JSON properties, regexes, and platform command overrides for simple
differences instead of adding tool-name branches to the standard framework.
Test changes with focused Pester coverage and synthetic real-runspace checks;
test each specialized checker selected alone and in check-only mode. Never execute
real installs, updates, or registry repairs in tests.

Put tool-owned tests in `tools/tests/<catalog-id>.Tests.ps1` and package-manager tests in
`infra/tests/<package-manager>.Tests.ps1`. Every specialized checker must cover selected-alone
and check-only execution in its owning suite; keep generic loader and dispatch contracts
in `infra/tests/`, in the suite named after the owning infrastructure file (for example
`infra/actions.ps1` is covered by `infra/tests/actions.Tests.ps1`).

When conventions, helper contracts, loading, or validation practices change,
update the template and this guidance in the same change. The corresponding
[tool-file instructions](.github/instructions/tool-files.instructions.md) apply
to the implementation, catalog, and tests.

## Configuration infrastructure

[infra/configuration.ps1](infra/configuration.ps1) owns catalog and dotenv reading,
selection, sorting, optional defaults, cooldown resolution, configuration lookup,
first-run setup, and startup validation. `Get-ToolSortKey` is also shared with table rendering.
The main script explicitly dot-sources this function-only file via `$PSScriptRoot`
and calls `Read-ToolCheckerConfiguration` with catalog/env paths and explicit
cooldown override presence. The reader returns a snapshot; main assigns shared
state and registers selected tool definitions before validating them. Reading a
snapshot must not load tool files, modify process environment, or replace shared state.

For a normal, non-dot-sourced run, the entry point checks the resolved environment-file
path before reading configuration. If it is absent, `Initialize-ToolCheckerEnvironment`
uses the repository's `.env.example` as the source, prompts with enabled catalog entries,
and replaces only the template's `TOOL_CHECKER_TOOLS` line. Enter selects all enabled
tools, comma-separated numbers select a subset, and `0` returns false so the entry point
exits without creating a file or starting checks. Existing environment files must never
be overwritten by setup. Keep the application banner visible before this prompt, while
`-Version` and dot-sourced loading remain noninteractive. `-Unattended` requires
an existing environment file and fails rather than opening setup.

Preserve relative env paths against the caller's working directory, optional
missing env files, selection normalization, ordered install commands, explicit
false values, and the catalog's cooldown validation even when overridden.
Keep the `-Version` early return independent of infrastructure and configuration.
Workers receive the resolved state and allowlisted `Get-ToolConfiguration` helper;
they must not reread configuration. Validate these boundaries with
[infra/tests/configuration.Tests.ps1](infra/tests/configuration.Tests.ps1) and the existing
selection, setup cancellation, template preservation, cooldown, tool-loading, and
real-runspace tests.

## Registry infrastructure

[infra/registry.ps1](infra/registry.ps1) owns registry policy checks, approved
repairs for npm/pnpm/pip/uv/NuGet, npm metadata endpoint resolution, and repair
result reporting. It includes the supporting Python interpreter, uv configuration,
NuGet source, URL normalization, and credential-masking helpers.

The main script explicitly dot-sources this function-only file via `$PSScriptRoot`,
independently of selected tools, and fails startup if it is missing. Do not add
catalog entries, folder scanning, or tool-dispatch entry points for infrastructure.
Loading the file must not perform checks, requests, writes, or prompts.

Configuration reader invocation and shared state initialization remain in the entry point;
action menus and approval gates live in `infra/actions.ps1`, with workers in `infra/parallel.ps1`. Registry repairs still
require explicit approval with `-Force`; `-SkipUpdate` reports drift only.
Registry policy is independent of tool selection. Workers continue receiving
resolved tool configuration through the existing shared worker setup.

Validate changes with [infra/tests/registry.Tests.ps1](infra/tests/registry.Tests.ps1) and the
existing action/force-mode tests. Mock external commands and redirect uv writes
to `TestDrive`; never modify the developer's real package-manager configuration.

## Output infrastructure

[infra/output.ps1](infra/output.ps1) owns the shared message helpers, banner,
startup information, registry metadata display, progress heading, results table,
legend, and summary. It renders existing state without changing results or running
checks, updates, or prompts. Update eligibility and action approval remain in the
check/action infrastructure; the summary receives the already-filtered available update names.
Operation-specific messages remain with their checks and actions.
Keep the legend's cooldown, indented color key, and informational notes in
separate groups, with one color-key entry per line.

The table contains Name, Installed, Latest Cooldown, Age, Cooldown, and Latest Released only.
Separate column fields with three spaces, retaining the two-space table indent.
Age renders the checked candidate's `AgeDays` as right-aligned `Nd`, including `0d`
for a newly published candidate. Show `-` when age is unavailable or Installed is
current/newer than `Latest`; do not associate registry age with upstream Latest Released.
Cooldown renders the owning configuration's resolved `CooldownDays` as
right-aligned `Nd`, including `0d`, even in check-only mode or when Age is unavailable.
Use catalog-ID ownership for managed rows; show `-` when no owning configuration exists.
`Show-ToolDetails` renders update/install commands and release-note links as labeled
lines; `Invoke-ActionMenu` owns the read-only `[D]` selection. Normal interactive
runs may offer details without executable actions; do not add prompts to check-only
or Force runs. Latest Released is green when the owner-aware version comparison
matches Installed; newer or unknown versions remain neutral. In both latest
columns, versions older than Installed are cyan with an asterisk, using the same
owner-aware comparison. Include the marker in column widths without changing
stored version strings or action eligibility, and explain it in the legend. It never drives
update eligibility.
When Latest Cooldown is unavailable, render the row green if Installed matches or
exceeds the known Latest Released, retaining failed/timeout and unknown-version
precedence. Orange rows get read-only Release eligibility notes below the six-column
table: distinguish a known age awaiting cooldown from an unverified age, and reuse
the stored BlockReason. Do not change source policy, result state, or action plans
to improve display status.

Pass the current remaining action count to `Read-ActionMenuResponse` on every menu
rebuild. Numeric choices execute as soon as they match an option with no longer
matching option; ambiguous prefixes wait for Enter or more digits. A leading comma
keeps multi-selection input Enter-confirmed even when single choices are immediate.
Omit update command lines when no action is available. Interactive and parallel
action execution print the tool name and planned command before starting it.

The main script explicitly dot-sources the function-only file via `$PSScriptRoot`
and fails startup if it is missing, independently of catalog selection. Preserve
the existing host-only `Write-Warning` and `Write-Error` wrappers, colors, and text.
The palette is defined by `Initialize-ConsoleColors` in the output file. Bootstrap
calls it explicitly to set the immediate caller's color variables; loading the file
alone must not initialize or overwrite them. Shared result state remains in bootstrap.

`Get-ParallelCheckFunctionBlock` selects only allowlisted worker helpers through
`Get-InfrastructureDefinitions`, which reads the fixed infrastructure source list and
fails when an allowlisted name no longer exists. Do not scan `infra/` or
send table/summary rendering to workers. The worker's `Write-Host` capture override
remains in worker setup, using a snapshot of initialized colors rather than calling
the initializer again. Validate with [infra/tests/output.Tests.ps1](infra/tests/output.Tests.ps1)
and the existing banner, legend, action, and parallel-check tests. Copied-application
fixtures must include all required infrastructure files.

## Runtime and package manager contracts

The entry point contains bootstrap and workflow orchestration only. Keep generic
definition loading and tool dispatch in `infra/runtime.ps1`, result ownership in
`infra/results.ps1`, checking and release-plan consumption in `infra/checks.ps1`,
action planning/execution in `infra/actions.ps1`, and check workers in
`infra/parallel.ps1`. Infrastructure is loaded from an explicit list, never scanned.

`-Unattended` takes one snapshot of available actions and runs only operations
explicitly marked unattended-safe, sequentially, through the same dispatch and
completion helpers as the interactive menu. Report exclusions; never run registry
repairs or duplicate cleanup, retry failed actions, or open a menu. Finish remaining
actions after a failure. Failed runs exit with code 1 after pausing only when console
input/output are attached and PowerShell is interactive; redirected, headless, and
`-NonInteractive` processes must not wait. Cover this with synthetic actions and
isolated processes, never real installs or updates.

Check-worker resources must be tracked as soon as they are created, before setup
or invocation can fail. Keep pool opening, worker startup, and result collection
inside guaranteed cleanup. Each runspace supervises an isolated PowerShell check
process using serialized input and results. Pass each check's named input
hashtable through the supervisor unchanged; read fields by name in the child
process rather than rebuilding positional argument lists. Keep the supervisor cancellable; on
timeout, terminate only its owned process tree before disposing it and removing
its temporary files. Do not execute checks directly in supervisor runspaces:
blocking managed calls and native descendants can prevent `PowerShell.Stop()`
from returning. Stop and dispose outstanding workers, close and dispose
the pool, and restore the cursor even on exceptions. A cleanup failure must not
skip remaining resources or replace the original operation error. Validate success,
timeout (including blocking managed calls and native process trees), startup,
collection, and cleanup failures with synthetic workers in
[infra/tests/parallel.Tests.ps1](infra/tests/parallel.Tests.ps1).

Declare shared dependencies with `PackageManagerFiles` and `WindowsPackageManagerFiles`.
Use filenames such as `npm.ps1` and `winget.ps1`, resolved directly under
`infra/PackageManagers/`; paths and directory scanning are not supported.
[infra/package-managers.ps1](infra/package-managers.ps1) loads only selected dependencies and dispatches local operation
names such as `Get-ReleasePlan-PackageManager`, `Invoke-Command-PackageManager`, and
`Get-ExecutionOutcome-PackageManager`. Package manager helpers are shared; operation entry points
stay local. Release plans carry the checked version, eligibility, blocking reason,
and exact installable command. Do not reconstruct package-specific decisions in
renderers, action menus, or background jobs.

Cooldown-aware plans and rows also carry `LatestCooldown` (null when no safe release
is verified) and `LatestReleased` (the newest informational release).
Search for the newest safe release independently of the installed version, but only
register upgrades, never downgrades. Keep `Latest` as the existing checked candidate
for command planning; never substitute `LatestReleased` into actions. Checks without
a cooldown policy may continue supplying only `Latest`. Preserve both additional
fields across worker merges and installed-version refreshes.

For npm-managed catalog entries, optional `LatestReleaseApiUrl` names the upstream
GitHub latest-release endpoint. Its `tag_name` supplies only `LatestReleased`,
respecting draft/production filtering; it never changes registry endpoint resolution,
cooldown selection, or commands. Preserve upstream information even if the registry
lookup fails. Report failed or invalid upstream responses and store `unknown`
instead of silently substituting registry data. Without this property, existing
registry-only behavior is unchanged.

Rows carry `ToolId` and optional `ItemId`; use `Get-ToolState -ToolId <id>` for
tool-private inventory. Dispatch stamps new unowned rows, but explicitly provide
ownership when rows or actions are built outside the tool entry point. Never infer
owners from display-name patterns. Refresh uses ownership and must not rely on
reference identity between visible rows and serialized tool state. Catalog
`RequiredProperties` and sort metadata replace tool-name switches in validation
and rendering.

`Add-AvailableUpdate` resolves execution metadata before a worker returns its plan.
An action carries `ToolId`, `ItemId`, `Operation`, `Command`, `Executor`,
`EntryPoint`, `Arguments`, `ExecutionMode`, and optional `OutcomePackageManager`.
Explicit action values override catalog defaults. Use `Executor = 'tool'` with
`ExecutionMode = 'CurrentSession'` for an installer that requires the current
process. Otherwise use `command` or a declared package manager filename. Install/update
catalog metadata supports `Windows` overrides. `Type` is not an executor selector.
WinGet package manager commands must be single commands; compound shell scripts use the
generic command executor. Specialized executors return `Output` and `ExitCode`.
Configured update commands may include `{latest}`; action planning replaces it with the
checked release version so execution installs the same version shown to the user.

Optional `Get-ToolOutcome(Action, ExitCode, OutputText)` returns a diagnostic
`Message` and `Status` without changing approval policy.

Interactive and Force paths share dispatch and completion. Jobs receive selected
definition registries and allowlisted helpers extracted from explicit source files,
not live `Get-Command` bodies that can contain mocks. Check workers and action jobs
share `Get-InfrastructureDefinitions` and `Get-SharedPackageManagerDefinitions`. Test contracts in
[infra/tests/architecture.Tests.ps1](infra/tests/architecture.Tests.ps1), including synthetic
background dispatch, selected dependency isolation, owned refresh, menu metadata,
and worker definition closure.

## Validate your change

Run the automated tests from the repository root:

```powershell
Import-Module Pester -RequiredVersion (Import-PowerShellDataFile ./RequiredResources.psd1).Pester.version
Invoke-Pester -Path @('./infra/tests', './tools/tests')
```

Confirm that the catalog remains valid JSON:

```powershell
Get-Content ./tool-checker.json -Raw | ConvertFrom-Json | Out-Null
```

For a catalog addition, also run a targeted inventory against the new ID:

```powershell
$env:TOOL_CHECKER_TOOLS = 'example-cli'
./tool-checker.ps1 -SkipUpdate
Remove-Item Env:TOOL_CHECKER_TOOLS
```

Review the displayed name, installed version, latest version, release age,
release-notes link, and supported action. Do not apply an install or update
unless you intend to test that command on the current machine.

## Submit a pull request

Keep the pull request focused on one tool or one behavior change. Complete the
Tool Catalog Addition pull request template, describe any unsupported
platforms, and report the validation commands you ran. Screenshots are useful
when output formatting or interactive behavior changes, but are not required
for catalog-only additions.

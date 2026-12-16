---
description: "Maintain tool-specific PowerShell files, shared configuration, registry and output infrastructure, and their loading boundaries."
applyTo: "tools/**/*.ps1,infra/**/*.ps1,tool-checker.ps1,tool-checker.json,tool-checker.schema.json,.env.example,CONTRIBUTING.md"
---

# Tool-specific files

- Keep only bootstrap and workflow orchestration in `tool-checker.ps1`. Extract tool-unique
  behavior into a flat `tools/` file explicitly named by the catalog's `ToolFile`.
  Prefer `<catalog-id>.ps1` for clarity, but never infer filenames from IDs.
  Shared registry checks, repairs, and endpoint resolution belong in
  `infra/registry.ps1`; shared console rendering belongs in `infra/output.ps1`.
  Catalog/env parsing, selection, defaults, sorting, lookup, and validation belong
  in `infra/configuration.ps1`.
  Generic dispatch, checking, actions, results, and workers belong in the explicit
  runtime/checks/actions/results/parallel infrastructure files. Do not introduce a
  public/private module hierarchy or tool-name switches in generic infrastructure.
- Prefer JSON-only standard entries. Create a tool file only for specialized
  behavior, using `tools/_tool-template.ps1` as the starting point.
  Keep simple parser and platform-command differences in catalog properties.
  Keep catalog field changes aligned with tool-checker.schema.json and
  infra/tests/schema.Tests.ps1; preserve the relative $schema reference and exact field
  casing. Schema validation is an editor/test gate, not a startup dependency;
  retain runtime checks for files, dependencies, and entry points.
  Cross-tool package-manager decisions and helpers belong in `infra/PackageManagers/`.
  `infra/package-managers.ps1` resolves only selected PackageManagerFiles and
  WindowsPackageManagerFiles. Accept filenames only, not paths or folder scans.
  Dispatch `*-PackageManager` operations locally; share only named helpers.
- When adding or removing a catalog tool, update the `TOOL_CHECKER_TOOLS` example
  in `.env.example` to include every catalog ID exactly once. If a local `.env`
  exists, ask the user whether to update it too; only modify it with their approval,
  preserve unrelated settings, and do not expose secrets.
- Explicitly dot-source the fixed generic infrastructure list via `$PSScriptRoot`, independently
  of catalog selection; do not scan the folder or register it as a tool.
  Infrastructure files define functions only and reuse main-script state.
  Keep the missing-infrastructure test cases in infra/tests/configuration.Tests.ps1 aligned
  with the fixed bootstrap list; verify each missing path and independent -Version output.
  Loading must not check or repair registries. Preserve explicit approval even
  with `-Force`, and never offer repairs with `-SkipUpdate`.
- Configuration reading returns a snapshot without assigning shared state or
  loading tool files. Main passes explicit catalog/env paths and cooldown override
  presence (including zero), assigns the snapshot, and registers selected tools.
  Validate catalog cooldown even with an override. Workers read configuration
  source explicitly but receive only the allowlisted lookup helper, never readers.
  Cover standalone loading and state preservation in configuration tests; copied
  application fixtures must include required infrastructure files.
- Output functions render existing state; keep checks, update eligibility, and
  action execution outside them. Preserve the host-only Write-Warning/Write-Error
  wrappers. Define the palette in Initialize-ConsoleColors; bootstrap calls it
  explicitly to set caller-scope variables, while definition-only loading preserves
  existing colors. Workers reuse color snapshots without running the initializer.
  Worker discovery reads the fixed infrastructure sources through
  Get-InfrastructureDefinitions and includes only
  allowlisted helpers; keep its Write-Host capture override in worker setup.
  Test definition-only loading, rendering, and synthetic runspace output.
- Tool files define functions only. Preserve shared state and helper
  reuse, check-only behavior, result shapes, and action approval gates.
- Give scripts a concise purpose comment; explain non-obvious parsing, ownership,
  scope/serialization, eligibility, and side effects near the code. Keep comments
  accurate and avoid restating obvious statements; document strict JSON in Markdown.
- Resolve cooldowns as runtime `-CooldownDays` > optional tool `CooldownDays` >
  required catalog `settings.CooldownDays`. The required catalog
  `settings.MaximumCooldownDays` supplies the maximum; do not hard-code either
  setting in scripts. Validate all values through `Assert-CooldownDays` in the
  configuration reader, including catalog values overridden at runtime.
  The schema validates types and required settings; runtime enforces cross-field bounds.
  Reuse each configuration's resolved `CooldownDays`
  in tools and workers; `$script:ReleaseCooldownDays` is only the shared default.
  Gate dated candidates with `Set-ToolReleaseInformation` or equivalent
  package-manager plan metadata, matching dates to the exact checked version.
  Reuse `Get-WingetReleaseDate` for cached package metadata. Undated sources
  retain their policy; invalid supplied dates block updates.
- Exclude `_tool-template.ps1` from runtime loading and parallel function
  discovery. The template must remain safe to dot-source and must not silently
  report success when its unfinished checker is invoked.
- Resolve `ToolFile` only for selected, enabled catalog entries after selection
  and defaults. Omitted fields mean no file; invalid filenames or missing declared
  files fail startup. Accept only .ps1 filenames directly under tools/, excluding
  the template. Load in catalog-ID order and key the registry by ID, not filename;
  never scan for undeclared files. Workers use the same registry, including private helpers.
- Follow the template's public entry-point names and Public entry points / Private
  helpers regions. Public names are tool-agnostic. Dispatch through
  Invoke-ToolEntryPoint by catalog ID, dot-sourcing definitions only in its local
  call scope so names do not collide or leak. Prefer tool-qualified private names;
  do not call another tool's helpers or assume an unselected file is loaded.
- After a new custom-tool install with no existing inventory, initialize its rows
  by running `Test-Tool` in check-only mode. Otherwise, a loaded
  `Refresh-ToolStatus` is selected automatically, with optional `[string]$ToolName`;
  it may refresh one row or the whole tool inventory. Do not reintroduce
  `RefreshMethod` fields or a named-handler switch.
- Shared version policy belongs in `infra/versions.ps1`. Optional public
  `Compare-ToolVersions` accepts Version1, Version2, Version1Source, Version2Source
  strings and returns exactly one integer (-1/0/1). Keep overrides pure; use
  Compare-SemanticVersions for ordinary cases, avoiding recursive dispatch.
  Use Test-UpdateAvailable or Compare-OwnedToolVersions with ToolName for owned
  decisions, including table status. Standard checks persist source metadata in
  owner ToolState (command/api/package-manager filename); workers must retain it.
- Opt npm-managed tools into `InstalledVersionPackageManager: "npm.ps1"` only when
  the global package is the intended version source. Preserve CLI fallback and
  cover discovery, refresh, and selected-only workers; do not override active-command sources such as pnpm.
- `InstallationsPackageManager` selects read-only `Get-Installations-PackageManager`
  discovery. Keep manager/version/path/status records and resolved command paths in
  owner `ToolState`, refresh them after actions, and preserve them across workers.
  Render only duplicate found inventories. Offer one explicit cleanup action for
  the older installation, using the configured update manager as the equal-version
  tie-breaker; cleanup must remain approval-gated even in Force mode. Found records
  carry the package manager's `RemoveCommand`; generic planning and rendering never
  build removal syntax or name a package manager. Do not change
  version-source policy, update actions, or package-manager selection.
- Rows/actions carry ToolId and optional ItemId. Use Get-ToolState for owner-keyed
  inventory; never add product-specific fields to shared results. Preserve the
  latest known release during refresh and update detached visible rows explicitly.
  Cooldown-aware rows/plans retain LatestCooldown (null if unverified) and
  LatestReleased separately. LatestReleased is informational only; keep actions
  tied to the checked candidate and preserve all release fields through refresh.
  Optional LatestReleaseApiUrl supplies upstream GitHub release information for npm
  catalog entries only; never redirect install metadata or commands to that source.
- Resolve Executor, EntryPoint, Arguments, ExecutionMode, and OutcomePackageManager before
  returning action plans from checks. Catalog defaults support Windows overrides;
  explicit action metadata wins. Menu and Force paths use the same dispatcher.
  Expand `{latest}` in configured update commands while planning so execution uses the
  same checked release shown in the action.
  Generic executors return Output/ExitCode; optional Get-ToolOutcome interprets
  failures. Executors that independently verify a side-by-side installation may
  also return VerifiedVersion. Ordered methods inherit planned arguments, with
  method-specific overrides; {command} retains the planned command.
  Keep eligibility decisions in the owning tool or package manager, not rendering.
  `-Unattended` executes only explicitly unattended-safe installs/updates once,
  sequentially, using the menu's dispatch/completion path. Report excluded actions;
  never open menus or approve registry repairs/cleanup. Continue after failures;
  pause at the end only in an interactive terminal, otherwise exit nonzero.
- Reuse shared helpers instead of repeating idioms: branch on Test-IsWindowsPlatform,
  resolve Windows<Property> overrides only through Get-PlatformConfigurationValue, and
  record action failures through Register-UpdateFailure. Use Invoke-SafeApiRequest for
  release lookups; call Invoke-RestMethod directly only where a failed request must stay
  silent, such as the .NET refresh. Standard self-reported and API checks share one
  Register-ToolUpdate path.
- Worker definitions come from explicit source files and selected registries,
  never live Get-Command bodies. Check workers and action jobs share
  Get-InfrastructureDefinitions (fails on unknown names) and
  Get-SharedPackageManagerDefinitions; do not reintroduce per-caller parsing. When a
  worker-reachable function gains an infrastructure call, extend the owning allowlist;
  the worker definition closure tests in architecture tests must stay green.
  Cover selected-only loading, colliding generic
  operation names, real synthetic jobs, and metadata preservation in architecture tests.
  Put tool-owned tests in `tools/tests/<catalog-id>.Tests.ps1` and package-manager tests in
  `infra/tests/<package-manager>.Tests.ps1`; keep generic loader and dispatch contracts in
  `infra/tests/<infrastructure-file>.Tests.ps1`, named after the owning `infra/` file, and
  cross-file contracts in `infra/tests/architecture.Tests.ps1`.
  Every specialized checker must cover selected-alone and check-only execution in its
  owning suite.
  Track check workers immediately after creation; protect pool opening, startup,
  and collection with guaranteed cleanup. Attempt every disposal without masking
  the original failure, and cover the lifecycle with synthetic real-runspace tests.
  Run checks in owned child processes with cancellable runspace supervisors;
  terminate the owned process tree and remove temporary serialization files on
  timeout. Cover blocking managed calls, native descendants, and error transport.
- Whenever tool-file conventions, helper contracts, loading, worker dependencies,
  or validation practices change, review and update the template and the relevant
  contribution guidance in the same change. Keep these instructions aligned and
  non-duplicative.
- Validate template syntax and definition-only loading after template changes.
  Cover explicit filenames differing from IDs and rejection of invalid/missing files.
  Cover identical entry-point names across tools and absence of caller-scope leaks.
  For integrated tool behavior, run focused Pester tests and real-runspace checks
  with synthetic inputs, each tool selected alone, and check-only coverage;
  never execute real installs or registry repairs in tests.
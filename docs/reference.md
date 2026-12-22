# Usage and configuration reference

For a quick start, see the [README](../README.md). Run the commands below from the
repository root.

Tool Checker is a PowerShell 7 script that inventories development tools, compares installed versions with upstream releases, and optionally installs missing tools or applies updates. Checks run in parallel and are driven by [`tool-checker.json`](../tool-checker.json).

Checks npm releases from newest to oldest and selects the newest production version that has completed the catalog-configured cooldown (eight full days by default, overridable at runtime). The newest released version remains visible separately for information, but only a cooldown-safe upgrade can become an update action. Incomplete version lookups are reported as `unknown`; an unverified release age never qualifies a version as cooldown-safe.

## Summary and details

The summary table contains six columns:

- **Name**: the tool or managed package.
- **Installed**: the detected local version.
- **Latest Cooldown**: the newest release that has completed the applicable cooldown,
  even if it is already installed or older than the installed version. No downgrade
  is offered. `-` means no verified safe release was found or the check was skipped.
- **Age**: the checked registry candidate's age in full days (for example, `8d`),
  preserving the previous behavior. Shows `-` when already current or newer, or when
  age is unavailable. A blocked candidate can still show its age; this is not the
  age of an independently sourced upstream release.
- **Cooldown**: the tool's resolved cooldown in full days (for example,
  `8d` or `0d`), including per-tool and runtime overrides. Shows `-` for an unowned row.
- **Latest Released**: the newest version reported by the tool's configured release
  source and channel, respecting its production-release policy. This column is
  informational, never an update target by itself. It is green when it matches the
  installed version; newer versions remain neutral, not highlighted as actionable.

In either latest column, a version older than Installed appears in cyan with an
asterisk (for example, `2.9.12*`). This is informational: the configured release
source reports an older version, and no downgrade is offered.

For sources without a cooldown policy, both latest columns show the same checked
release. Existing source, platform, and release-channel restrictions still apply.

An installed version that matches or exceeds Latest Released remains green even
when Latest Cooldown is `-`. Orange rows have a **Release eligibility** explanation
below the table: **Cooldown pending** includes the known release age, while
**Release age unknown** indicates that the age could not be verified. These display
statuses do not change update eligibility; undated sources retain their existing policy.

For pnpm, npm-check-updates (`ncu`), and Pi, **Latest Released**
comes from the upstream GitHub release endpoint, independently of the configured
npm registry or proxy. **Latest Cooldown** and update commands still use versions
available through that registry and never bypass it. This lets the table show a
new upstream release even when a registry mirror has not exposed it yet.
An upstream lookup failure is reported as an error and `unknown`, not replaced by
a possibly stale registry version. Catalog entries without an upstream endpoint
and dynamically discovered global npm packages continue using their existing source.

For GitHub Copilot CLI, **Installed** reflects `copilot --version`; npm package
metadata can differ from the version the command runs. Release checks use GitHub
releases, and updates use `copilot update stable`, not npm. This native updater
selects the current stable release at execution time rather than a pinned version.
Fresh installations still use npm; package inventory remains informational.

Select **[D] Update / Install commands and Release Notes** to view commands and links
as separate labeled lines for each tool, outside the table. Update commands retain
their checked, cooldown-safe target; tools without an available update omit the
command line.
Viewing details never executes a command. `[0]` exits immediately. Numeric choices
run immediately once they identify a unique option: with three actions, `1` runs
without Enter; with ten, `1` waits for Enter or another digit, while `10` runs
immediately. Choices are recalculated whenever the menu is rebuilt. To select
multiple actions, start with a comma (for example, `,1,3`) and press Enter.
A normal interactive run keeps this details option available
even when no actions exist; check-only and Force runs do not gain an extra prompt.
When an install/update action starts, the console prints the tool name and its
command in both interactive and Force mode.

After an install, the next table includes the tool and its detected version. If
the version cannot be verified, it shows `unknown` with a warning. On Windows,
Tool Checker can add the command's directory from the persisted PATH to the
current process; this refresh does not change the persistent PATH. Installers
marked as potentially requiring a restart also show a reminder, even if the
command is detected. Other terminals may need a restart or a PATH update; an
editor may also need to be restarted to pass on updated environment variables.
The [Linux .NET install script](https://learn.microsoft.com/en-us/dotnet/core/tools/dotnet-install-script)
does not persist its install directory on PATH, so add it manually when needed.

When at least two runnable installs or updates remain, select **[A] Install /
Update all** to run them sequentially, with unattended operations first and
potentially interactive operations last. Catalog order is preserved within each
group. Each action starts with its batch progress, operation, tool name, and
command, for example `1/3: Installing Git: <command>` or
`2/3: Updating NodeJS: <command>`. Failed actions remain available to retry; the
batch continues with the next action. Registry alignment, duplicate cleanup, and
missing platform commands are excluded. Numeric selections retain their requested
order. This does not change the parallel, update-only behavior of `-Force`.

The included configuration checks:

- Node.js and global npm packages
- npm-check-updates (`ncu`), pnpm, Deno, and uv
- Azure CLI, Azure Developer CLI, Azure CLI extensions, and Bicep
- Dapr CLI
- .NET SDKs, Python Install Manager (`py`), and Python installations
- Git, GitHub CLI, GitHub Copilot CLI, and ripgrep
- WSL and PowerShell

Tool Checker supports Windows and Linux on AMD64 and ARM64. Some configured tools or update commands are platform-specific; for example, WSL is checked only on Windows and several Windows updates use WinGet.

Dapr CLI checks and updates the CLI, not the Dapr runtime or control plane.
Windows actions use the `Dapr.CLI` WinGet package; Linux actions use the
[Dapr installer](https://docs.dapr.io/getting-started/install-dapr-cli/), which
defaults to `/usr/local/bin` and respects `DAPR_INSTALL_DIR`.

## Requirements

- [PowerShell 7 or later](https://learn.microsoft.com/powershell/scripting/install/installing-powershell)
- Internet access to query release APIs and package registries
- The package managers used by your configured install and update commands, such as WinGet, npm, or `apt`
- [tool-checker.ps1](../tool-checker.ps1), [tool-checker.json](../tool-checker.json), and the bundled `tools/` and `infra/` directories kept together
- An optional `.env` tool-selection and registry policy based on [`.env.example`](../.env.example)

The script does not require installation or additional PowerShell modules.

## Usage

From PowerShell, run:

```powershell
./tool-checker.ps1
```

Checks run concurrently, followed by a summary showing installed and latest versions, release age, available commands, and release-note links. If actions are available, an interactive menu accepts unique action numbers immediately. Start with a comma to select multiple action numbers, then press Enter. Press Enter on an empty selection or select `0` to exit without making further changes.

For an inventory-only run, omit `-Force` and exit the action menu without selecting anything. First-run setup can still create the selected environment file; it does not install or update tools.

### First-run configuration

Version 2.2.0 adds interactive first-run setup. Before loading tool configuration, Tool Checker checks whether the selected environment file exists. The default path is `.env` beside the script; `-EnvFile` selects a different destination. When that file is missing, Tool Checker displays its name and version banner, then opens the setup menu.

- Enter one or more comma-separated tool numbers to select only those tools.
- Press Enter to select every enabled catalog tool.
- Enter `0` to exit Tool Checker without creating the environment file or running checks.

After a selection, Tool Checker copies `.env.example` to the selected environment-file path and activates `TOOL_CHECKER_TOOLS` with the chosen catalog IDs. Comments and optional registry settings from the template are preserved. Setup does not run when the environment file already exists, and Tool Checker does not overwrite an existing file.

To change the selection later, edit `TOOL_CHECKER_TOOLS` in the environment file or remove the file and run Tool Checker again. Registry settings remain opt-in; uncomment and edit only the entries you want to enforce.

### Options

| Option | Description |
| --- | --- |
| `-SkipUpdate` | Check which tools are installed without querying for or applying updates. Alias: `-CheckOnly`. Missing tools can still appear in the action menu; exit without selecting an install for a read-only inventory. |
| `-Force` | Apply every actionable update without prompting. Updates run in parallel unless an installer requires the current session. If a launch or refresh fails, Tool Checker waits for updates already running and collects their results before returning the error. This does not automatically install missing tools. |
| `-Unattended` | Run unattended-safe installs and updates sequentially, once each, without menus. Report skipped actions; pause after failures only in an interactive terminal. Requires an existing environment file; cannot combine with `-Force` or `-SkipUpdate`. |
| `-Timeout <seconds>` | Set the maximum time for each individual check. The default is 60 seconds. |
| `-CooldownDays <days>` | Override the catalog's npm release cooldown for this run. Nonnegative integer; `0` removes the age delay. |
| `-EnvFile <path>` | Read tool selection and registry policy from a specific dotenv file instead of `.env` beside the script. |
| `-Version` | Print the Tool Checker version and exit. |

Examples:

```powershell
# Run checks and choose actions interactively
./tool-checker.ps1

# Inventory installed and missing tools only
./tool-checker.ps1 -SkipUpdate

# Apply all available updates without prompts
./tool-checker.ps1 -Force

# Install missing tools and update tools that support unattended execution
./tool-checker.ps1 -Unattended

# Allow slower checks up to 60 seconds each
./tool-checker.ps1 -Timeout 60

# Override the catalog's cooldown for this run
./tool-checker.ps1 -CooldownDays 10

# Use a tool-selection and registry policy stored outside the repository
./tool-checker.ps1 -EnvFile C:\secure\tool-checker.env

# Print the script version
./tool-checker.ps1 -Version
```

Tool Checker executes the commands shown in the details view or action menu. Review [`tool-checker.json`](../tool-checker.json) before using interactive actions, `-Force`, or `-Unattended`, especially on a shared or managed machine.

### Scheduled unattended runs

Run interactive setup once, or create an environment file and pass it with
`-EnvFile`. `-Unattended` never opens setup or action menus, changes registries,
or removes duplicate installations. It runs only selected tools' actions explicitly
marked `InstallUnattended` / `UpdateUnattended` (including platform overrides).
Operations that may prompt for input, agreements, sudo credentials, or elevation
are skipped with an explanation, as are missing platform commands and actions
requiring explicit approval. Existing cooldown and update-eligibility rules remain
in effect; skipped operations are not failures.

Each eligible action is attempted once, sequentially. A failure does not retry the
action or prevent the remaining actions from running. Tool Checker exits with
code `0` when no checks or actions failed, and `1` otherwise. After a failure,
an interactive terminal waits for Enter so the output remains visible. Redirected,
headless, and PowerShell `-NonInteractive` runs never wait and cannot keep a
visible window open; retain their output in a log instead.

For Windows Task Scheduler, choose **Start a program**, use the full path to
`pwsh.exe`, and pass arguments such as:

```text
-NoLogo -NoProfile -File "C:\Tools\tool-checker\tool-checker.ps1" -Unattended -EnvFile "C:\Tools\tool-checker\.env"
```

Choose **Run only when user is logged on** for a visible console that can pause
after a failure. For background scheduling, add PowerShell's `-NonInteractive`
before `-File`; no window will be held open. The scheduled account must already
have the required permissions and package managers available on PATH.

For cron on Linux, use absolute paths and retain stdout/stderr:

```cron
0 9 * * * /usr/bin/pwsh -NoLogo -NoProfile -NonInteractive -File /home/me/tool-checker/tool-checker.ps1 -Unattended -EnvFile /home/me/tool-checker/.env >> /home/me/tool-checker-unattended.log 2>&1
```

For pnpm, an active command directly under `PNPM_HOME` or `PNPM_HOME/bin` is updated
with `pnpm self-update <version>`, pinned to the cooldown-eligible release. Other
locations use the configured global npm update. Inventory and post-update refresh
report the active `pnpm --version`, since a separate npm-installed copy may be
shadowed on `PATH`.

### Tests

The characterization tests require the Pester dependency described in
[CONTRIBUTING.md](../CONTRIBUTING.md#before-you-start) and run without invoking
tool checks or update actions:

```powershell
Import-Module Pester -RequiredVersion (Import-PowerShellDataFile ./RequiredResources.psd1).Pester.version
Invoke-Pester -Path @('./infra/tests', './tools/tests')
```

### Tool selection and registry policy

The first-run setup creates `.env` from [`.env.example`](../.env.example) and sets `TOOL_CHECKER_TOOLS` from the interactive selection. You can also copy the template manually or create a custom file and pass its path with `-EnvFile`. When `TOOL_CHECKER_TOOLS` is omitted, Tool Checker checks every configured tool. The `.env` file and variant names such as `.env.local` are Git-ignored; `.env.example` remains tracked. Values may use quoted or unquoted dotenv syntax, and URL comparisons ignore a trailing slash.

`TOOL_CHECKER_TOOLS` accepts only the IDs defined in [`tool-checker.json`](../tool-checker.json). Unknown IDs stop the run before tool checks start. The current catalog IDs are:

```text
nodejs, npm-check-updates, npm-global-packages, pi, pnpm, deno, uv
azure-cli, azure-dev-cli, azure-cli-extensions, azure-bicep-cli, dapr-cli
dotnet-sdk, python-install-manager, python
git, github-cli, github-copilot-cli, ripgrep, wsl, powershell
```

For example, this policy checks only the Azure tooling and .NET SDK:

```dotenv
TOOL_CHECKER_TOOLS=azure-cli,azure-dev-cli,azure-cli-extensions,azure-bicep-cli,dotnet-sdk
```

Registry variables remain optional and are evaluated independently of catalog selection:

- `NPM_CONFIG_REGISTRY`: checks the npm user registry; repairs it with `npm config set registry <url> --location=user`.
- `PNPM_CONFIG_REGISTRY`: checks the pnpm global registry; repairs it with `pnpm config set registry <url> --location=global`. The location form avoids pnpm's unrelated global executable-directory validation.
- `PIP_INDEX_URL`: checks pip's user `global.index-url`; repairs it with `<python> -m pip config --user set global.index-url <url>`.
- `UV_DEFAULT_INDEX`: checks uv's user-level default index; repairs it as `index-url` in uv's user `uv.toml` configuration file. Tool Checker also migrates the invalid `default-index` key written by versions 1.1.0 and 1.1.1.
- `NUGET_SOURCE_NAME`: identifies the NuGet source to check and defaults to `nuget.org`.
- `NUGET_SOURCE_URL`: checks the named NuGet source URL; repairs it with `dotnet nuget update source` or `dotnet nuget add source`.

Missing variables are ignored. The checker masks credentials embedded in registry URLs when displaying drift or actions. Keep `.env` local and restrict its filesystem permissions if it contains credentials.

Before parallel checks begin, Tool Checker reports the npm registry source, resolved registry URL, and package metadata URLs used for npm-hosted tools. These diagnostics make proxy and machine-level registry configuration issues visible without exposing credentials embedded in registry URLs.

For pip, Tool Checker selects an installed interpreter that provides pip. On Windows it explicitly targets the global Python 3 installation through `py -V:3`, preventing an active project virtual environment from intercepting user-level registry checks or repairs.

uv lock files contain exact package and artifact URLs. After changing `UV_DEFAULT_INDEX`, regenerate an existing lock with `uv lock` and commit the reviewed lock-file changes. `uv sync --locked` intentionally continues using the URLs already recorded in `uv.lock`; changing the user registry alone does not rewrite a lock file.

Before regenerating a lock, verify that the proxy exposes all metadata required by the project. In particular, projects that enforce uv's `exclude-newer` policy need artifact upload timestamps, and projects using PEP 658 metadata need every advertised metadata URL to be reachable. As of August 2026, Microsoft's PyPI proxy does not provide artifact upload timestamps and can advertise metadata URLs on `files.pythonhosted.org`. Consequently, registry alignment alone cannot repair `uv sync --locked` for APIM-Samples: preserve its existing lock file and resolve access to `files.pythonhosted.org`, or have the proxy corrected upstream without weakening the repository's dependency-age policy.

Registry alignment is intentionally approval-gated. In a normal run, each misaligned registry appears as an `Align ... registry` action. `-SkipUpdate` reports drift without offering a repair. `-Force` may apply tool updates automatically, but registry repairs still require an explicit action-menu selection.

Shared registry checks, repairs, and npm endpoint resolution live in
[infra/registry.ps1](../infra/registry.ps1). The main script loads this file explicitly,
independently of tool selection; loading alone does not perform checks or repairs.

## Configuration

[infra/configuration.ps1](../infra/configuration.ps1) handles catalog and dotenv
reading, tool selection, defaults, cooldown resolution, sorting, and validation.
The main script loads it explicitly, assigns the resolved configuration, and then
registers only selected, enabled tool files. Parallel workers reuse that resolved
state without rereading configuration.

Tools are catalog entries under the top-level `tools` object in [`tool-checker.json`](../tool-checker.json). Each property name is a unique, stable semantic ID made of lowercase letters, numbers, and hyphens; each entry's required `Name` field supplies the human-readable display name used by the script. Tool Checker sorts display names when loading selected entries and uses that order for both processing and display. Names are sorted alphabetically, with Azure CLI extensions grouped under Azure CLI and versioned .NET SDK and Python entries sorted by version descending.

There are two kinds of checks:

- `standard`: Uses the generic command, version parser, release API, and update-command framework. Most new command-line tools should use this type.
- `custom`: Calls `Test-Tool` in the `tools/` file explicitly named by the catalog's `ToolFile` field for specialized behavior, such as multiple installed SDK channels. The entry point only loads dependencies, initializes state, and coordinates the workflow. Generic checks, actions, workers, and results live in `infra/`; tool-specific behavior stays in `tools/`.

Shared package-manager behavior lives in [infra/PackageManagers/npm.ps1](../infra/PackageManagers/npm.ps1) and
[infra/PackageManagers/winget.ps1](../infra/PackageManagers/winget.ps1).
[infra/package-managers.ps1](../infra/package-managers.ps1) loads only dependencies explicitly declared by
selected, enabled tools. Release decisions and execution routing are
configured independently; neither display names nor command text select a package manager.
Both the interactive menu and Force mode consume the same owned action plans.

### Add a standard tool

Add an entry like this:

```json
{
  "tools": {
    "example-cli": {
      "Name": "Example CLI",
      "enabled": true,
      "CheckType": "standard",
      "ProductionReleasesOnly": true,
      "Command": "example",
      "VersionFlag": "--version",
      "VersionParseRegex": "example ([0-9]+(?:\\.[0-9]+){1,3})",
      "WingetId": "Vendor.Example",
      "WindowsPackageManagerFiles": ["winget.ps1"],
      "WindowsReleasePackageManager": "winget.ps1",
      "WindowsInstallExecutor": "winget.ps1",
      "WindowsUpdateExecutor": "winget.ps1",
      "UpdateType": "winget",
      "UpdateCommand": "winget upgrade Vendor.Example --silent --disable-interactivity",
      "ReleaseNotesUrl": "https://github.com/cli/cli/releases",
      "ApiUrl": "https://api.github.com/repos/cli/cli/releases/latest",
      "InstallCommands": {
        "Windows (amd64)": "winget install Vendor.Example --silent --disable-interactivity",
        "Windows (arm64)": "winget install Vendor.Example --silent --disable-interactivity",
        "Linux (amd64)": "sudo apt-get install -y example",
        "Linux (arm64)": "sudo apt-get install -y example"
      }
    }
  }
}
```

The generic API parser recognizes common `tag_name`, `version`, or `release` properties. GitHub's latest-release API works without a custom extractor. A leading `v` is removed before version comparison.

### Standard fields

| Field                                                         | Required              | Purpose                                                                                                                                     |
| ------------------------------------------------------------- | --------------------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| Catalog ID                                                    | Yes                   | The top-level `tools` property name: a unique semantic ID used in `TOOL_CHECKER_TOOLS`.                                                     |
| `Name`                                                        | Yes                   | Human-readable unique display name used in output and custom checker lookups.                                                               |
| `enabled`                                                     | No                    | Set to `false` to skip this checker. Defaults to `true` when omitted.                                                                       |
| `CheckType`                                                   | Yes                   | Set to `standard` or `custom`.                                                                                                              |
| `Command`                                                     | Yes                   | Executable name used to detect whether the tool is installed.                                                                               |
| `VersionFlag`                                                 | Usually               | Argument passed to `Command`; defaults to `--version`.                                                                                      |
| `VersionCommand`                                              | No                    | Full command used instead of `Command` plus `VersionFlag`.                                                                                  |
| `VersionParseRegex`                                           | Recommended           | Regex whose first capture group is the installed version.                                                                                   |
| `VersionExtractor`                                            | No                    | `jsonProperty` parses installed JSON output; `npmDistTagLatest` marks npm-hosted tools for registry policy and duplicate-package exclusion. |
| `VersionProperty`                                             | For `jsonProperty`    | Top-level installed-version JSON property, for example `azure-cli`.                                                                         |
| `ParseEntireVersionOutput`                                    | No                    | Apply `VersionParseRegex` to all output lines instead of only the first; return no version if it does not match.                            |
| `WindowsInstalledVersionPackageManager`                       | No                    | Set to `winget.ps1` to prefer its installed package version, falling back to command output.                                                |
| `ApiVersionProperty`                                          | No                    | Dot-separated path to the API version, for example `info.version`; takes precedence over tag parsing.                                       |
| `ApiVersionRegex`                                             | No                    | Regex whose first capture group extracts the version from an API `tag_name`.                                                                |
| `ApiUrl`                                                      | Yes for update checks | Endpoint used to determine the latest release.                                                                                              |
| `WingetId`                                                    | WinGet updates        | Exact package ID passed to `winget show --id ... -e` to determine the latest installable catalog version.                                   |
| `ProductionReleasesOnly`                                      | No                    | Accepts optional `v` + `major.minor.patch[.0]`, without a suffix. Defaults to `true`; `false` permits prereleases.                          |
| `UpdateParseRegex`                                            | No                    | Extracts an available version from a self-reporting version command instead of the API result.                                              |
| `UpdateType`                                                  | Recommended           | Descriptive action category; executor and outcome metadata control dispatch. Registry actions retain their approval gate.                   |
| `UpdateCommand`                                               | Yes for updates       | PowerShell command executed to update the tool.                                                                                             |
| `WindowsUpdateCommand`                                        | No                    | Windows-only override for `UpdateCommand`.                                                                                                  |
| `InstallCommands`                                             | No                    | Platform-specific commands offered when the tool is missing.                                                                                |
| `InstallMethods`, `UpdateMethods`                             | No                    | Up to five platform-specific action methods, tried in array order until one succeeds.                                                        |
| `InstallUnattended`, `UpdateUnattended`                       | No                    | Boolean ordering hints for bulk actions; omitted means `false`. Supports `Windows` prefix overrides, including explicit `false`. |
| `UpdateMayRequireTerminalRestart`                             | No                    | If an update exits successfully but the target is not visible, retain the last detected version and prompt for verification in a new terminal. Defaults to `false`; `WindowsUpdateMayRequireTerminalRestart` overrides it on Windows (enabled for uv). |
| `InstallMayRequireTerminalRestart`                            | No                    | Warn after installation if PATH or a terminal may need refreshing. Defaults to `false`; supports a `Windows` prefix override.               |
| `ReleaseNotesUrl`                                             | No                    | Link displayed when an update is actionable.                                                                                                |
| `ToolFile`                                                    | No for standard tools | Filename under `tools/`. Required for `custom` checks (must define `Test-Tool`); a loaded `Refresh-ToolStatus` overrides standard refresh.  |
| `PackageManagerFiles`, `WindowsPackageManagerFiles`           | No                    | Explicit filenames under `infra/PackageManagers/`, loaded only for selected tools and applicable platforms.                                 |
| `ReleasePackageManager`, `ApiVersionPackageManager`           | No                    | Package manager for release planning or API version extraction; each supports a `Windows` prefix override.                                  |
| `InstallExecutor`, `UpdateExecutor`                           | No                    | `command` (default), `tool`, or a declared package manager filename. Supports `Windows` prefix overrides.                                   |
| `InstallEntryPoint`, `UpdateEntryPoint`                       | For tool executor     | Generic tool entry point to invoke. Supports `Windows` prefix overrides.                                                                    |
| `InstallExecutionMode`, `UpdateExecutionMode`                 | No                    | `Job` (default) or `CurrentSession` for process-local requirements. Supports `Windows` prefix overrides.                                    |
| `InstallOutcomePackageManager`, `UpdateOutcomePackageManager` | No                    | Package-manager-specific failure interpretation. Defaults to a package manager executor; supports `Windows` prefix overrides.               |
| `RequiredProperties`                                          | No                    | Additional properties required by a custom checker at startup.                                                                              |
| `SortGroup`, `SortOrder`, `SortVersionsDescending`            | No                    | Declarative grouping and descending installed-version ordering for owned rows.                                                              |

`InstallCommands` supports these platform keys:

```text
Windows (amd64)
Windows (arm64)
Linux (amd64)
Linux (arm64)
```

If the exact architecture is absent, Tool Checker falls back to the first command for the current operating system. If no matching command exists, the missing tool is reported but cannot be installed from the menu.

For ordered fallbacks, set `InstallMethods` or `UpdateMethods` to an array of one
to five objects. Each object has `Platforms` (an array of the exact platform keys
above) and `Command`; array order determines attempt order. Only matching methods
run, and an explicitly configured method list replaces the corresponding legacy
command for that platform. Update commands and string `Arguments` may contain
`{latest}`, which requires a checked action version. A method command may use
`{command}` to reuse the tool's planned command. Methods inherit the planned
action's arguments; method-specific `Arguments` override individual values.

Each method can specify `Executor`, `EntryPoint`, `Arguments`, `ExecutionMode`,
`OutcomePackageManager`, and `Unattended`. An omitted executor defaults to
`command`; tool executors require the operation's entry point. Package managers
must be declared in the applicable package-manager file list. The menu does not
list the methods. After a failure, Tool Checker shows the output and exit code,
then names the next method as the retry starts. A successful exit stops the chain,
as does a canceled elevation prompt. All applicable methods must explicitly set
`Unattended` to `true` for the chain to run under `-Unattended`. Tool Checker
then performs its normal post-action verification. A method can have side effects
even when it fails, so configure fallbacks only when retrying is safe.

For example:

```json
"UpdateMethods": [
  {
    "Platforms": ["Windows (amd64)", "Windows (arm64)"],
    "Command": "winget upgrade Vendor.Example --version {latest} --silent",
    "Executor": "winget.ps1",
    "Unattended": false
  },
  {
    "Platforms": ["Windows (amd64)", "Windows (arm64)"],
    "Command": "example update --version {latest}",
    "Unattended": false
  }
]
```

### npm packages

For an npm-hosted CLI, set `VersionExtractor` to `npmDistTagLatest`, provide `NpmPackageName`, and declare `PackageManagerFiles: ["npm.ps1"]`, `ReleasePackageManager: "npm.ps1"`, and `ApiVersionPackageManager: "npm.ps1"`. Set `InstallOutcomePackageManager` and `UpdateOutcomePackageManager` to `npm.ps1` for npm-specific diagnostics. Tool Checker uses the user's configured npm registry when possible and pins updates to the version it checked. When `ProductionReleasesOnly` is enabled, a prerelease `latest` tag falls back to the highest published version matching `major.minor.patch`. Numeric revision suffixes such as GitHub Copilot CLI's `1.0.83-2` are compared numerically when prereleases are enabled.

Pi ([pi.dev](https://pi.dev)) uses the `@earendil-works/pi-coding-agent` npm package.
Its updates are pinned to the newest production version available through the
configured npm registry that has completed the cooldown. Upstream GitHub releases
are informational only: Tool Checker never clones or builds Pi from Git to bypass
the registry or cooldown.

### Release cooldowns

The catalog defines the default cooldown and its maximum alongside `tools`:

```json
"settings": {
  "CooldownDays": 8,
  "MaximumCooldownDays": 30
}
```

Both settings are required nonnegative integers. There are no hard-coded script
fallbacks. `MaximumCooldownDays` limits the default, every tool override, and the
runtime override. The shipped catalog uses an eight-day default and a 30-day maximum.

Set an optional `CooldownDays` inside a tool's catalog entry to override the default:

```json
"CooldownDays": 3
```

Precedence is `-CooldownDays` > tool `CooldownDays` > `settings.CooldownDays`.
Catalog values are validated even when overridden. `0` removes the age delay but
retains version filtering and date validation. Parallel checks use the resolved
per-tool value, and `-Force` still respects the cooldown.

Cooldowns apply wherever a release source supplies publish dates. Younger dated
releases remain informational and do not become update actions. Sources without
dates retain their existing policy; invalid supplied dates block updates.
The JSON schema validates types and required settings; runtime validation enforces
the catalog-defined maximum across fields.

### Add a custom tool

Use a custom entry only when the standard framework cannot model the check:

```json
{
  "tools": {
    "example-sdk": {
      "Name": "Example SDK",
      "enabled": true,
      "CheckType": "custom",
      "ToolFile": "example-sdk.ps1",
      "Command": "example"
    }
  }
}
```

Start from [tools/_tool-template.ps1](../tools/_tool-template.ps1) and add the corresponding function to `tools/example-sdk.ps1`:

```powershell
function Test-Tool {
    param([string]$Progress)

    Write-Header "Checking Example SDK" -Progress $Progress
  # Resolve $installedVersion and $latestVersion, then register an update:
  if (Register-ToolUpdate `
      -Name 'Example SDK' `
      -InstalledVersion $installedVersion `
      -LatestVersion $latestVersion `
      -Command 'example update' `
      -Type 'direct') {
    Write-Warning "Example SDK update available: $installedVersion -> $latestVersion"
  }
}
```

Custom checker functions must accept a `Progress` string. After catalog selection, Tool Checker registers functions only from declared `ToolFile` files for selected, enabled tools, in catalog-ID order, then validates configured checks. `ToolFile` is a .ps1 filename directly under `tools/`, not a path or the template. Omit it when no specialized file is needed; invalid filenames and missing declared files fail startup. Filenames are never inferred from catalog IDs. Unselected, disabled, undeclared, and template files are not loaded. Workers receive the same per-tool definition registry, including private helpers. `Invoke-ToolEntryPoint` dispatches by catalog ID in a local call scope, so every file can use `Test-Tool`, `Refresh-ToolStatus`, `Invoke-ToolInstall`, and `Invoke-ToolUpdate` without name collisions. Files must define functions only and follow the public naming and private-helper region conventions in [tools/_tool-template.ps1](../tools/_tool-template.ps1).

If normal semantic version comparison applies, call `Register-ToolUpdate`; it adds a newer version to both the summary and actionable update collections. For specialized flows that manage summary state separately, call `Add-AvailableUpdate` with `Name`, `Command`, `Type`, and optional `Details` values. Specialized actions can also supply `RegistryKey` for registry alignment or `Version` for a version-specific installer.

## Output and behavior

- Green rows are installed and current, or were run in check-only mode without an update lookup.
- Yellow rows have an actionable install or update, or the latest version could not be determined.
- Orange rows identify releases still in cooldown or without a verified age.
  The Release eligibility notes below the table distinguish the two.
- Red rows identify failed updates, missing tools, or checks that timed out before inventory completed.
- A timed-out check is stopped and reported without preventing other checks from completing. A whole-check timeout shows `unknown` in red; an installed tool whose latest-version lookup did not complete shows `unknown` in yellow rather than appearing current.
- For a failed API response with a valid `Retry-After` header, Tool Checker retries once after the specified delay plus one second, if the check timeout permits. Otherwise it reports the failure and why it could not retry. API errors with a JSON message include that message and any documentation link.
- After an interactive action, Tool Checker refreshes the displayed version when a refresh handler is available.

Release APIs and package catalogs can disagree temporarily. For most Windows tools updated through WinGet, Tool Checker treats the exact package's WinGet catalog version as authoritative for both the displayed latest version and update availability. For Node.js, its official distribution index controls the displayed latest version. When WinGet lags, Tool Checker offers the architecture-specific official MSI, verifies it against Node.js's published SHA-256 checksum, and installs it silently. Machine-wide Node.js MSI upgrades trigger a just-in-time UAC consent prompt when Tool Checker is not already elevated; only the installer process receives administrator rights. Known "no applicable upgrade" responses remain retry-later conditions rather than successful updates.

On Windows, .NET SDK updates use the catalog's ordered `UpdateMethods`: WinGet first, then Microsoft's official installer if WinGet fails, including when it reports no available upgrade despite advertising the checked version. The failure output is retained, and the next method is reported as it starts. When the WinGet catalog is already known to lag, its method is skipped. The fallback resolves the exact checked SDK version and native Windows architecture from Microsoft's release metadata, verifies the published SHA-512 checksum before running the installer, requests UAC consent if needed, and confirms the version with `dotnet --list-sdks`, even if the older SDK remains installed side by side. It respects release cooldowns and is not included in unattended runs. New-major SDK actions use the same ordered methods.

On Windows, Azure Developer CLI uses its installed WinGet package version for inventory and post-update verification when available. If the package lookup fails, inventory retains the CLI-reported version. Its tool-specific comparison then applies the [upstream stable MSI encoding](https://github.com/Azure/azure-dev/blob/main/eng/scripts/Get-MsiVersion.ps1): MSI patch = `(CLI patch + 1) * 100`. Thus CLI `1.33.0` and WinGet `1.33.100` compare as equivalent, while WinGet `1.33.200` still represents a newer CLI patch. Package-to-package and CLI-to-API comparisons remain unchanged. This fallback cannot identify installer-only revisions that are not represented in the CLI version; successful WinGet inventory remains preferred.

Shared version checks live in [infra/versions.ps1](../infra/versions.ps1). A selected tool file can expose the optional `Compare-ToolVersions` entry point to override default semantic comparison without adding tool-name branches to infrastructure. The same policy governs update planning, commands, and table status; see [CONTRIBUTING.md](../CONTRIBUTING.md) for the contract.

For installed uv, Tool Checker uses stable GitHub releases and their publication timestamps to show the newest release separately from the newest one past cooldown. Updates pin the eligible version on both platforms. Windows checks WinGet availability again before removing any existing copy.

On Windows, uv installs and updates use one non-interactive WinGet path. Before installing, Tool Checker removes a registered WinGet copy, detected pipx or Cargo copies, and leftover `uv`, `uvx`, and `uvw` binaries from the current user's `.local\bin` and `.cargo\bin` directories. It then performs a clean WinGet install. This standardizes future updates without deleting uv's cache, managed Python installations, or installed tools. On Linux, uv continues to use Astral's standalone installer and `uv self update`.

## Contributing

See [CONTRIBUTING.md](../CONTRIBUTING.md) for the development workflow and the
requirements for proposing or implementing a tool catalog addition.

## License

Licensed under the terms in [`LICENSE`](../LICENSE).

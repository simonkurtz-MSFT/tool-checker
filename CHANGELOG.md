# Changelog

<!-- markdownlint-disable MD024 -->

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.13.0] - 2026-12-16

### Added

- Offer the verified official Windows installer for installed .NET SDKs when
  WinGet cannot provide an eligible update.
- Support up to five ordered install or update methods per tool, retrying
  applicable methods after failures.

### Fixed

- Prompt for verification in a new terminal instead of reporting a failed
  update when a successful Windows uv reinstall is not yet visible.
- Show the newest stable uv release past cooldown and pin updates to that version.
- Wire .NET SDK updates into the ordered method chain so a failed WinGet upgrade
  tries the verified official installer, retaining failure output and verifying
  side-by-side SDK installations correctly.

## [2.12.1] - 2026-12-04

### Changed

- Set the Node.js release cooldown to zero days.
- Check Copilot CLI releases on GitHub and update the active CLI through
  `copilot update stable` instead of updating its npm bootstrap package.
- Pin the contributor test suite to Pester 6.2.0 and the README capture
  dependencies, including wcwidth 0.9.5.

### Fixed

- Treat Git for Windows revision `.windows.1` as equivalent to the unsuffixed
  package version, without hiding later Windows revisions.
- Report the version from `copilot --version` instead of the global npm package
  version for GitHub Copilot CLI.

## [2.12.0] - 2026-11-24

### Added

- Add `-Unattended` to attempt unattended-safe installs and updates once each,
  reporting skipped operations and continuing after failures. Failed runs pause
  for inspection only in an interactive terminal; headless runs exit nonzero.

### Changed

- Remind users to check PATH or restart their terminal after installations that
  may require it, even when the command is detected.

### Fixed

- Validate Node.js version output before using it, and report an unknown version
  when it cannot be parsed.

## [2.11.0] - 2026-11-20

### Added

- Check, install, and update Dapr CLI on Windows and Linux.
- Explain whether releases are awaiting cooldown or have an unverified age below
  the status table.

### Changed

- Show newly installed tools and their detected versions in the next table, warning
  when the version cannot be verified. On Windows, refresh the current process
  PATH from persisted entries when needed to detect the installed command.

### Fixed

- Keep installed versions that match or exceed the latest release green even when
  no cooldown-safe release is available.

## [2.10.0] - 2026-11-11

### Added

- Show each tool's resolved Cooldown after Age in the status table.
- Allow per-tool release cooldowns with the default and maximum defined in the
  catalog (shipped as eight and 30 days). The runtime override still takes
  precedence for every tool.
- Apply cooldowns to non-npm release sources that provide publish dates, preserving
  informational release versions while withholding updates until they mature.

### Fixed

- Reject update registration for cooldown-blocked releases, keeping them out of
  interactive and automatic updates, including when both PowerShell rows are shown.

## [2.9.0] - 2026-10-23

### Changed

- Show `x/y` progress with the operation, tool name, and command when running
  install/update-all batches.
- Accept unambiguous numeric menu choices without Enter, recalculating choices as
  actions complete or checks rerun. Start with a comma for multi-action selections.

### Fixed

- Refresh Python versions from the installed runtime inventory after updates,
  including conventional installations, and verify the planned version before
  reporting success so the final summary does not silently retain an old version.

## [2.8.0] - 2026-10-20

### Added

- Offer an install/update-all action when multiple runnable operations remain,
  executing sequentially with catalog-declared unattended operations first.
  Registry alignment and duplicate cleanup still require individual selection.

## [2.7.1] - 2026-10-14

### Fixed

- Exclude unstable npm package builds from update candidates while retaining valid
  numeric-suffixed releases.

## [2.7.0] - 2026-10-12

### Changed

- Run the `0`, `D`, and `R` action-menu options immediately without requiring
  Enter, while retaining comma-separated numeric action selection.

### Fixed

- Include Python installations whose manager tags use named architectures such as
  `[-arm64]`, including Python 3.15, in inventory and post-update refresh results.

## [2.6.1] - 2026-10-08

### Added

- Add an interactive `[R]` option that re-runs all checks, refreshes the summary,
  and rebuilds the available actions without restarting Tool Checker.

## [2.6.0] - 2026-10-05

### Added

- Add Pi (pi.dev) inventory and npm updates through the configured registry, pinned
  to cooldown-safe production releases. Show upstream GitHub releases separately
  for information without a Git clone/build fallback.

### Fixed

- Stop timed-out checks promptly, including checks blocked in managed code or native
  process trees, while preserving nonterminating errors from parallel workers.

## [2.5.0] - 2026-09-24

### Fixed

- Compare Git for Windows tags and numeric package versions through Git's tool-owned
  version override, so equivalent Latest Released versions appear green and newer
  package revisions remain actionable.

### Changed

- Mark versions older than Installed in both latest columns with a cyan asterisk,
  explained in the legend as informational with no downgrade offered.
- Simplify the summary to Name, Installed, Latest Cooldown, Age, and Latest Released.
  Retain the checked candidate's age and existing current/unavailable dash behavior.
  Preserve the newest release as information separately from cooldown-safe update
  targets, including when the safe version is already installed. Show Latest
  Released in green when it matches the installed version.
- Move update/install commands and release-note links to the read-only `[D]`
  details option. Keep this option available in normal interactive runs even when
  no actions are available.
- Print each tool's install/update command when its action starts, including in
  Force mode.
- Read informational Latest Released versions for pnpm, npm-check-updates, and
  GitHub Copilot CLI from upstream GitHub releases, independently of registry
  mirrors. Keep cooldown-safe targets and update commands on the configured registry.

## [2.4.0] - 2026-09-23

### Added

- Track .NET 11 SDKs while it is in go-live: offer it as a new major on WinGet using
  the `Microsoft.DotNet.SDK.Preview` package and keep installed 11.0 RC SDKs updated.
  Tool Checker switches to the numbered package automatically at general availability.

### Changed

- Report failed Node.js, .NET SDK, PowerShell, and Python release lookups the same way
  as other tools and include them in the error summary.
- Custom catalog entries no longer declare `CustomFunction`; they must declare a
  `ToolFile` that defines `Test-Tool`. The catalog schema rejects the retired property.

### Fixed

- Compare Python release cycles as versions so 3.9 is no longer announced as newer
  than 3.10 on Linux.
- Keep .NET SDK update checks working when a preview SDK is installed.

## [2.3.0] - 2026-09-16

### Added

- Discover duplicate global npm and pnpm installations, show which command is active,
  and recommend removal of the older installation.
- Add a reproducible workflow for capturing README terminal images.

### Fixed

- Read the GitHub Copilot CLI installed version from npm package status when available.
- Compare semantic versions consistently when either value has a leading `v`.

## [2.2.0] - 2026-09-11

### Added

- Add an interactive first-run setup that creates the environment file and records
  the selected catalog tools.

### Changed

- Consolidate test files under the infrastructure and tool-specific test directories.
- Expand setup documentation and test coverage.

## [2.1.0] - 2026-09-09

### Added

- Add a JSON Schema for the tool catalog and schema validation tests.
- Add dedicated test suites for infrastructure and individual tool integrations.

### Changed

- Reorganize tests by infrastructure and tool ownership.

### Fixed

- Correct the Azure Bicep CLI update command.

## [2.0.0] - 2026-09-07

### Added

- Add Azure Developer CLI checks and update support.
- Add contribution guidance, issue templates, and a tool-catalog pull request template.
- Add a template for implementing specialized tool checkers.

### Changed

- Modularize the application into shared infrastructure, package-manager adapters,
  and tool-specific files.
- Move tool metadata and behavior selection into the catalog configuration.
- Expand architecture, configuration, output, parallelism, registry, and version tests.

### Fixed

- Refresh summary rows after actions complete.
- Correct Azure Developer CLI version comparison.

## [1.2.5] - 2026-09-04

### Changed

- Replace display-name-based tool selection with stable catalog IDs.
- Sort and validate selected tools through the catalog configuration.
- Expand selection and configuration test coverage.

## [1.2.4] - 2026-09-04

### Added

- Add Pester coverage for version comparison, update availability, parallel checks,
  and shared functions.

### Changed

- Set the default per-check timeout to 60 seconds.
- Centralize version comparison, latest-version lookup, update availability, and
  update-command planning.
- Run tool checks in parallel and refactor the main workflow into reusable functions.

## [1.2.3] - 2026-09-02

### Added

- Add GitHub Copilot CLI inventory and update support.

### Changed

- Highlight tool versions whose installed or latest state cannot be determined.

## [1.2.2] - 2026-09-01

### Changed

- Run Azure CLI installation silently.
- Handle npm and pnpm update paths independently.
- Fall back to an alternate Node.js installation path when needed.
- Elevate privileges for Node.js installation on Windows.

## [1.2.1] - 2026-08-31

### Added

- Select the newest mature npm package release after a release-age cooldown.
- Allow configured tools such as Git to track non-production releases.

### Changed

- Accept supported semantic-version variants while tightening prerelease detection.
- Update the documentation and screenshots for the `1.2` release line.

## [1.2.0] - 2026-08-17

### Changed

- Improve HTTP timeout handling for release checks.
- Refresh tool status after updates.
- Update execution and summary screenshots.

## [1.1.1] - 2026-08-07

### Added

- Add uv registry policy checks and alignment support.

## [1.1.0] - 2026-08-07

### Added

- Add optional registry policy checks and repair actions for npm, pnpm, pip, and
  NuGet sources.
- Query WinGet for the latest installable package version.
- Add detailed npm error reporting.

### Changed

- Sort and process configured tools alphabetically.

## [1.0.4] - 2026-08-07

### Fixed

- Correct Node.js installation behavior.
- Correct uv installation behavior.

## [1.0.3] - 2026-08-06

### Changed

- Report version checks with indeterminate results instead of treating them as
  successful comparisons.

## [1.0.2] - 2026-08-05

### Added

- Add Python Install Manager inventory and update support.

## [1.0.1] - 2026-08-04

### Added

- Display the npm and pnpm registry used for package metadata queries.
- Add more detailed error output for failed checks.

## [1.0.0] - 2026-08-03

### Added

- Add the initial PowerShell tool inventory, version checking, and update workflow.
- Add configuration for development tools, package managers, SDKs, and runtimes.

[Unreleased]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.12.1...HEAD
[2.12.1]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.12.0...2.12.1
[2.12.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.11.0...2.12.0
[2.11.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.10.0...2.11.0
[2.10.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.9.0...2.10.0
[2.9.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.8.0...2.9.0
[2.8.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.7.1...2.8.0
[2.7.1]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.7.0...2.7.1
[2.7.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.6.1...2.7.0
[2.6.1]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.6.0...2.6.1
[2.6.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.5.0...2.6.0
[2.5.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.4.0...2.5.0
[2.4.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.3.0...2.4.0
[2.3.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.2.0...2.3.0
[2.2.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.1.0...2.2.0
[2.1.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/2.0.0...2.1.0
[2.0.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.2.5...2.0.0
[1.2.5]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.2.4...1.2.5
[1.2.4]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.2.3...1.2.4
[1.2.3]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.2.2...1.2.3
[1.2.2]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.2.1...1.2.2
[1.2.1]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.2.0...1.2.1
[1.2.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.1.1...1.2.0
[1.1.1]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.1.0...1.1.1
[1.1.0]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.0.4...1.1.0
[1.0.4]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.0.3...1.0.4
[1.0.3]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.0.2...1.0.3
[1.0.2]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.0.1...1.0.2
[1.0.1]: https://github.com/simonkurtz-MSFT/tool-checker/compare/1.0.0...1.0.1
[1.0.0]: https://github.com/simonkurtz-MSFT/tool-checker/releases/tag/1.0.0

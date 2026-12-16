#Requires -Version 7.0

# Select a dated uv release and keep Windows clean reinstalls pinned to it.
#region Public entry points
function Test-Tool {
    param([string]$Progress)

    # Reuse standard installed-version discovery without its single-release lookup.
    & { $SkipUpdate = $true; Test-StandardTool -ToolName 'uv' -Progress $Progress }
    $installed = $results.Tools['uv'].Installed
    if ($SkipUpdate -or -not $installed -or $installed -eq 'unknown') { return }

    $config = $toolsConfig['uv']
    (Get-ToolState -ToolId $config.Id).LatestVersionSource = 'api'
    $released = $null
    $eligible = $null
    $page = 1
    do {
        $releases = Invoke-SafeApiRequest -Uri "$($config.ApiUrl)?per_page=10&page=$page"
        foreach ($release in $releases) {
            if ($release.draft -or $release.prerelease -or $release.tag_name -notmatch '^v?([0-9]+\.[0-9]+\.[0-9]+)\z') { continue }
            $version = $Matches[1]
            $age = Get-ReleaseAgeInfo -PublishedAt $release.published_at -CooldownDays $config.CooldownDays
            $candidate = @{ Version = $version; Age = $age }
            if (-not $released -or (Compare-SemanticVersions $version $released.Version) -gt 0) { $released = $candidate }
            if ($age.Installable -and (-not $eligible -or (Compare-SemanticVersions $version $eligible.Version) -gt 0)) { $eligible = $candidate }
        }
        $page++
    } while (-not $eligible -and $releases.Count -eq 10)
    if (-not $released) { Write-Warning 'Could not determine a stable uv release.'; return }

    $target = $eligible ?? $released
    $plan = @{
        Latest = $target.Version; LatestReleased = $released.Version; LatestCooldown = $eligible.Version
        AgeDays = $target.Age.AgeDays; Installable = [bool]$eligible
        RequiredAgeDays = $config.CooldownDays; MaturityBlocked = -not $eligible -and [bool]$target.Age
        BlockReason = if (-not $eligible) { 'no verified uv release meets the cooldown.' }
        Type = $config.UpdateType; VersionLabel = 'version'
    }
    if ($eligible -and (Test-UpdateAvailable -InstalledVersion $installed -LatestVersion $target.Version -ToolName 'uv')) {
        $plan.Command = Get-UpdateCommand -ToolName 'uv' -Installed $installed -Latest $target.Version
        if (Test-IsWindowsPlatform) {
            $availability = Test-UvWingetVersion -Version $target.Version
            if ($availability.ExitCode -ne 0) {
                $plan.Installable = $false
                $plan.BlockReason = "WinGet could not confirm uv $($target.Version): $($availability.Output)"
            }
            $plan.Arguments = @{ Version = $target.Version }
        }
    }
    Register-ReleasePlan -ToolName 'uv' -InstalledVersion $installed -Plan $plan
}

function Get-ToolOutcome {
    param([object]$Action, [int]$ExitCode, [string]$OutputText)
    $reason = if ($OutputText -match 'being used by another process|Access is denied|os error 32|failed to replace|failed to rename') { 'uv.exe is in use' } else { "'uv self update' failed" }
    @{ Status = 'Failed'; Message = "Failed: $($Action.Name) - $reason | Command: $($Action.Command) | Exit code: $ExitCode" }
}

function Invoke-ToolInstall {
    param([ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+\z')][string]$Version)

    $installCommand = 'winget install --id astral-sh.uv -e --source winget --silent --disable-interactivity --force'
    if ($Version) {
        $availability = Test-UvWingetVersion -Version $Version
        if ($availability.ExitCode -ne 0) { return $availability }
        $installCommand += " --version $Version"
    }
    # This approved action removes detected pipx/cargo installs and known user-bin
    # copies before installing through WinGet, preventing stale executables on PATH.
    $output = [System.Collections.Generic.List[string]]::new()

    try {
        if (-not (Test-CommandExists 'winget')) {
            return @{ Output = 'winget is required to install uv on Windows.'; ExitCode = 1 }
        }

        $uvCommands = @(Get-Command uv -All -ErrorAction SilentlyContinue)
        $uvPaths = @($uvCommands | ForEach-Object Source | Where-Object { $_ } | Select-Object -Unique)

        if ($uvPaths -match '\\pipx\\' -and (Test-CommandExists 'pipx')) {
            $pipxOutput = pipx uninstall uv 2>&1 | Out-String
            if ($pipxOutput) { $output.Add($pipxOutput.Trim()) }
        }
        if ($uvPaths -match '\\.cargo\\bin\\' -and (Test-CommandExists 'cargo')) {
            $cargoOutput = cargo uninstall uv 2>&1 | Out-String
            if ($cargoOutput) { $output.Add($cargoOutput.Trim()) }
        }

        $uninstall = Invoke-WingetCommand -Command 'winget uninstall --id astral-sh.uv -e --silent --disable-interactivity' -Type 'winget'
        if ($uninstall.Output) { $output.Add($uninstall.Output) }

        foreach ($binDirectory in @(
            (Join-Path $env:USERPROFILE '.local\bin'),
            (Join-Path $env:USERPROFILE '.cargo\bin')
        )) {
            foreach ($binary in @('uv.exe', 'uvx.exe', 'uvw.exe')) {
                $binaryPath = Join-Path $binDirectory $binary
                if (Test-Path -LiteralPath $binaryPath) {
                    Remove-Item -LiteralPath $binaryPath -Force -ErrorAction Stop
                    $output.Add("Removed $binaryPath")
                }
            }
        }

        $install = Invoke-WingetCommand -Command $installCommand -Type 'winget'
        if ($install.Output) { $output.Add($install.Output) }
        return @{ Output = ($output -join "`n"); ExitCode = $install.ExitCode }
    } catch {
        $output.Add((Get-DetailedErrorMessage $_))
        return @{ Output = ($output -join "`n"); ExitCode = 1 }
    }
}
#endregion

#region Private helpers
function Test-UvWingetVersion {
    param([string]$Version)
    if (-not (Test-CommandExists 'winget')) { return @{ ExitCode = 1; Output = 'winget is not available.' } }
    Invoke-WingetCommand -Command "winget show --id astral-sh.uv -e --source winget --version $Version --disable-interactivity" -Type 'winget'
}
#endregion

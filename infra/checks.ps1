# Generic inventory, version comparison, and update planning. Catalog data or a
# selected package manager owns package-specific parsing and eligibility; checks never install.
function Get-CommandVersion {
    param([string]$Command, [string]$VersionFlag = "--version")
    if ([string]::IsNullOrWhiteSpace($VersionFlag)) { $VersionFlag = "--version" }
    try   { $output = & $Command $VersionFlag 2>&1; ($output -split "`n" | Select-Object -First 1).Trim() }
    catch { "Unable to retrieve version" }
}

function Set-LatestToolVersion {
    param(
        [Parameter(Mandatory)]
        [string[]]$ToolNames,
        [AllowNull()]
        [AllowEmptyString()]
        [string]$LatestVersion,
        [bool]$ProductionReleasesOnly = $true,
        [string]$VersionLabel = 'version'
    )

    if ([string]::IsNullOrWhiteSpace($LatestVersion)) { return $false }
    if ($ProductionReleasesOnly -and -not (Test-IsProductionVersion $LatestVersion)) {
        Write-Warning "  Latest $VersionLabel '$LatestVersion' is not a full production semantic version"
        return $false
    }

    foreach ($toolName in $ToolNames) {
        if (-not $results.Tools.ContainsKey($toolName)) {
            throw "Cannot set latest version for unregistered tool '$toolName'."
        }
        $results.Tools[$toolName].Latest = $LatestVersion
    }
    $true
}

function Invoke-SafeApiRequest {
    param([string]$Uri, [int]$Timeout = $script:ApiRequestTimeout)

    $deadline = [DateTimeOffset]::UtcNow.AddSeconds($Timeout)
    if ($script:CheckDeadlineUtc -and $script:CheckDeadlineUtc -lt $deadline) {
        $deadline = $script:CheckDeadlineUtc
    }
    $retried = $false
    $requestTimeout = $Timeout
    while ($true) {
        try { return (Invoke-RestMethod -Uri $Uri -TimeoutSec $requestTimeout -ErrorAction Stop) }
        catch {
            $failure = $_
            $response = $failure.Exception.Response
            $status = if ($response -is [System.Net.Http.HttpResponseMessage]) { [int]$response.StatusCode } else { $null }
            $retryAfter = if ($response -is [System.Net.Http.HttpResponseMessage]) { $response.Headers.RetryAfter } else { $null }
            $retryNote = ''
            if (-not $retried -and $retryAfter) {
                $delay = if ($null -ne $retryAfter.Delta) {
                    [Math]::Ceiling($retryAfter.Delta.TotalSeconds) + 1
                } elseif ($null -ne $retryAfter.Date) {
                    [Math]::Max(0, [Math]::Ceiling(($retryAfter.Date - [DateTimeOffset]::UtcNow).TotalSeconds)) + 1
                } else { $null }
                if ($null -ne $delay -and $delay -ge 1) {
                    if ($delay + 1 -lt ($deadline - [DateTimeOffset]::UtcNow).TotalSeconds) {
                        Write-Warning "  API request for $Uri requested a retry; retrying in $delay seconds."
                        Start-Sleep -Seconds ([int]$delay)
                        $retried = $true
                        $requestTimeout = [Math]::Max(1, [Math]::Floor(($deadline - [DateTimeOffset]::UtcNow).TotalSeconds - 1))
                        continue
                    }
                    $retryNote = " Retry after $delay seconds exceeds the remaining check timeout; request was not retried."
                }
            }

            $details = $null
            if ($failure.ErrorDetails.Message) {
                try { $body = $failure.ErrorDetails.Message | ConvertFrom-Json -ErrorAction Stop }
                catch { $body = $null }
                if ($body.message -is [string] -and -not [string]::IsNullOrWhiteSpace($body.message)) {
                    $details = $body.message.Trim()
                    if ($body.documentation_url -is [string] -and -not [string]::IsNullOrWhiteSpace($body.documentation_url)) {
                        $details += " $($body.documentation_url.Trim())"
                    }
                }
            }
            if (-not $details) { $details = Get-DetailedErrorMessage $failure }
            $statusText = if ($status) { " (HTTP $status)" } else { '' }
            $message = "API request failed for $Uri${statusText}: $details$retryNote"
            Write-Error "  $message"
            $results.Errors += $message
            return $null
        }
    }
}

function Get-ReleaseAgeInfo {
    param([object]$PublishedAt, [int]$CooldownDays)

    $published = [DateTimeOffset]::MinValue
    if ($PublishedAt -is [DateTimeOffset] -or $PublishedAt -is [DateTime]) {
        $published = [DateTimeOffset]$PublishedAt
    } elseif (-not [DateTimeOffset]::TryParse("$PublishedAt", [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$published)) {
        Write-Warning "Could not determine release age from publish date '$PublishedAt'."
        return $null
    }
    $age = [DateTimeOffset]::UtcNow - $published.ToUniversalTime()
    @{
        PublishedAt = $published
        AgeDays = [Math]::Max(0, [Math]::Floor($age.TotalDays))
        Installable = $age.TotalDays -ge $CooldownDays
    }
}

function Set-ToolReleaseInformation {
    # Date-less sources keep their existing policy; a supplied but invalid date is never safe.
    param(
        [string]$ToolName,
        [string]$LatestVersion,
        [object]$PublishedAt,
        [int]$CooldownDays
    )

    $row = $results.Tools[$ToolName]
    $row.Latest = $LatestVersion
    if ([string]::IsNullOrWhiteSpace("$PublishedAt")) { return $true }

    $age = Get-ReleaseAgeInfo -PublishedAt $PublishedAt -CooldownDays $CooldownDays
    $installable = $null -ne $age -and $age.Installable
    $row.LatestReleased = $LatestVersion
    $row.LatestCooldown = if ($installable) { $LatestVersion } else { $null }
    $row.AgeDays = if ($age) { $age.AgeDays } else { $null }
    $row.Installable = $installable
    $row.BlockReason = if ($age) { "this release requires $CooldownDays full days of cooldown." } else { 'the release age could not be verified.' }
    if (-not $installable -and (Test-UpdateAvailable -InstalledVersion $row.Installed -LatestVersion $LatestVersion -ToolName $ToolName)) {
        if ($age) {
            $results.MaturityBlockedUpdates += @{ Name = $ToolName; AgeDays = $age.AgeDays; RequiredAgeDays = $CooldownDays }
        }
        Write-Host "  FYI only: $ToolName release $LatestVersion; $($row.BlockReason)"
    }
    [bool]$installable
}

function Get-ApiReleasePublishedAt {
    # Associate dates only with the checked candidate, not an unrelated upstream release.
    param([object]$ApiData, [string]$Version, [string]$ToolName)

    if ($ApiData.releases) {
        $files = $ApiData.releases.PSObject.Properties[$Version].Value
        $date = $files | ForEach-Object { if ($_.upload_time_iso_8601) { $_.upload_time_iso_8601 } else { $_.upload_time } } |
            Where-Object { $_ } | Sort-Object | Select-Object -First 1
        if ($date) { return $date }
    }
    $apiVersion = Get-LatestVersionFromApi -ApiData $ApiData -ToolName $ToolName
    if (-not $apiVersion -or (Compare-SemanticVersions -Version1 $apiVersion -Version2 $Version) -ne 0) { return $null }
    $ApiData.published_at
}

function Add-NotInstalledTool {
    param([string]$ToolName)
    if ($results.NotInstalled | Where-Object { $_.Name -eq $ToolName }) { return }
    $cfg = $toolsConfig[$ToolName]
    $cmds = if ($cfg -and $cfg.ContainsKey('InstallCommands')) { $cfg.InstallCommands } else { [ordered]@{} }
    $results.NotInstalled += [PSCustomObject]@{ Name = $ToolName; ToolId = $cfg.Id; InstallCommands = $cmds }
}

function Add-AvailableUpdate {
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Command,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Type,
        [string]$Details = '',
        [string]$RegistryKey,
        [string]$Version,
        [string]$OwnerId = (Get-ResultToolId -Name $Name),
        [string]$ItemId = $Name,
        [string]$Executor,
        [hashtable]$Arguments = @{},
        [string]$ExecutionMode
    )

    $entry = [ordered]@{
        Name = $Name
        Command = $Command
        Type = $Type
        Details = $Details
        ToolId = $OwnerId
        ItemId = $ItemId
        Operation = 'Update'
        Executor = $Executor
        EntryPoint = if ($Executor -eq 'tool') { 'Invoke-ToolUpdate' } else { $null }
        Arguments = $Arguments
        ExecutionMode = $ExecutionMode
        ReleaseNotesUrl = (Get-OwnedConfiguration -ToolId $OwnerId).ReleaseNotesUrl
    }
    if ($PSBoundParameters.ContainsKey('RegistryKey')) { $entry.RegistryKey = $RegistryKey }
    if ($PSBoundParameters.ContainsKey('Version')) { $entry.Version = $Version }
    # Plans leave workers fully resolved; later UI/job code must not guess their executor.
    $results.AvailableUpdates += (Resolve-ActionMetadata -Action $entry)
}

function Register-ToolUpdate {
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,
        [Parameter(Mandatory)]
        [string]$InstalledVersion,
        [Parameter(Mandatory)]
        [string]$LatestVersion,
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Command,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Type
    )

    $row = $results.Tools[$Name]
    if ($row -and $row.ContainsKey('Installable') -and -not $row.Installable) { return $false }

    if (-not (Test-UpdateAvailable -InstalledVersion $InstalledVersion -LatestVersion $LatestVersion -ToolName $Name)) {
        return $false
    }

    $results.Updates += $Name
    Add-AvailableUpdate -Name $Name -Command $Command -Type $Type -Details "$InstalledVersion -> $LatestVersion" -Version $LatestVersion
    $true
}

function Test-StandardTool {
    param([string]$ToolName, [string]$Progress)

    $config = $toolsConfig[$ToolName]
    Write-Header "Checking $ToolName" -Progress $Progress
    Update-ToolInstallationDiscovery -ToolName $ToolName

    if (-not (Test-CommandExists $config.Command)) {
        Write-Error "$ToolName not installed"
        Add-NotInstalledTool $ToolName
        return
    }

    # Obtain raw version output
    if ($config.VersionCommand) {
        try   { $raw = Invoke-Expression "$($config.VersionCommand) 2>&1" }
        catch { $raw = "Unable to retrieve version" }
    } else {
        $raw = Get-CommandVersion $config.Command $config.VersionFlag
    }

    # Extract installed version
    $version = Get-InstalledVersionFromOutput -ToolName $ToolName -Output $raw
    if (-not $version) {
        Write-Warning "Could not parse $ToolName version"
        $results.Tools[$ToolName] = @{ ToolId = $config.Id; Installed = "unknown"; Latest = "" }
        return
    }

    Write-Success "$ToolName installed: $version"
    $results.Tools[$ToolName] = @{ ToolId = $config.Id; Installed = $version; Latest = ""; ReleaseNotesUrl = $config.ReleaseNotesUrl }

    if (-not $SkipUpdate) {
        Get-StandardToolUpdates -ToolName $ToolName -InstalledVersion $version -RawOutput $raw
    }
}

function Get-InstalledVersionFromOutput {
    param([string]$ToolName, [object]$Output)

    $config    = $toolsConfig[$ToolName]
    $extractor = $config.VersionExtractor
    $versionState = Get-ToolState -ToolId $config.Id
    $versionState.InstalledVersionSource = 'command'
    $packageManager = Get-ConfiguredPackageManager -Configuration $config -Operation 'InstalledVersion'
    if ($packageManager) {
        $packageVersion = Invoke-PackageManagerOperation -PackageManager $packageManager -Operation 'Get-InstalledVersion' -Arguments @{ ToolName = $ToolName }
        if ($packageVersion) {
            $versionState.InstalledVersionSource = $packageManager
            return $packageVersion
        }
    }
    $outputStr = if ($Output -is [array]) { $Output -join "`n" } else { "$Output" }
    if ([string]::IsNullOrWhiteSpace($outputStr) -or $outputStr.Trim() -eq 'Unable to retrieve version') {
        return $null
    }

    switch ($extractor) {
        "jsonProperty" {
            try   { ($outputStr | ConvertFrom-Json).($config.VersionProperty) }
            catch { $null }
        }
        # Simple parser variations belong in catalog properties, not product-name cases.
        default {
            # Use VersionParseRegex from JSON; fall back to stripping a leading 'v'
            $firstLine = if ($config.ParseEntireVersionOutput) { $outputStr } else { ($outputStr -split "`n" | Select-Object -First 1).Trim() }
            if ($config.VersionParseRegex -and $firstLine -match $config.VersionParseRegex) {
                $Matches[1]
            } elseif ($config.ParseEntireVersionOutput) {
                $null
            } else {
                $firstLine -replace '^v', ''
            }
        }
    }
}

function Get-LatestVersionFromApi {
    param([object]$ApiData, [string]$ToolName)

    $config = $toolsConfig[$ToolName]
    $extractor = $config.VersionExtractor

    if ($config.ApiVersionProperty) {
        $value = $ApiData
        foreach ($property in ($config.ApiVersionProperty -split '\.')) {
            if ($null -eq $value) { return $null }
            $value = $value.$property
        }
        return $value
    }
    if ($config.ApiVersionRegex) {
        if ($ApiData.tag_name -match $config.ApiVersionRegex) { return $Matches[1] }
        return $null
    }

    $packageManager = Get-ConfiguredPackageManager -Configuration $config -Operation 'ApiVersion'
    if ($packageManager) { return Invoke-PackageManagerOperation -PackageManager $packageManager -Operation 'Get-LatestVersion' -Arguments @{ ToolName = $ToolName; ApiData = $ApiData } }
    if ($ApiData.tag_name) { $ApiData.tag_name -replace '^v', '' }
    elseif ($ApiData.version) { $ApiData.version }
    elseif ($ApiData.release) { $ApiData.release }
    else { $null }
}

function Get-StandardToolUpdates {
    param([string]$ToolName, [string]$InstalledVersion, [object]$RawOutput = $null)

    $config = $toolsConfig[$ToolName]
    Write-Host "  Checking for $ToolName updates..."

    $packageManager = Get-ConfiguredPackageManager -Configuration $config -Operation 'Release'
    $versionState = Get-ToolState -ToolId $config.Id
    $versionState.LatestVersionSource = if ($packageManager) { $packageManager } elseif ($config.UpdateParseRegex) { 'command' } else { 'api' }
    if ($packageManager) {
        $plan = Invoke-PackageManagerOperation -PackageManager $packageManager -Operation 'Get-ReleasePlan' -Arguments @{ ToolName = $ToolName; InstalledVersion = $InstalledVersion }
        if ($plan) { Register-ReleasePlan -ToolName $ToolName -InstalledVersion $InstalledVersion -Plan $plan }
        return
    }

    # Resolve the latest version from self-reported output or the API, then register once.
    try {
        $publishedAt = $null
        $versionLabel = 'version'
        if ($config.UpdateParseRegex) {
            $outputStr = if ($RawOutput -is [array]) { $RawOutput -join ' ' } else { "$RawOutput" }
            if ($outputStr -notmatch $config.UpdateParseRegex) {
                $results.Tools[$ToolName].Latest = $InstalledVersion
                Write-Success "$ToolName is up to date"
                return
            }
            $latestVersion = "$($Matches[1])".Trim().TrimEnd('.')
            $versionLabel = 'reported version'
            if ($config.ApiUrl) {
                $apiData = Invoke-SafeApiRequest -Uri $config.ApiUrl
                if ($apiData) { $publishedAt = Get-ApiReleasePublishedAt -ApiData $apiData -Version $latestVersion -ToolName $ToolName }
            }
        } else {
            if (-not $config.ApiUrl) { Write-Warning "  No API endpoint configured for $ToolName"; return }
            $apiData = Invoke-SafeApiRequest -Uri $config.ApiUrl
            if (-not $apiData) { return }
            $latestVersion = Get-LatestVersionFromApi -ToolName $ToolName -ApiData $apiData
            if (-not $latestVersion) { Write-Warning "  Could not determine latest version"; return }
            $publishedAt = Get-ApiReleasePublishedAt -ApiData $apiData -Version $latestVersion -ToolName $ToolName
        }

        if (-not (Set-LatestToolVersion -ToolNames $ToolName -LatestVersion $latestVersion -ProductionReleasesOnly $config.ProductionReleasesOnly -VersionLabel $versionLabel)) { return }
        if (-not (Set-ToolReleaseInformation -ToolName $ToolName -LatestVersion $latestVersion -PublishedAt $publishedAt -CooldownDays $config.CooldownDays)) { return }
        $updateCommand = Get-UpdateCommand -ToolName $ToolName -Installed $InstalledVersion -Latest $latestVersion
        if (Register-ToolUpdate -Name $ToolName -InstalledVersion $InstalledVersion -LatestVersion $latestVersion -Command $updateCommand -Type $config.UpdateType) {
            Write-Warning "  $ToolName has available updates: $InstalledVersion -> $latestVersion"
            if ($config.ReleaseNotesUrl) { Write-Host "  Release notes: $($config.ReleaseNotesUrl)" }
        } else {
            Write-Success "$ToolName is up to date"
        }
    } catch {
        Write-Warning "  Could not check $ToolName updates: $_"
    }
}

function Register-ReleasePlan {
    # Consume the package manager's eligibility and exact command, including blocked releases
    # that remain visible for information but must not enter the executable action list.
    param([string]$ToolName, [string]$InstalledVersion, [hashtable]$Plan)
    $config = Get-ToolConfiguration -ToolName $ToolName
    $latest = $Plan.Latest
    $row = $results.Tools[$ToolName]
    foreach ($property in @('LatestCooldown', 'LatestReleased')) {
        if ($Plan.ContainsKey($property)) { $row[$property] = $Plan[$property] }
    }
    if (-not (Set-LatestToolVersion -ToolNames $ToolName -LatestVersion $latest -ProductionReleasesOnly $config.ProductionReleasesOnly -VersionLabel $Plan.VersionLabel)) { return }
    $row.AgeDays = $Plan.AgeDays
    $row.Installable = $Plan.Installable
    $row.BlockReason = $Plan.BlockReason
    if (Test-UpdateAvailable -InstalledVersion $InstalledVersion -LatestVersion $latest -ToolName $ToolName) {
        if (-not $Plan.Installable) {
            Write-Host "  FYI only: $ToolName release $latest$($Plan.AgeLabel); $($Plan.BlockReason)"
            if ($Plan.MaturityBlocked) { $results.MaturityBlockedUpdates += @{ Name = $ToolName; AgeDays = $Plan.AgeDays; RequiredAgeDays = $Plan.RequiredAgeDays } }
        } else {
            $results.Updates += $ToolName
            Write-Warning "  $ToolName has available updates$($Plan.SourceLabel): $InstalledVersion -> $latest$($Plan.AgeLabel)"
            if (-not $SkipUpdate) {
                if ($config.ReleaseNotesUrl) { Write-Host "  Release notes: $($config.ReleaseNotesUrl)" }
                Add-AvailableUpdate -Name $ToolName -Command $Plan.Command -Type $Plan.Type -Details "$InstalledVersion -> $latest" -Version $latest -Arguments ($Plan.Arguments ?? @{})
            }
        }
    } else { Write-Success "$ToolName is up to date$($Plan.CurrentLabel)" }
}

function Refresh-ToolVersion {
    # Dynamic rows route by owner ID; a tool may refresh its entire managed inventory.
    param([string]$ToolName, [switch]$InitializeInventory)
    try {
        $owner = Get-ResultToolId -Name $ToolName
        $config = Get-OwnedConfiguration -ToolId $owner
        if (-not $config) { Write-Warning "  Tool configuration not found: $ToolName"; return $false }

        if ($InitializeInventory -and $config.CheckType -eq 'custom' -and $config.Id -and
            $script:ToolDefinitions.ContainsKey($config.Id) -and $script:ToolDefinitions[$config.Id].ContainsKey('Test-Tool')) {
            & {
                $SkipUpdate = $true
                Invoke-ToolEntryPoint -ToolId $config.Id -EntryPoint 'Test-Tool' | Out-Null
            }
        } elseif ($config.Id -and $script:ToolDefinitions.ContainsKey($config.Id) -and $script:ToolDefinitions[$config.Id].ContainsKey('Refresh-ToolStatus')) {
            Invoke-ToolEntryPoint -ToolId $config.Id -EntryPoint 'Refresh-ToolStatus' -Arguments @{ ToolName = $ToolName }
        } else {
            Refresh-StandardVersion -ToolName $ToolName -Config $config
        }
        return $true
    } catch {
        Write-Warning "  Error refreshing version for ${ToolName}: $_"
        return $false
    }
}

function Update-ToolInstallationDiscovery {
    param([string]$ToolName)
    $config = Get-ToolConfiguration -ToolName $ToolName
    $packageManager = Get-ConfiguredPackageManager -Configuration $config -Operation 'Installations'
    if (-not $packageManager) { return }
    $state = Get-ToolState -ToolId $config.Id
    $state.Installations = @(Invoke-PackageManagerOperation -PackageManager $packageManager -Operation 'Get-Installations' -Arguments @{ ToolName = $ToolName })
    $state.ResolvedCommandPath = (Get-Command -Name $config.Command -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}

function Refresh-StandardVersion {
    param([string]$ToolName, [hashtable]$Config)
    Update-ToolInstallationDiscovery -ToolName $ToolName
    if (-not (Test-CommandExists $Config.Command)) { return }
    $version = Get-CommandVersion $Config.Command $Config.VersionFlag
    if ($version -and $version -notmatch "Unable to retrieve") {
        $installedVersion = Get-InstalledVersionFromOutput -ToolName $ToolName -Output $version
        if ($installedVersion) { $results.Tools[$ToolName].Installed = $installedVersion }
    }
}

function Get-UpdateCommand {
    param([string]$ToolName, [string]$Installed, [string]$Latest)
    if (-not $Latest -or $Latest -eq "-" -or -not (Test-UpdateAvailable -InstalledVersion $Installed -LatestVersion $Latest -ToolName $ToolName)) { return "" }
    if ($ToolName -in $results.MaturityBlockedUpdates.Name) { return "" }
    if ($results.Tools.ContainsKey($ToolName) -and $results.Tools[$ToolName].ContainsKey('Installable') -and -not $results.Tools[$ToolName].Installable) { return "" }

    # A planned command can pin a verified release; never replace it with a moving tag.
    $availableUpdate = $results.AvailableUpdates | Where-Object { $_.Name -eq $ToolName } | Select-Object -First 1
    if ($availableUpdate) { return $availableUpdate.Command }

    if ($results.Tools.ContainsKey($ToolName) -and $results.Tools[$ToolName].Covered) { return '' }

    if (-not $toolsConfig.Contains($ToolName)) { return '' }
    $config = $toolsConfig[$ToolName]
    if ($config.ReleasePackageManager) { return '' }
    (Get-PlatformConfigurationValue -Configuration $config -Property 'UpdateCommand').Replace('{latest}', $Latest)
}

function Get-ReleaseNotesUrl {
    param([string]$ToolName)
    $config = Get-OwnedConfiguration -ToolId (Get-ResultToolId -Name $ToolName)
    if ($config) { return $config.ReleaseNotesUrl }
    ''
}

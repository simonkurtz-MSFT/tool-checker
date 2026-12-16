# Catalog/env parsing, selection, defaults, and validation. Readers return snapshots
# without loading tools or publishing shared state; bootstrap owns those later steps.
function Assert-CooldownDays {
    param(
        [object]$Value,
        [Parameter(Mandatory)][long]$MaximumCooldownDays,
        [string]$Context = 'CooldownDays'
    )

    if (($Value -isnot [int] -and $Value -isnot [long]) -or $Value -lt 0 -or $Value -gt $MaximumCooldownDays) {
        throw "$Context must be a nonnegative integer no greater than $MaximumCooldownDays."
    }
}

function Get-ToolSortKey {
    param([string]$ToolName, [object]$Configuration, [object]$Row)
    $group = if ($Configuration.SortGroup) { $Configuration.SortGroup } else { $ToolName }
    $order = if ($Configuration.SortOrder) { $Configuration.SortOrder } else { 0 }
    $version = $null
    # Invert padded numeric components to sort versions descending within a text key.
    if ($Configuration.SortVersionsDescending -and [version]::TryParse("$($Row.Installed)", [ref]$version)) {
        return "$group|$order|{0:D10}.{1:D10}.{2:D10}" -f (
            [int]::MaxValue - $version.Major
        ), ([int]::MaxValue - $version.Minor), ([int]::MaxValue - [Math]::Max(0, $version.Build))
    }
    "$group|$order|$ToolName"
}

function Get-ToolCatalogSelection {
    param(
        [Parameter(Mandatory)][object]$Tools,
        [string[]]$RequestedToolIds = @()
    )

    $catalogToolIds = @()
    $catalogToolNames = @()
    $catalogEntries = @($Tools.PSObject.Properties | ForEach-Object {
        if ($_.Name -notmatch '^[a-z][a-z0-9-]*$') {
            throw "Tool catalog ID '$($_.Name)' must use lowercase letters, numbers, and hyphens."
        }
        if ([string]::IsNullOrWhiteSpace("$($_.Value.Name)")) {
            throw "Tool catalog entry '$($_.Name)' requires a display Name."
        }
        if ($_.Value.Name -in $catalogToolNames) {
            throw "Tool catalog display Name '$($_.Value.Name)' must be unique."
        }
        $catalogToolIds += $_.Name
        $catalogToolNames += $_.Value.Name
        [PSCustomObject]@{ Id = $_.Name; Name = $_.Value.Name; Configuration = $_.Value }
    } | Sort-Object { Get-ToolSortKey -ToolName $_.Name -Configuration $_.Configuration })

    $unknownToolIds = @($RequestedToolIds | Where-Object { $_ -notin $catalogToolIds })
    if ($unknownToolIds) {
        throw "TOOL_CHECKER_TOOLS contains unknown catalog ID(s): $($unknownToolIds -join ', ')"
    }

    [PSCustomObject]@{
        CatalogToolIds = $catalogToolIds
        SelectedEntries = @($catalogEntries | Where-Object { -not $RequestedToolIds -or $_.Id -in $RequestedToolIds })
    }
}

function Read-DotEnvFile {
    # Parse optional assignments as data; never evaluate shell expressions or set env vars.
    param([string]$Path)

    $values = [ordered]@{}
    if (-not (Test-Path -LiteralPath $Path)) { return $values }

    foreach ($line in Get-Content -LiteralPath $Path) {
        $trimmed = $line.Trim()
        if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
        if ($trimmed.StartsWith('export ')) { $trimmed = $trimmed.Substring(7).TrimStart() }
        if ($trimmed -notmatch '^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') { continue }

        $key = $Matches[1]
        $value = $Matches[2].Trim()
        if ($value.Length -ge 2 -and (
            ($value.StartsWith('"') -and $value.EndsWith('"')) -or
            ($value.StartsWith("'") -and $value.EndsWith("'"))
        )) {
            $value = $value.Substring(1, $value.Length - 2)
        } else {
            $value = ($value -replace '\s+#.*$', '').Trim()
        }
        $values[$key] = $value
    }
    $values
}

function Initialize-ToolCheckerEnvironment {
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][string]$EnvFile,
        [Parameter(Mandatory)][string]$TemplatePath
    )

    if (-not (Test-Path -LiteralPath $TemplatePath -PathType Leaf)) {
        throw "Environment template file not found: $TemplatePath"
    }
    $toolsJson = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
    $catalog = Get-ToolCatalogSelection -Tools $toolsJson.tools
    $availableTools = @($catalog.SelectedEntries | Where-Object { $_.Configuration.enabled -ne $false })
    if ($availableTools.Count -eq 0) {
        throw 'Tool Checker setup found no enabled tools in the catalog.'
    }

    Write-Host 'Tool Checker setup'
    Write-Host ''
    Write-Host "No environment file was found at: $EnvFile"
    Write-Host ''

    Write-Host 'Select tools to check (comma-separated numbers), press Enter for all tools, or enter 0 to exit:'
    Write-Host ''
    Write-Host '  0. Exit setup'
    Write-Host ''
    for ($index = 0; $index -lt $availableTools.Count; $index++) {
        Write-Host ("  {0}. {1}" -f ($index + 1), $availableTools[$index].Name)
    }

    Write-Host ''

    while ($true) {
        $response = (Read-Host 'Tools').Trim()
        if (-not $response) {
            $selectedToolIds = @($availableTools.Id)
            break
        }
        if ($response -eq '0') {
            Write-Host ''
            Write-Host "Setup cancelled. Exiting Tool Checker.`n"
            return $false
        }

        $selections = @($response -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $selectionNumbers = [System.Collections.Generic.List[int]]::new()
        $validSelections = $selections.Count -gt 0
        foreach ($selection in $selections) {
            $selectionNumber = 0
            if (-not [int]::TryParse($selection, [ref]$selectionNumber) -or
                $selectionNumber -lt 1 -or $selectionNumber -gt $availableTools.Count) {
                $validSelections = $false
                break
            }
            $selectionNumbers.Add($selectionNumber)
        }
        if ($validSelections) {
            $selectedToolIds = @($selectionNumbers | ForEach-Object { $availableTools[$_ - 1].Id } | Select-Object -Unique)
            break
        }
        Write-Warning "Enter 0 to exit, or numbers from 1 to $($availableTools.Count), separated by commas."
    }

    $parentDirectory = Split-Path -Parent $EnvFile
    if ($parentDirectory -and -not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $parentDirectory -Force
    }
    $template = Get-Content -LiteralPath $TemplatePath -Raw
    $toolSelection = "TOOL_CHECKER_TOOLS=$($selectedToolIds -join ',')"
    if ($template -notmatch '(?m)^\s*#?\s*TOOL_CHECKER_TOOLS=.*$') {
        throw "Environment template does not contain a TOOL_CHECKER_TOOLS entry: $TemplatePath"
    }
    $environmentContent = $template -replace '(?m)^\s*#?\s*TOOL_CHECKER_TOOLS=.*$', $toolSelection
    Set-Content -LiteralPath $EnvFile -Value $environmentContent -Encoding utf8 -NoNewline
    Write-Host "Saved tool selection to: $EnvFile`n"
    return $true
}

function Assert-ToolActionMethods {
    param([string]$ToolName, [hashtable]$ToolEntry)

    foreach ($property in @('InstallMethods', 'UpdateMethods')) {
        if (-not $ToolEntry.ContainsKey($property)) { continue }
        $methods = $ToolEntry[$property]
        if ($methods -isnot [array] -or $methods.Count -lt 1 -or $methods.Count -gt 5) {
            throw "Tool '$ToolName' property '$property' must contain one to five methods."
        }
        foreach ($method in $methods) {
            $allowed = @('Platforms', 'Command', 'Executor', 'EntryPoint', 'ExecutionMode', 'OutcomePackageManager', 'Arguments', 'Unattended')
            if ($method -isnot [pscustomobject] -or @($method.PSObject.Properties.Name | Where-Object { $_ -notin $allowed }).Count) {
                throw "Tool '$ToolName' property '$property' contains an invalid method."
            }
            if ($method.Platforms -isnot [array] -or $method.Platforms.Count -eq 0 -or
                @($method.Platforms | Where-Object { $_ -notin @('Windows (amd64)', 'Windows (arm64)', 'Linux (amd64)', 'Linux (arm64)') }).Count -or
                @($method.Platforms | Select-Object -Unique).Count -ne $method.Platforms.Count -or
                $method.Command -isnot [string] -or [string]::IsNullOrWhiteSpace($method.Command)) {
                throw "Tool '$ToolName' property '$property' requires valid platforms and a nonblank command."
            }
            if (($null -ne $method.Unattended -and $method.Unattended -isnot [bool]) -or
                ($method.ExecutionMode -and $method.ExecutionMode -notin @('Job', 'CurrentSession')) -or
                ($method.Executor -and $method.Executor -notin @('command', 'tool') -and $method.Executor -notmatch '^[a-z0-9][a-z0-9-]*\.ps1$') -or
                ($method.Executor -eq 'tool' -and $method.EntryPoint -ne "Invoke-Tool$($property -replace 'Methods$', '')") -or
                ($method.EntryPoint -and $method.EntryPoint -notin @('Invoke-ToolInstall', 'Invoke-ToolUpdate')) -or
                ($method.OutcomePackageManager -and $method.OutcomePackageManager -notmatch '^[a-z0-9][a-z0-9-]*\.ps1$') -or
                ($null -ne $method.Arguments -and ($method.Arguments -isnot [pscustomobject] -or @($method.Arguments.PSObject.Properties | Where-Object { $_.Value -isnot [string] }).Count))) {
                throw "Tool '$ToolName' property '$property' contains invalid execution metadata."
            }
            foreach ($platform in $method.Platforms) {
                $declared = @($ToolEntry.PackageManagerFiles)
                if ($platform -like 'Windows *') { $declared += @($ToolEntry.WindowsPackageManagerFiles) }
                foreach ($manager in @($method.Executor, $method.OutcomePackageManager)) {
                    if ($manager -and $manager -notin @('command', 'tool') -and $manager -notin $declared) {
                        throw "Tool '$ToolName' property '$property' requires package manager '$manager' to be declared for $platform."
                    }
                }
            }
        }
    }
}

function Read-ToolCheckerConfiguration {
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][string]$EnvFile,
        [bool]$HasCooldownOverride = $false,
        [int]$CooldownDays
    )

    $toolsConfig = [ordered]@{}
    $toolsJson = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
    $maximumCooldownDays = $toolsJson.settings.MaximumCooldownDays
    if (($maximumCooldownDays -isnot [int] -and $maximumCooldownDays -isnot [long]) -or $maximumCooldownDays -lt 0) {
        throw 'Catalog settings.MaximumCooldownDays must be a nonnegative integer.'
    }
    $catalogCooldownDays = $toolsJson.settings.CooldownDays
    # Validate the catalog even with an override; explicit presence makes zero meaningful.
    Assert-CooldownDays -Value $catalogCooldownDays -MaximumCooldownDays $maximumCooldownDays -Context 'Catalog settings.CooldownDays'
    Assert-CooldownDays -Value $CooldownDays -MaximumCooldownDays $maximumCooldownDays -Context 'Runtime CooldownDays'
    $resolvedCooldownDays = if ($HasCooldownOverride) { $CooldownDays } else { [int]$catalogCooldownDays }
    $resolvedEnvFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($EnvFile)
    $registryEnvironment = Read-DotEnvFile -Path $resolvedEnvFile
    $requestedToolIds = @()
    if ($registryEnvironment.Contains('TOOL_CHECKER_TOOLS') -and $registryEnvironment.TOOL_CHECKER_TOOLS) {
        $requestedToolIds = @($registryEnvironment.TOOL_CHECKER_TOOLS -split ',' |
            ForEach-Object { $_.Trim().ToLowerInvariant() } |
            Where-Object { $_ } |
            Select-Object -Unique)
    }

    $catalogSelection = Get-ToolCatalogSelection -Tools $toolsJson.tools -RequestedToolIds $requestedToolIds
    foreach ($catalogEntry in $catalogSelection.SelectedEntries) {
        $toolName = "$($catalogEntry.Name)"
        $jsonTool = $catalogEntry.Configuration
        $toolEntry = @{}
        foreach ($prop in $jsonTool.PSObject.Properties) {
            if ($prop.Name -eq "InstallCommands") {
                $ordered = [ordered]@{}
                foreach ($property in $prop.Value.PSObject.Properties) { $ordered[$property.Name] = $property.Value }
                $toolEntry["InstallCommands"] = $ordered
            } else {
                $toolEntry[$prop.Name] = $prop.Value
            }
        }
        $toolEntry['Id'] = $catalogEntry.Id
        if ($toolEntry.ContainsKey('CooldownDays')) {
            Assert-CooldownDays -Value $toolEntry.CooldownDays -MaximumCooldownDays $maximumCooldownDays -Context "Tool '$toolName' property 'CooldownDays'"
        }
        if ($HasCooldownOverride -or -not $toolEntry.ContainsKey('CooldownDays')) {
            $toolEntry['CooldownDays'] = $resolvedCooldownDays
        }
        foreach ($property in @(
            'InstallUnattended', 'UpdateUnattended', 'WindowsInstallUnattended', 'WindowsUpdateUnattended',
            'InstallMayRequireTerminalRestart', 'WindowsInstallMayRequireTerminalRestart',
            'UpdateMayRequireTerminalRestart', 'WindowsUpdateMayRequireTerminalRestart'
        )) {
            if ($toolEntry.ContainsKey($property) -and $toolEntry[$property] -isnot [bool]) {
                throw "Tool '$toolName' property '$property' must be a boolean."
            }
        }
        Assert-ToolActionMethods -ToolName $toolName -ToolEntry $toolEntry
        # Default only missing keys so an explicit false value survives configuration loading.
        if (-not $toolEntry.ContainsKey('ProductionReleasesOnly')) {
            $toolEntry['ProductionReleasesOnly'] = $true
        }
        if (-not $toolEntry.ContainsKey('Enabled')) {
            $toolEntry['Enabled'] = $true
        }
        $toolsConfig[$toolName] = $toolEntry
    }

    [PSCustomObject]@{
        ToolsConfiguration = $toolsConfig
        CatalogToolIds = $catalogSelection.CatalogToolIds
        ResolvedEnvFile = $resolvedEnvFile
        RegistryEnvironment = $registryEnvironment
        CooldownDays = $resolvedCooldownDays
        MaximumCooldownDays = $maximumCooldownDays
    }
}

function Get-ToolConfiguration {
    param(
        [Parameter(Mandatory)]
        [string]$ToolName,
        [string[]]$RequiredProperties = @()
    )

    if (-not $toolsConfig.Contains($ToolName)) {
        throw "Tool configuration not found: $ToolName"
    }

    $config = $toolsConfig[$ToolName]
    foreach ($propertyName in $RequiredProperties) {
        if (-not $config.ContainsKey($propertyName) -or [string]::IsNullOrWhiteSpace("$($config[$propertyName])")) {
            throw "Tool '$ToolName' requires configuration property '$propertyName'."
        }
    }
    $config
}

function Assert-ToolConfigurations {
    # Run after selected definitions are registered so custom entry points can be verified.
    foreach ($toolName in $toolsConfig.Keys) {
        $config = $toolsConfig[$toolName]
        if (-not $config.Enabled) { continue }
        if ($config.CheckType -notin @('standard', 'custom')) {
            throw "Tool '$toolName' has unsupported CheckType '$($config.CheckType)'."
        }

        $requiredProperties = @('UpdateType', 'UpdateCommand')
        if ($config.CheckType -eq 'standard') {
            $requiredProperties += @('Command', 'ApiUrl')
            if ([string]::IsNullOrWhiteSpace("$($config.VersionFlag)") -and [string]::IsNullOrWhiteSpace("$($config.VersionCommand)")) {
                throw "Standard tool '$toolName' requires either 'VersionFlag' or 'VersionCommand'."
            }
        } else {
            $requiredProperties += @('ToolFile')
            $requiredProperties += @($config.RequiredProperties | Where-Object { $_ })
        }

        $config = Get-ToolConfiguration -ToolName $toolName -RequiredProperties $requiredProperties
        $definitions = if ($config.Id) { $script:ToolDefinitions[$config.Id] }
        if ($config.CheckType -eq 'custom' -and (-not $definitions -or -not $definitions.ContainsKey('Test-Tool'))) {
            throw "Custom tool '$toolName' requires its ToolFile to define Test-Tool."
        }
        foreach ($property in @('InstallMethods', 'UpdateMethods')) {
            foreach ($method in $config[$property]) {
                if ($script:PlatformKey -in $method.Platforms -and $method.Executor -eq 'tool' -and
                    (-not $definitions -or -not $definitions.ContainsKey($method.EntryPoint))) {
                    throw "Tool '$toolName' property '$property' requires its ToolFile to define $($method.EntryPoint)."
                }
            }
        }
    }
}
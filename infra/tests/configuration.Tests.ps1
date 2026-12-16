# Configuration loading/snapshot contracts using temporary catalog and env fixtures.
# Isolated sessions verify that readers do not load tools or replace caller state.
BeforeAll {
    $repositoryPath = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $scriptPath = Join-Path $repositoryPath 'tool-checker.ps1'
    $configurationPath = Join-Path $repositoryPath 'infra/configuration.ps1'
    $testEnvFile = Join-Path ([System.IO.Path]::GetTempPath()) "configuration-tests-$([guid]::NewGuid()).env"
    . $scriptPath -EnvFile $testEnvFile
    $toolsJson = Get-Content (Join-Path $repositoryPath 'tool-checker.json') -Raw | ConvertFrom-Json
}

Describe 'Configuration infrastructure' {
    It 'defines functions only and loads each from the configuration file' {
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($configurationPath, [ref]$null, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0
        @($ast.EndBlock.Statements | Where-Object { $_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst] }).Count | Should -Be 0
        $ast.EndBlock.Statements.Count | Should -Be 8
        foreach ($definition in $ast.EndBlock.Statements) {
            (Get-Command $definition.Name).ScriptBlock.File | Should -Be $configurationPath
        }
        @(& { . $configurationPath } *>&1).Count | Should -Be 0
    }

    It 'fails clearly for missing <Infrastructure> infrastructure while Version remains independent' -TestCases @(
        @{ Infrastructure = 'configuration' }
        @{ Infrastructure = 'output' }
        @{ Infrastructure = 'results' }
        @{ Infrastructure = 'runtime' }
        @{ Infrastructure = 'versions' }
        @{ Infrastructure = 'checks' }
        @{ Infrastructure = 'actions' }
        @{ Infrastructure = 'parallel' }
        @{ Infrastructure = 'package-managers' }
        @{ Infrastructure = 'registry' }
    ) {
        param($Infrastructure)

        $appRoot = Join-Path $TestDrive "missing-$Infrastructure"
        $null = New-Item -ItemType Directory -Path $appRoot
        Copy-Item $scriptPath -Destination $appRoot
        Copy-Item (Join-Path (Split-Path $scriptPath) 'infra') -Destination $appRoot -Recurse
        $missingPath = Join-Path $appRoot "infra/$Infrastructure.ps1"
        Remove-Item -LiteralPath $missingPath
        $copiedScript = Join-Path $appRoot 'tool-checker.ps1'
        $message = try {
            & { . $copiedScript -EnvFile (Join-Path $appRoot 'missing.env') }
        } catch { $_.Exception.Message }
        $label = (Get-Culture).TextInfo.ToTitleCase($Infrastructure)
        $loadedScriptRoot = Split-Path (Get-Command -Name $copiedScript).ScriptBlock.File
        $expectedPath = Join-Path $loadedScriptRoot "infra/$Infrastructure.ps1"
        $message | Should -Be "$label infrastructure file not found: $expectedPath"
        (& $copiedScript -Version) | Should -Be $script:ToolCheckerVersion
    }

    It 'ships the lookup helper to workers without configuration readers or startup validation' {
        $functionBlock = Get-ParallelCheckFunctionBlock
        $functionBlock | Should -Match 'function Get-ToolConfiguration'
        $functionBlock | Should -Not -Match 'function Read-ToolCheckerConfiguration|function Read-DotEnvFile|function Get-ToolCatalogSelection|function Assert-ToolConfigurations|function Get-ToolSortKey'
    }
}

Describe 'Configuration snapshots' {
    BeforeEach {
        $fixtureCatalog = Join-Path $TestDrive 'catalog.json'
        $fixtureEnv = Join-Path $TestDrive 'selection.env'
        $catalog = [ordered]@{
            settings = @{ CooldownDays = 8; MaximumCooldownDays = 30 }
            tools = [ordered]@{
                zulu = @{ Name = 'Zulu CLI'; ToolFile = 'missing.ps1'; Enabled = $false; ProductionReleasesOnly = $false }
                alpha = @{ Name = 'Alpha CLI'; InstallCommands = [ordered]@{ 'Windows (amd64)' = 'install alpha'; Linux = 'install-alpha' } }
            }
        }
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        Set-Content -LiteralPath $fixtureEnv -Value ''
    }

    It 'rejects more than five <Property> at runtime' -TestCases @(
        @{ Property = 'InstallMethods' }, @{ Property = 'UpdateMethods' }
    ) {
        param($Property)
        $catalog.tools.alpha[$Property] = @(1..6 | ForEach-Object { @{ Platforms = @('Windows (arm64)'); Command = "example $_" } })
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv } |
            Should -Throw "*property '$Property' must contain one to five methods*"
    }

    It 'preserves method array order and rejects invalid method input at runtime' {
        $catalog.tools.alpha.UpdateMethods = @(
            @{ Platforms = @('Windows (arm64)'); Command = 'first' },
            @{ Platforms = @('Windows (arm64)'); Command = 'second'; Unattended = $true }
        )
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        $snapshot.ToolsConfiguration['Alpha CLI'].UpdateMethods.Command -join ',' | Should -Be 'first,second'
        $catalog.tools.alpha.UpdateMethods[1].Unattended = 'false'
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv } | Should -Throw '*invalid execution metadata*'
    }

    It 'rejects a method whose package manager is not declared for its platform' {
        $catalog.tools.alpha.UpdateMethods = @(@{
            Platforms = @('Linux (amd64)'); Command = 'synthetic update'; Executor = 'winget.ps1'
        })
        $catalog.tools.alpha.WindowsPackageManagerFiles = @('winget.ps1')
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv } | Should -Throw "*requires package manager 'winget.ps1' to be declared for Linux (amd64)*"
    }

    It 'preserves operation hints without converting explicit false values' {
        $catalog.tools.alpha.InstallUnattended = $true
        $catalog.tools.alpha.WindowsInstallUnattended = $false
        $catalog.tools.alpha.InstallMayRequireTerminalRestart = $true
        $catalog.tools.alpha.WindowsInstallMayRequireTerminalRestart = $false
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        $snapshot.ToolsConfiguration['Alpha CLI'].InstallUnattended | Should -Be $true
        $snapshot.ToolsConfiguration['Alpha CLI'].WindowsInstallUnattended | Should -Be $false
        $snapshot.ToolsConfiguration['Alpha CLI'].InstallMayRequireTerminalRestart | Should -Be $true
        $snapshot.ToolsConfiguration['Alpha CLI'].WindowsInstallMayRequireTerminalRestart | Should -Be $false
    }

    It 'rejects non-boolean <Property> at runtime' -TestCases @(
        @{ Property = 'InstallUnattended' }, @{ Property = 'UpdateUnattended' },
        @{ Property = 'WindowsInstallUnattended' }, @{ Property = 'WindowsUpdateUnattended' },
        @{ Property = 'InstallMayRequireTerminalRestart' }, @{ Property = 'WindowsInstallMayRequireTerminalRestart' },
        @{ Property = 'UpdateMayRequireTerminalRestart' }, @{ Property = 'WindowsUpdateMayRequireTerminalRestart' }
    ) {
        param($Property)
        $catalog.tools.alpha[$Property] = 'false'
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv } |
            Should -Throw "*Tool 'Alpha CLI' property '$Property' must be a boolean.*"
    }

    It 'reads configuration standalone without loading the main script or tool definitions' {
        $session = [powershell]::Create()
        try {
            $null = $session.AddScript({
                param($infraPath, $catalogPath, $envPath)
                . $infraPath
                Read-ToolCheckerConfiguration -ConfigPath $catalogPath -EnvFile $envPath
            }).AddArgument($configurationPath).AddArgument($fixtureCatalog).AddArgument($fixtureEnv)
            $observed = @($session.Invoke())
            $session.HadErrors | Should -Be $false
            $observed.Count | Should -Be 1
            $observed[0].ToolsConfiguration.Count | Should -Be 2
            $observed[0].CooldownDays | Should -Be 8
            $observed[0].MaximumCooldownDays | Should -Be 30
        } finally {
            $session.Dispose()
        }
    }

    It 'applies defaults while retaining explicit false values and ordered install commands' {
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        ($snapshot.ToolsConfiguration.Keys -join ',') | Should -Be 'Alpha CLI,Zulu CLI'
        $snapshot.ToolsConfiguration['Alpha CLI'].Id | Should -Be 'alpha'
        $snapshot.ToolsConfiguration['Alpha CLI'].Enabled | Should -Be $true
        $snapshot.ToolsConfiguration['Alpha CLI'].ProductionReleasesOnly | Should -Be $true
        $snapshot.ToolsConfiguration['Zulu CLI'].Enabled | Should -Be $false
        $snapshot.ToolsConfiguration['Zulu CLI'].ProductionReleasesOnly | Should -Be $false
        ($snapshot.ToolsConfiguration['Alpha CLI'].InstallCommands -is [System.Collections.Specialized.OrderedDictionary]) | Should -Be $true
        ($snapshot.ToolsConfiguration['Alpha CLI'].InstallCommands.Keys -join ',') | Should -Be 'Windows (amd64),Linux'
    }

    It 'normalizes and deduplicates selection while retaining the complete catalog ID count' {
        Set-Content -LiteralPath $fixtureEnv -Value 'TOOL_CHECKER_TOOLS= ALPHA,alpha, , '
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        $snapshot.ToolsConfiguration.Count | Should -Be 1
        $snapshot.ToolsConfiguration.Contains('Alpha CLI') | Should -Be $true
        $snapshot.CatalogToolIds.Count | Should -Be 2
    }

    It 'preserves dotenv quoting export comments and last-value behavior' {
        Set-Content -LiteralPath $fixtureEnv -Value @(
            '# ignored comment'
            'export TOOL_CHECKER_TOOLS="alpha"'
            'EXAMPLE=old'
            "EXAMPLE='value # retained'"
            'UNQUOTED=value # ignored'
            'EMPTY='
            'not an assignment'
        )
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        $snapshot.RegistryEnvironment.EXAMPLE | Should -Be 'value # retained'
        $snapshot.RegistryEnvironment.UNQUOTED | Should -Be 'value'
        $snapshot.RegistryEnvironment.EMPTY | Should -Be ''
        $snapshot.RegistryEnvironment.Count | Should -Be 4
        $snapshot.ToolsConfiguration.Count | Should -Be 1
    }

    It 'uses the catalog default unless a runtime override is explicitly supplied including zero' {
        (Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -CooldownDays 0).CooldownDays | Should -Be 8
        (Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 0).CooldownDays | Should -Be 0
        (Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 12).CooldownDays | Should -Be 12
    }

    It 'still rejects invalid catalog cooldowns when an override is supplied' {
        $catalog.settings.CooldownDays = 'invalid'
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 0 } | Should -Throw '*Catalog settings.CooldownDays*'
    }

    It 'resolves per-tool cooldowns with <Case>' -TestCases @(
        @{ Case = 'a catalog default'; Settings = @{ CooldownDays = 12 }; ToolDays = $null; OverrideDays = $null; Expected = 12; OtherExpected = 12 },
        @{ Case = 'the maximum catalog default'; Settings = @{ CooldownDays = 30 }; ToolDays = $null; OverrideDays = $null; Expected = 30; OtherExpected = 30 },
        @{ Case = 'a tool override'; Settings = @{ CooldownDays = 12 }; ToolDays = 3; OverrideDays = $null; Expected = 3; OtherExpected = 12 },
        @{ Case = 'the maximum tool override'; Settings = $null; ToolDays = 30; OverrideDays = $null; Expected = 30; OtherExpected = 8 },
        @{ Case = 'a zero-day tool override'; Settings = $null; ToolDays = 0; OverrideDays = $null; Expected = 0; OtherExpected = 8 },
        @{ Case = 'a runtime override'; Settings = @{ CooldownDays = 12 }; ToolDays = 3; OverrideDays = 5; Expected = 5; OtherExpected = 5 },
        @{ Case = 'the maximum runtime override'; Settings = $null; ToolDays = 3; OverrideDays = 30; Expected = 30; OtherExpected = 30 },
        @{ Case = 'a zero-day runtime override'; Settings = @{ CooldownDays = 12 }; ToolDays = 3; OverrideDays = 0; Expected = 0; OtherExpected = 0 }
    ) {
        param($Case, $Settings, $ToolDays, $OverrideDays, $Expected, $OtherExpected)
        if ($null -ne $Settings) { $catalog.settings.CooldownDays = $Settings.CooldownDays }
        if ($null -ne $ToolDays) { $catalog.tools.alpha.CooldownDays = $ToolDays }
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        $options = @{ ConfigPath = $fixtureCatalog; EnvFile = $fixtureEnv }
        if ($null -ne $OverrideDays) { $options.HasCooldownOverride = $true; $options.CooldownDays = $OverrideDays }
        $snapshot = Read-ToolCheckerConfiguration @options
        $snapshot.ToolsConfiguration['Alpha CLI'].CooldownDays | Should -Be $Expected
        $snapshot.ToolsConfiguration['Zulu CLI'].CooldownDays | Should -Be $OtherExpected
    }

    It 'rejects invalid tool cooldown <Value> even when overridden' -TestCases @(
        @{ Value = $null }, @{ Value = -1 }, @{ Value = 1.5 }, @{ Value = '8' },
        @{ Value = $true }, @{ Value = 31 }, @{ Value = 2147483648 }
    ) {
        param($Value)
        $catalog.tools.alpha.CooldownDays = $Value
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 0 } |
            Should -Throw "*Tool 'Alpha CLI' property 'CooldownDays'*"
    }

    It 'requires catalog <Property> even when a runtime override is supplied' -TestCases @(
        @{ Property = 'CooldownDays' }, @{ Property = 'MaximumCooldownDays' }
    ) {
        param($Property)
        $catalog.settings.Remove($Property)
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 0 } |
            Should -Throw "*Catalog settings.$Property*"
    }

    It 'rejects invalid maximum <Value>' -TestCases @(
        @{ Value = $null }, @{ Value = -1 }, @{ Value = 1.5 }, @{ Value = '30' }, @{ Value = $true }
    ) {
        param($Value)
        $catalog.settings.MaximumCooldownDays = $Value
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv } |
            Should -Throw '*Catalog settings.MaximumCooldownDays must be a nonnegative integer.*'
    }

    It 'reads the default and maximum from the supplied catalog without script fallbacks' {
        $catalog.settings = @{ CooldownDays = 40; MaximumCooldownDays = 45 }
        $catalog.tools.alpha.CooldownDays = 45
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        $snapshot.ToolsConfiguration['Alpha CLI'].CooldownDays | Should -Be 45
        $snapshot.ToolsConfiguration['Zulu CLI'].CooldownDays | Should -Be 40
        $snapshot.MaximumCooldownDays | Should -Be 45
        $override = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 45
        $override.ToolsConfiguration['Alpha CLI'].CooldownDays | Should -Be 45
        $override.ToolsConfiguration['Zulu CLI'].CooldownDays | Should -Be 45
    }

    It 'enforces a changed catalog maximum for <Source>' -TestCases @(
        @{ Source = 'default' }, @{ Source = 'tool' }, @{ Source = 'runtime' }
    ) {
        param($Source)
        $catalog.settings.MaximumCooldownDays = 12
        $options = @{ ConfigPath = $fixtureCatalog; EnvFile = $fixtureEnv }
        switch ($Source) {
            'default' { $catalog.settings.CooldownDays = 13 }
            'tool' { $catalog.tools.alpha.CooldownDays = 13 }
            'runtime' { $options.HasCooldownOverride = $true; $options.CooldownDays = 13 }
        }
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        { Read-ToolCheckerConfiguration @options } | Should -Throw '*no greater than 12*'
    }

    It 'allows a zero maximum when all cooldowns are zero' {
        $catalog.settings = @{ CooldownDays = 0; MaximumCooldownDays = 0 }
        $catalog | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $fixtureCatalog
        $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv
        $snapshot.ToolsConfiguration['Alpha CLI'].CooldownDays | Should -Be 0
    }

    It 'accepts a missing optional env file and resolves relative paths from the caller location' {
        Push-Location $TestDrive
        try {
            $snapshot = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile 'missing.env'
            $snapshot.ResolvedEnvFile | Should -Be (Join-Path (Get-Location).Path 'missing.env')
            $snapshot.RegistryEnvironment.Count | Should -Be 0
            $snapshot.ToolsConfiguration.Count | Should -Be 2
        } finally {
            Pop-Location
        }
    }

    It 'does not replace shared state or load tool definitions when reading another snapshot' {
        $beforeTools = ConvertTo-Json $toolsConfig -Depth 10 -Compress
        $beforeEnvironment = ConvertTo-Json $script:RegistryEnvironment -Depth 10 -Compress
        $beforeDefinitions = ConvertTo-Json $script:ToolDefinitions -Depth 5 -Compress
        $beforeCooldown = $script:ReleaseCooldownDays
        $null = Read-ToolCheckerConfiguration -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -HasCooldownOverride $true -CooldownDays 3
        (ConvertTo-Json $toolsConfig -Depth 10 -Compress) | Should -Be $beforeTools
        (ConvertTo-Json $script:RegistryEnvironment -Depth 10 -Compress) | Should -Be $beforeEnvironment
        (ConvertTo-Json $script:ToolDefinitions -Depth 5 -Compress) | Should -Be $beforeDefinitions
        $script:ReleaseCooldownDays | Should -Be $beforeCooldown
    }
}

Describe 'Shipped environment template' {
    It 'lists every catalog tool exactly once in the example selection' {
        $selectionLines = @(Get-Content -LiteralPath (Join-Path $repositoryPath '.env.example') |
            Where-Object { $_ -match '^\s*#\s*TOOL_CHECKER_TOOLS=' })
        $selectionLines.Count | Should -Be 1
        $exampleIds = @(($selectionLines[0] -replace '^\s*#\s*TOOL_CHECKER_TOOLS=', '') -split ',' |
            ForEach-Object { $_.Trim() } | Sort-Object)
        $catalogIds = @($toolsJson.tools.PSObject.Properties | ForEach-Object { $_.Name } | Sort-Object)
        ($exampleIds -join ',') | Should -Be ($catalogIds -join ',')
    }
}

Describe 'Interactive environment setup' {
    BeforeEach {
        $fixtureCatalog = Join-Path $TestDrive 'setup-catalog.json'
        $fixtureEnv = Join-Path $TestDrive 'setup.env'
        $fixtureTemplate = Join-Path $TestDrive '.env.example'
        Remove-Item -LiteralPath $fixtureEnv -Force -ErrorAction SilentlyContinue
        [ordered]@{
            settings = @{ CooldownDays = 8; MaximumCooldownDays = 30 }
            tools = [ordered]@{
                zulu = @{ Name = 'Zulu CLI'; enabled = $true }
                disabled = @{ Name = 'Disabled CLI'; enabled = $false }
                alpha = @{ Name = 'Alpha CLI'; enabled = $true }
            }
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $fixtureCatalog
        Set-Content -LiteralPath $fixtureTemplate -Value @(
            '# Tool selection'
            '# TOOL_CHECKER_TOOLS=alpha,zulu'
            ''
            '# npm user registry'
            '# NPM_CONFIG_REGISTRY=https://registry.npmjs.org/'
        )
    }

    It 'creates the environment from the template with all enabled tools when the user presses Enter' {
        Mock Read-Host { '' }

        $completed = Initialize-ToolCheckerEnvironment -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -TemplatePath $fixtureTemplate

        $completed | Should -Be $true
        $environmentContent = Get-Content -LiteralPath $fixtureEnv -Raw
        $environmentContent | Should -Match '(?m)^TOOL_CHECKER_TOOLS=alpha,zulu$'
        $environmentContent | Should -Match '# npm user registry'
        $environmentContent | Should -Match '# NPM_CONFIG_REGISTRY=https://registry.npmjs.org/'
        Should -Invoke -CommandName Read-Host -Times 1 -Scope It
    }

    It 'writes the selected tools and retries invalid input' {
        $script:responses = [System.Collections.Queue]::new()
        $script:responses.Enqueue('999999999999999999999999')
        $script:responses.Enqueue('2,1,2')
        Mock Read-Host { $script:responses.Dequeue() }

        $completed = Initialize-ToolCheckerEnvironment -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -TemplatePath $fixtureTemplate

        $completed | Should -Be $true
        (Get-Content -LiteralPath $fixtureEnv -Raw) | Should -Match '(?m)^TOOL_CHECKER_TOOLS=zulu,alpha$'
        Should -Invoke -CommandName Read-Host -Times 2 -Scope It
    }

    It 'returns false without creating an environment file when the user selects zero' {
        Mock Read-Host { '0' }

        $completed = Initialize-ToolCheckerEnvironment -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -TemplatePath $fixtureTemplate

        $completed | Should -Be $false
        Test-Path -LiteralPath $fixtureEnv | Should -Be $false
        Should -Invoke -CommandName Read-Host -Times 1 -Scope It
    }

    It 'fails clearly when the environment template is missing' {
        Mock Read-Host { throw 'Setup must validate its template before prompting.' }

        { Initialize-ToolCheckerEnvironment -ConfigPath $fixtureCatalog -EnvFile $fixtureEnv -TemplatePath (Join-Path $TestDrive 'missing.example') } |
            Should -Throw '*Environment template file not found*'
        Should -Invoke -CommandName Read-Host -Times 0 -Scope It
    }
}

Describe 'Tool configuration' {
    It 'loads stable, unique catalog IDs for display-named tools' {
        $catalogIds = @($toolsConfig.Values | ForEach-Object { $_.Id })

        $toolsConfig['Azure CLI Extensions'].Id | Should -Be 'azure-cli-extensions'
        $toolsConfig['Azure Developer CLI'].Id | Should -Be 'azure-dev-cli'
        $catalogIds.Count | Should -Be ($catalogIds | Select-Object -Unique).Count
        $catalogIds | ForEach-Object { $_ | Should -Match '^[a-z][a-z0-9-]*$' }
    }

    It 'applies defaults for optional custom-check properties' {
        $toolsConfig['Azure CLI Extensions'].Enabled | Should -Be $true
        $toolsConfig['Azure CLI Extensions'].ProductionReleasesOnly | Should -Be $true
    }

    It 'returns a configured custom checker with required properties' {
        $config = Get-ToolConfiguration -ToolName 'NodeJS' -RequiredProperties @('ToolFile', 'Command')

        $config.ToolFile | Should -Be 'nodejs.ps1'
        $config.Command | Should -Be 'node'
    }

    It 'rejects an unknown tool' {
        { Get-ToolConfiguration -ToolName 'Missing Tool' } | Should -Throw '*Tool configuration not found: Missing Tool*'
    }

    It 'rejects a missing required property' {
        { Get-ToolConfiguration -ToolName 'Azure CLI Extensions' -RequiredProperties @('ApiUrl') } |
            Should -Throw "*Tool 'Azure CLI Extensions' requires configuration property 'ApiUrl'.*"
    }

    It 'resolves every configured custom checker' {
        { Assert-ToolConfigurations } | Should -Not -Throw
    }

    It 'rejects a custom tool without a declared tool file' {
        $toolsConfig['Broken Custom Tool'] = @{
            Enabled = $true
            CheckType = 'custom'
            UpdateType = 'direct'
            UpdateCommand = 'broken update'
        }
        try {
            { Assert-ToolConfigurations } |
                Should -Throw "*Tool 'Broken Custom Tool' requires configuration property 'ToolFile'.*"
        } finally {
            $toolsConfig.Remove('Broken Custom Tool')
        }
    }

    It 'rejects a custom tool whose file does not define the checker and ignores a retired CustomFunction value' {
        $toolsConfig['Broken Custom Tool'] = @{
            Id = 'azure-bicep-cli'
            Enabled = $true
            CheckType = 'custom'
            CustomFunction = 'Get-Date'
            ToolFile = 'azure-bicep-cli.ps1'
            UpdateType = 'direct'
            UpdateCommand = 'broken update'
        }
        try {
            { Assert-ToolConfigurations } |
                Should -Throw "*Custom tool 'Broken Custom Tool' requires its ToolFile to define Test-Tool.*"
        } finally {
            $toolsConfig.Remove('Broken Custom Tool')
        }
    }

    It 'rejects an unsupported check type during startup validation' {
        $toolsConfig['Broken Tool'] = @{
            Enabled = $true
            CheckType = 'manual'
        }
        try {
            { Assert-ToolConfigurations } |
                Should -Throw "*Tool 'Broken Tool' has unsupported CheckType 'manual'.*"
        } finally {
            $toolsConfig.Remove('Broken Tool')
        }
    }

    It 'rejects a standard tool without a version command form' {
        $toolsConfig['Broken Standard Tool'] = @{
            Enabled = $true
            CheckType = 'standard'
            Command = 'broken'
            ApiUrl = 'https://example.invalid/releases'
            UpdateType = 'direct'
            UpdateCommand = 'broken update'
        }
        try {
            { Assert-ToolConfigurations } |
                Should -Throw "*Standard tool 'Broken Standard Tool' requires either 'VersionFlag' or 'VersionCommand'.*"
        } finally {
            $toolsConfig.Remove('Broken Standard Tool')
        }
    }
}

Describe 'Tool catalog selection' {
    It 'selects the complete catalog when no IDs are requested' {
        $selection = Get-ToolCatalogSelection -Tools $toolsJson.tools

        $selection.CatalogToolIds.Count | Should -Be @($toolsJson.tools.PSObject.Properties).Count
        $selection.SelectedEntries.Count | Should -Be $selection.CatalogToolIds.Count
    }

    It 'filters requested catalog IDs and retains display sort order' {
        $selection = Get-ToolCatalogSelection -Tools $toolsJson.tools -RequestedToolIds @('deno', 'azure-cli-extensions')

        $selection.SelectedEntries.Count | Should -Be 2
        $selection.SelectedEntries[0].Id | Should -Be 'azure-cli-extensions'
        $selection.SelectedEntries[0].Name | Should -Be 'Azure CLI Extensions'
        $selection.SelectedEntries[1].Id | Should -Be 'deno'
    }

    It 'rejects a requested ID that is absent from the catalog' {
        { Get-ToolCatalogSelection -Tools $toolsJson.tools -RequestedToolIds @('deno', 'missing-tool') } |
            Should -Throw '*TOOL_CHECKER_TOOLS contains unknown catalog ID(s): missing-tool*'
    }

    It 'rejects a catalog ID that is not a lowercase semantic identifier' {
        $invalidCatalog = [PSCustomObject]@{
            'Invalid Tool' = [PSCustomObject]@{ Name = 'Invalid Tool' }
        }

        { Get-ToolCatalogSelection -Tools $invalidCatalog } |
            Should -Throw "*Tool catalog ID 'Invalid Tool' must use lowercase letters, numbers, and hyphens.*"
    }

    It 'rejects a catalog entry without a display name' {
        $missingNameCatalog = [PSCustomObject]@{
            'valid-tool' = [PSCustomObject]@{}
        }

        { Get-ToolCatalogSelection -Tools $missingNameCatalog } |
            Should -Throw "*Tool catalog entry 'valid-tool' requires a display Name.*"
    }

    It 'rejects duplicate display names even when neither entry is selected' {
        $duplicateNameCatalog = [PSCustomObject]@{
            'first-tool' = [PSCustomObject]@{ Name = 'Same Tool' }
            'second-tool' = [PSCustomObject]@{ Name = 'Same Tool' }
        }

        { Get-ToolCatalogSelection -Tools $duplicateNameCatalog -RequestedToolIds @('first-tool') } |
            Should -Throw "*Tool catalog display Name 'Same Tool' must be unique.*"
    }
}

Describe 'Cooldown configuration' {
    BeforeEach {
        $cooldownDirectory = Join-Path $TestDrive 'cooldown-catalog'
        New-Item -ItemType Directory -Path $cooldownDirectory -Force | Out-Null
        Copy-Item -LiteralPath $scriptPath -Destination $cooldownDirectory
        Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $scriptPath) 'infra') -Destination $cooldownDirectory -Recurse -Force
        Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $scriptPath) 'tools') -Destination $cooldownDirectory -Recurse -Force
        $cooldownCatalog = @{
            settings = @{ CooldownDays = 8; MaximumCooldownDays = 30 }
            tools = @{
                git = @{
                    Name = 'Git'
                    enabled = $true
                    CheckType = 'standard'
                    Command = 'fixture-command'
                    VersionFlag = '--version'
                    ApiUrl = 'https://example.invalid/releases'
                    UpdateType = 'direct'
                    UpdateCommand = 'fixture-command update'
                    PackageManagerFiles = @('npm.ps1')
                }
            }
        }
    }

    It 'uses catalog <CatalogDays>, tool <ToolDays>, runtime <OverrideDays> consistently in the main session and workers' -TestCases @(
        @{ CatalogDays = 8; ToolDays = $null; OverrideDays = $null; ExpectedDays = 8; ExpectedInstallable = $false },
        @{ CatalogDays = 12; ToolDays = $null; OverrideDays = $null; ExpectedDays = 12; ExpectedInstallable = $false },
        @{ CatalogDays = 8; ToolDays = 2; OverrideDays = $null; ExpectedDays = 2; ExpectedInstallable = $true },
        @{ CatalogDays = 8; ToolDays = 0; OverrideDays = $null; ExpectedDays = 0; ExpectedInstallable = $true },
        @{ CatalogDays = 8; ToolDays = 12; OverrideDays = 2; ExpectedDays = 2; ExpectedInstallable = $true },
        @{ CatalogDays = 8; ToolDays = 12; OverrideDays = 0; ExpectedDays = 0; ExpectedInstallable = $true },
        @{ CatalogDays = 40; ToolDays = 45; OverrideDays = $null; MaximumDays = 45; ExpectedDays = 45; ExpectedInstallable = $false },
        @{ CatalogDays = 8; ToolDays = 3; OverrideDays = 45; MaximumDays = 45; ExpectedDays = 45; ExpectedInstallable = $false }
    ) {
        param($CatalogDays, $ToolDays, $OverrideDays, $MaximumDays, $ExpectedDays, $ExpectedInstallable)

        $cooldownCatalog.settings.CooldownDays = $CatalogDays
        if ($null -ne $MaximumDays) { $cooldownCatalog.settings.MaximumCooldownDays = $MaximumDays }
        if ($null -ne $ToolDays) { $cooldownCatalog.tools.git.CooldownDays = $ToolDays }
        $cooldownCatalog | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $cooldownDirectory 'tool-checker.json')
        $session = [powershell]::Create()
        try {
            $null = $session.AddScript({
                param($path, $envFile, $overrideDays)
                $options = @{ EnvFile = $envFile }
                if ($null -ne $overrideDays) { $options.CooldownDays = $overrideDays }
                . $path @options
                $check = {
                    $apiData = [PSCustomObject]@{
                        versions = [PSCustomObject]@{ '1.1.0' = @{} }
                        time = [PSCustomObject]@{ '1.1.0' = [DateTimeOffset]::UtcNow.AddDays(-3).ToString('O') }
                    }
                    $days = (Get-ToolConfiguration -ToolName 'Git').CooldownDays
                    $release = Get-LatestMatureNpmRelease -ApiData $apiData -MinimumVersion '1.0.0' -MaximumVersion '1.1.0' -CooldownDays $days
                    $results.Tools['Cooldown probe'] = @{
                        Days = $days
                        Installable = $null -ne $release -and $release.Installable
                    }
                }
                & $check
                $mainResult = $results.Tools['Cooldown probe']
                $results = New-ToolCheckResults
                Invoke-ParallelChecks -Checks @(@{ Name = 'Cooldown probe'; Block = $check }) -Total 1 -TimeoutSec 5
                [PSCustomObject]@{
                    Main = $mainResult
                    Worker = $results.Tools['Cooldown probe']
                }
            }).AddArgument((Join-Path $cooldownDirectory 'tool-checker.ps1')).AddArgument($testEnvFile).AddArgument($OverrideDays)
            $observed = @($session.Invoke())

            $session.HadErrors | Should -Be $false
            $observed.Count | Should -Be 1
            $observed[0].Main.Days | Should -Be $ExpectedDays
            $observed[0].Worker.Days | Should -Be $ExpectedDays
            $observed[0].Main.Installable | Should -Be $ExpectedInstallable
            $observed[0].Worker.Installable | Should -Be $ExpectedInstallable
        } finally {
            $session.Dispose()
        }
    }

    It 'rejects invalid catalog cooldown values' {
        foreach ($invalidValue in @($null, -1, 1.5, '8', $true, 31, 2147483648)) {
            $cooldownCatalog.settings = @{ CooldownDays = $invalidValue; MaximumCooldownDays = 30 }
            $cooldownCatalog | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $cooldownDirectory 'tool-checker.json')
            $session = [powershell]::Create()
            try {
                $null = $session.AddScript({
                    param($path, $envFile)
                    try { . $path -EnvFile $envFile } catch { $_.Exception.Message }
                }).AddArgument((Join-Path $cooldownDirectory 'tool-checker.ps1')).AddArgument($testEnvFile)
                $observed = @($session.Invoke())

                $observed.Count | Should -Be 1
                $observed[0] | Should -Match 'Catalog settings.CooldownDays must be a nonnegative integer'
            } finally {
                $session.Dispose()
            }
        }
    }

    It 'rejects out-of-range runtime override <Days>' -TestCases @(@{ Days = -1 }, @{ Days = 31 }) {
        param($Days)
        $cooldownCatalog | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $cooldownDirectory 'tool-checker.json')
        $session = [powershell]::Create()
        try {
            $null = $session.AddScript({
                param($path, $envFile, $days)
                try { . $path -EnvFile $envFile -CooldownDays $days } catch { $_.Exception.Message }
            }).AddArgument((Join-Path $cooldownDirectory 'tool-checker.ps1')).AddArgument($testEnvFile).AddArgument($Days)
            $observed = @($session.Invoke())

            $observed.Count | Should -Be 1
            $observed[0] | Should -Match 'Runtime CooldownDays must be a nonnegative integer no greater than 30'
        } finally {
            $session.Dispose()
        }
    }
}
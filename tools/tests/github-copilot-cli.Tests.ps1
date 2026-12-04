# Copilot release checks use the active CLI and native updater, never npm releases.
BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'tool-checker.ps1'
}

Describe 'Copilot CLI native updates' {
    BeforeEach {
        $selectionFile = Join-Path $TestDrive 'copilot-only.env'
        Set-Content -LiteralPath $selectionFile -Value 'TOOL_CHECKER_TOOLS=github-copilot-cli'
        . $scriptPath -EnvFile $selectionFile
    }

    It 'plans native updates from GitHub without requesting npm release metadata' -TestCases @(
        @{ Installed = '1.0.119'; Updates = 1 },
        @{ Installed = '1.0.120'; Updates = 0 },
        @{ Installed = '1.0.121'; Updates = 0 }
    ) {
        param($Installed, $Updates)
        $results.Tools['GitHub Copilot CLI'] = @{ ToolId = 'github-copilot-cli'; Installed = $Installed; Latest = '' }
        Mock Invoke-SafeApiRequest {
            [pscustomobject]@{ tag_name = 'v1.0.120'; published_at = '2026-01-01T00:00:00Z' }
        } -ParameterFilter { $Uri -eq 'https://api.github.com/repos/github/copilot-cli/releases/latest' }
        Mock Invoke-PackageManagerOperation { throw 'Release checks must not use a package manager' }

        Get-StandardToolUpdates -ToolName 'GitHub Copilot CLI' -InstalledVersion $Installed

        $row = $results.Tools['GitHub Copilot CLI']
        $row.Latest | Should -Be '1.0.120'
        $row.LatestCooldown | Should -Be '1.0.120'
        $row.LatestReleased | Should -Be '1.0.120'
        $results.AvailableUpdates.Count | Should -Be $Updates
        if ($Updates) {
            $results.AvailableUpdates[0].Command | Should -Be 'copilot update stable'
            $results.AvailableUpdates[0].Type | Should -Be 'direct'
        }
        $results.Errors.Count | Should -Be 0
    }

    It 'uses the native update path in a selected-alone worker without executing it' {
        $block = {
            function copilot { 'GitHub Copilot CLI 1.0.119.' }
            function Update-ToolInstallationDiscovery { }
            function Invoke-SafeApiRequest {
                param($Uri)
                if ($Uri -ne 'https://api.github.com/repos/github/copilot-cli/releases/latest') { throw "Unexpected URL: $Uri" }
                [pscustomobject]@{ tag_name = 'v1.0.120'; published_at = '2026-01-01T00:00:00Z' }
            }
            Test-StandardTool -ToolName 'GitHub Copilot CLI'
        }
        Invoke-ParallelChecks -Total 1 -TimeoutSec 10 -Checks @(@{ Name = 'GitHub Copilot CLI'; Block = $block })
        $results.Tools['GitHub Copilot CLI'].Installed | Should -Be '1.0.119'
        $results.Tools['GitHub Copilot CLI'].Latest | Should -Be '1.0.120'
        $results.AvailableUpdates.Count | Should -Be 1
        $results.AvailableUpdates[0].Command | Should -Be 'copilot update stable'
        $results.Errors.Count | Should -Be 0
    }
}

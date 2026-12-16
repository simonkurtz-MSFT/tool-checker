# uv installer dispatch contracts.
BeforeAll {
    $scriptPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'tool-checker.ps1'
    . $scriptPath -EnvFile (Join-Path ([System.IO.Path]::GetTempPath()) 'tool-checker-uv-tests-absent.env')
}

Describe 'uv cooldown selection' {
    BeforeEach {
        $results = New-ToolCheckResults
        $toolsConfig['uv'].CooldownDays = 8
        Mock Test-CommandExists { $true }
        Mock Get-CommandVersion { 'uv 0.13.9' }
        Mock Invoke-SafeApiRequest {
            $now = [DateTimeOffset]::UtcNow
            @{ tag_name = '0.13.16'; published_at = $now }
            @{ tag_name = '0.13.9'; published_at = $now.AddDays(-20) }
            @{ tag_name = '0.13.14'; published_at = $now.AddDays(-8).AddMinutes(1) }
            @{ tag_name = '0.13.13'; published_at = $now.AddDays(-8) }
            @{ tag_name = '0.14.0'; prerelease = $true; published_at = $now.AddDays(-12) }
        }
        if ($IsWindows) { Mock Invoke-WingetCommand { @{ ExitCode = 0 } } }
    }

    It 'pins the highest stable version past eight full days and retains it after refresh' {
        Invoke-ToolEntryPoint uv Test-Tool
        $row = $results.Tools.uv
        $row.LatestReleased | Should -Be '0.13.16'
        $row.LatestCooldown | Should -Be '0.13.13'
        $row.AgeDays | Should -Be 8
        $action = $results.AvailableUpdates[0]
        $action.Version | Should -Be '0.13.13'
        $action.Command | Should -Match ' 0\.13\.13$'
        if ($IsWindows) { $action.Arguments.Version | Should -Be $action.Version }
        Mock Get-CommandVersion { 'uv 0.13.13' }
        Refresh-ToolVersion uv | Should -BeTrue
        $row.Installed | Should -Be $row.LatestCooldown
    }

    It 'does not downgrade an installation newer than the eligible release' {
        Mock Get-CommandVersion { 'uv 0.13.15' }
        Invoke-ToolEntryPoint uv Test-Tool
        $results.Tools.uv.LatestCooldown | Should -Be '0.13.13'
        $results.AvailableUpdates.Count | Should -Be 0
    }

    It 'blocks updates when no release has a verified eligible date' {
        Mock Invoke-SafeApiRequest {
            @{ tag_name = '0.13.16'; published_at = [DateTimeOffset]::UtcNow }
            @{ tag_name = '0.13.13' }
        }
        Invoke-ToolEntryPoint uv Test-Tool
        $results.Tools.uv.LatestReleased | Should -Be '0.13.16'
        $results.Tools.uv.LatestCooldown | Should -BeNullOrEmpty
        $results.AvailableUpdates.Count | Should -Be 0
    }

    It 'keeps the eligible version visible without offering an unavailable WinGet update' -Skip:(-not $IsWindows) {
        Mock Invoke-WingetCommand { @{ ExitCode = 1; Output = 'Version not found' } }
        Invoke-ToolEntryPoint uv Test-Tool
        $results.Tools.uv.LatestCooldown | Should -Be '0.13.13'
        $results.AvailableUpdates.Count | Should -Be 0
    }
}

Describe 'uv update verification' {
    BeforeEach {
        $results = New-ToolCheckResults
        $results.Tools.uv = @{ Installed = '0.13.9'; Latest = '0.13.13' }
        $action = @{ Name = 'uv'; ToolId = 'uv'; Type = 'direct'; Version = '0.13.13' }
        Mock Test-IsWindowsPlatform { $true }
        Mock Refresh-ToolVersion { $true }
    }

    It 'defers verification without reporting a failure or changing the detected version' {
        $output = @(Complete-UpdateExecution $action @{ ExitCode = 0 } -Refresh 6>&1)
        $output[-1] | Should -BeTrue
        ($output -join ' ') | Should -Match '0\.13\.13.*0\.13\.9.*Restart your terminal'
        $results.Tools.uv.Installed | Should -Be '0.13.9'
        $results.Tools.uv.UpdateVerificationPending | Should -BeTrue
        $results.Errors.Count | Should -Be 0
        $results.UpdateFailed.Count | Should -Be 0
    }

    It 'does not defer verification for Linux self-updates' {
        Mock Test-IsWindowsPlatform { $false }
        Complete-UpdateExecution $action @{ ExitCode = 0 } -Refresh | Should -BeFalse
        $results.UpdateFailed | Should -Contain 'uv'
    }

    It 'still reports a nonzero installer exit as a failure' {
        Mock Get-ActionOutcome { @{ Status = 'Failed'; Message = 'Installer failed' } }
        Complete-UpdateExecution $action @{ ExitCode = 1 } -Refresh | Should -BeFalse
        $results.Errors | Should -Contain 'Installer failed'
    }
}

Describe 'uv installer dispatch' {
    It 'dispatches the Windows installer without executing it' -Skip:(-not $IsWindows) {
        Mock Invoke-ToolEntryPoint { @{ Output = 'synthetic uv'; ExitCode = 0 } }
        $result = Invoke-ActionCommand -Action @{ Name = 'uv'; Type = 'install'; Command = 'unused' }
        $result.ExitCode | Should -Be 0
        Should -Invoke -CommandName Invoke-ToolEntryPoint -Times 1 -ParameterFilter { $ToolId -eq 'uv' -and $EntryPoint -eq 'Invoke-ToolInstall' }
    }
}
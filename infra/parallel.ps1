# Parallel inventory checks: build isolated workers, capture their host output,
# enforce timeouts, and merge results in catalog order. No actions execute here.
function Get-ParallelCheckFunctionBlock {
    # Only checking dependencies cross into workers; startup/readers/renderers stay out.
    $definitions = @(Get-InfrastructureDefinitions -Names @(
        'Invoke-ToolEntryPoint','Get-ConfiguredPackageManager','Invoke-PackageManagerOperation','Register-ReleasePlan',
        'Get-ResultToolId','Get-OwnedConfiguration','Set-ToolResultOwnership','Get-ToolState','Resolve-ActionMetadata',
        'New-ToolCheckResults','Write-Header','Write-Success','Write-Warning','Write-Error',
        'Test-CommandExists','Get-DetailedErrorMessage','Get-ToolConfiguration','Get-CommandVersion',
        'Test-IsWindowsPlatform','Get-PlatformConfigurationValue',
        'ConvertTo-CanonicalSemanticVersion','Compare-SemanticVersions','Sort-SemanticVersions','Compare-OwnedToolVersions','Test-UpdateAvailable',
        'Test-IsProductionVersion','Set-LatestToolVersion','Get-ReleaseAgeInfo','Set-ToolReleaseInformation','Get-ApiReleasePublishedAt',
        'Invoke-SafeApiRequest','Add-NotInstalledTool','Add-AvailableUpdate','Register-ToolUpdate',
        'Test-StandardTool','Update-ToolInstallationDiscovery','Get-InstalledVersionFromOutput','Get-LatestVersionFromApi','Get-UpdateCommand','Get-StandardToolUpdates'
    ))
    $serializedDefinitions = (ConvertTo-Json -InputObject $script:ToolDefinitions -Depth 5 -Compress).Replace("'", "''")
    $definitions += "`$script:ToolDefinitions = ConvertFrom-Json -AsHashtable -InputObject '$serializedDefinitions'"
    $serializedPackageManagers = (ConvertTo-Json -InputObject $script:PackageManagerDefinitions -Depth 5 -Compress).Replace("'", "''")
    $definitions += "`$script:PackageManagerDefinitions = ConvertFrom-Json -AsHashtable -InputObject '$serializedPackageManagers'"
    $definitions += @(Get-SharedPackageManagerDefinitions)
    $definitions -join "`n`n"
}

function New-ParallelCheckTimeoutResult {
    param(
        [Parameter(Mandatory)][int]$Index,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][int]$TimeoutSec
    )

    $timeoutResult = New-ToolCheckResults
    $timeoutResult.Index = $Index
    $timeoutResult.Output = @()
    $timeoutResult.Tools[$Name] = @{ Installed = 'unknown'; Latest = ''; CheckTimedOut = $true }
    $timeoutResult.Errors = @("$Name check timed out after ${TimeoutSec}s")
    $timeoutResult
}

function Merge-ParallelCheckResult {
    param([Parameter(Mandatory)][object]$CheckResult)

    foreach ($line in $CheckResult.Output) { Write-Host $line }
    foreach ($entry in $CheckResult.Tools.GetEnumerator()) { $results.Tools[$entry.Key] = $entry.Value }
    foreach ($entry in $CheckResult.ToolState.GetEnumerator()) { $results.ToolState[$entry.Key] = $entry.Value }
    $results.NotInstalled            += $CheckResult.NotInstalled
    $results.Updates                 += $CheckResult.Updates
    $results.Errors                  += $CheckResult.Errors
    $results.UpdateFailed            += $CheckResult.UpdateFailed
    $results.AvailableUpdates        += $CheckResult.AvailableUpdates
    $results.MaturityBlockedUpdates  += $CheckResult.MaturityBlockedUpdates
}

function Get-ParallelCheckProcessScript {
    {
        param([hashtable]$WorkerInput)

        $Global:__rs_outputLines = [System.Collections.Generic.List[string]]::new()
        $Global:toolsConfig = $WorkerInput.ToolsConfig
        $Global:SkipUpdate = $WorkerInput.SkipUpdate
        $Global:PlatformKey = $WorkerInput.PlatformKey
        $Global:ReleaseCooldownDays = $WorkerInput.ReleaseCooldownDays
        $Global:ApiRequestTimeout = $WorkerInput.ApiRequestTimeout
        $Global:CheckDeadlineUtc = [DateTimeOffset]::new([long]$WorkerInput.CheckDeadlineUtcTicks, [TimeSpan]::Zero)
        $Global:ColorReset = $WorkerInput.ColorReset
        $Global:ColorGreen = $WorkerInput.ColorGreen
        $Global:ColorYellow = $WorkerInput.ColorYellow
        $Global:ColorRed = $WorkerInput.ColorRed
        $Global:ColorCyan = $WorkerInput.ColorCyan
        $Global:ColorBlue = $WorkerInput.ColorBlue

        # Capture host-only messages so concurrent checks cannot interleave console lines.
        $writeHostOverride = @'
function Write-Host {
    $Global:__rs_outputLines.Add(($args -join ' '))
}
$script:PlatformKey = $Global:PlatformKey
$script:ReleaseCooldownDays = $Global:ReleaseCooldownDays
$script:ApiRequestTimeout = $Global:ApiRequestTimeout
$script:CheckDeadlineUtc = $Global:CheckDeadlineUtc
$results = $Global:results
$toolsConfig = $Global:toolsConfig
$SkipUpdate = $Global:SkipUpdate
$ColorReset = $Global:ColorReset
$ColorGreen = $Global:ColorGreen
$ColorYellow = $Global:ColorYellow
$ColorRed = $Global:ColorRed
$ColorCyan = $Global:ColorCyan
$ColorBlue = $Global:ColorBlue
'@
        $combinedBlock = $writeHostOverride + "`n`n" + $WorkerInput.Definitions
        . ([scriptblock]::Create($combinedBlock))
        $Global:results = New-ToolCheckResults
        $results = $Global:results

        # Check descriptors reserve $args[0] for the progress label, not tool arguments.
        try { Invoke-Expression ($WorkerInput.CheckScript -replace '\$args\[0\]', "'$($WorkerInput.Progress)'") }
        catch { $Global:__rs_outputLines.Add("  `e[31m✗ Check error: $_`e[0m") }

        @{
            Index                   = $WorkerInput.Index
            Output                  = $Global:__rs_outputLines.ToArray()
            Tools                   = $Global:results.Tools
            ToolState              = $Global:results.ToolState
            NotInstalled            = $Global:results.NotInstalled
            Updates                 = $Global:results.Updates
            Errors                  = $Global:results.Errors
            AvailableUpdates        = $Global:results.AvailableUpdates
            MaturityBlockedUpdates  = $Global:results.MaturityBlockedUpdates
            UpdateFailed            = $Global:results.UpdateFailed
        }
    }
}

function Get-ParallelCheckWorkerScript {
    {
        param([hashtable]$WorkerInput)

        # Runspaces cannot interrupt blocking managed calls or reliably stop native descendants.
        # Keep the supervisor cancellable and give each check its own process tree.
        $directory = Join-Path ([System.IO.Path]::GetTempPath()) "tool-checker-$([guid]::NewGuid())"
        $inputPath = Join-Path $directory 'input.clixml'
        $outputPath = Join-Path $directory 'output.clixml'
        $scriptPath = Join-Path $directory 'worker.ps1'
        $process = $null
        try {
            $null = [System.IO.Directory]::CreateDirectory($directory)
            $WorkerInput | Export-Clixml -LiteralPath $inputPath -Depth 100
            @'
param($InputPath, $OutputPath)
$inputData = Import-Clixml -LiteralPath $InputPath -ErrorAction Stop
$worker = [scriptblock]::Create($inputData.ProcessScript)
$workerOutput = @(& $worker -WorkerInput $inputData 2>&1)
$workerResults = @($workerOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
foreach ($workerError in $workerOutput | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) {
    $workerResults[0].Errors += "Parallel check error (job $($inputData.Index)): $workerError"
}
$workerResults | Export-Clixml -LiteralPath $OutputPath -Depth 100 -ErrorAction Stop
'@ | Set-Content -LiteralPath $scriptPath

            $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
            $executable = if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }
            $startInfo.FileName = Join-Path $PSHOME $executable
            $startInfo.UseShellExecute = $false
            $startInfo.CreateNoWindow = $true
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            foreach ($argument in @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', $scriptPath, $inputPath, $outputPath)) {
                $startInfo.ArgumentList.Add($argument)
            }
            $process = [System.Diagnostics.Process]::Start($startInfo)
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $stderr = $process.StandardError.ReadToEndAsync()
            while (-not $process.HasExited) { Start-Sleep -Milliseconds 50 }
            if ($process.ExitCode -ne 0) {
                throw "Check process exited with code $($process.ExitCode): $($stderr.GetAwaiter().GetResult()) $($stdout.GetAwaiter().GetResult())"
            }
            Import-Clixml -LiteralPath $outputPath
        } finally {
            try {
                if ($null -ne $process) {
                    try {
                        if (-not $process.HasExited) {
                            $process.Kill($true)
                            $process.WaitForExit()
                        }
                    } finally { $process.Dispose() }
                }
            } finally {
                foreach ($path in @($inputPath, $outputPath, $scriptPath)) {
                    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -ErrorAction Stop }
                }
                if (Test-Path -LiteralPath $directory) { Remove-Item -LiteralPath $directory -ErrorAction Stop }
            }
        }
    }
}

function Invoke-ParallelChecks {
    param([array]$Checks, [int]$Total, [int]$TimeoutSec = 60)
    if ($Checks.Count -eq 0) { return }

    # Extract shared infrastructure helpers and the selected definition registries for workers.
    $fnBlock = Get-ParallelCheckFunctionBlock

    # Build runspace pool — cap at check count but no more than logical CPUs
    $maxThreads = [Math]::Min($Checks.Count, [System.Environment]::ProcessorCount)
    $pool = $null
    $workers = [System.Collections.Generic.List[System.Management.Automation.PowerShell]]::new()
    $operationError = $null

    # Snapshot resolved state once; each supervisor serializes its own check's input.
    $sharedInput = @{
        ProcessScript = (Get-ParallelCheckProcessScript).ToString()
        Definitions = $fnBlock
        ToolsConfig = $toolsConfig
        SkipUpdate = $SkipUpdate
        PlatformKey = $script:PlatformKey
        ReleaseCooldownDays = $script:ReleaseCooldownDays
        ApiRequestTimeout = $TimeoutSec
        ColorReset = $ColorReset
        ColorGreen = $ColorGreen
        ColorYellow = $ColorYellow
        ColorRed = $ColorRed
        ColorCyan = $ColorCyan
        ColorBlue = $ColorBlue
    }

    $padWidth    = $Total.ToString().Length
    $descriptionWidth = ('Completed with errors: ').Length + ($Checks | ForEach-Object { $_.Name.Length } | Measure-Object -Maximum).Maximum
    $durationWidth = [Math]::Max(6, ('{0:N1}s' -f $TimeoutSec).Length)
    $successIcon = [char]0x2713
    $threadStatusLines = [string[]]::new($Checks.Count)
    $parallelStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $supportsStatusUpdates = $false
    try {
        $supportsStatusUpdates = $Host.UI.SupportsVirtualTerminal -and -not [Console]::IsOutputRedirected
    } catch { }
    $renderThreadStatuses = {
        if (-not $supportsStatusUpdates) { return }
        $elapsedSeconds = [Math]::Floor($parallelStopwatch.Elapsed.TotalSeconds)
        $Host.UI.Write("`e[s`e[$($threadStatusLines.Count + 2)A")
        $Host.UI.Write("`e[2K`r  Elapsed: ${elapsedSeconds}s`n")
        $Host.UI.Write("`e[2K`r`n")
        foreach ($line in $threadStatusLines) {
            $Host.UI.Write("`e[2K`r$line`n")
        }
        $Host.UI.Write("`e[u")
    }

    $collectedResults = @{}
    try {
        $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $maxThreads)
        $pool.Open()
        if ($supportsStatusUpdates) { $Host.UI.Write("`e[?25l") }
        Write-Host "  Elapsed: 0s"
        Write-Host ""
        $runningJobs = @()
        for ($i = 0; $i -lt $Checks.Count; $i++) {
            $toolName = $Checks[$i].Name
            $progress = "{0,$padWidth}/{1}" -f ($i + 1), $Total

            $threadStatusLines[$i] = "  $ColorCyan⟳ [$progress] Running  : $toolName$ColorReset"
            Write-Host $threadStatusLines[$i]

            $ps = [System.Management.Automation.PowerShell]::Create()
            $workers.Add($ps)
            $ps.RunspacePool = $pool

            $workerInput = $sharedInput + @{
                CheckScript = $Checks[$i].Block.ToString()
                Progress = $progress
                Index = $i
                CheckDeadlineUtcTicks = [DateTimeOffset]::UtcNow.AddSeconds($TimeoutSec).Ticks
            }
            [void]$ps.AddScript((Get-ParallelCheckWorkerScript)).AddParameter('WorkerInput', $workerInput)

            $runningJobs += @{ PS = $ps; Handle = $ps.BeginInvoke(); Index = $i; StartTime = [System.Diagnostics.Stopwatch]::StartNew(); Name = $toolName }
        }

        while ($runningJobs.Count -gt 0) {
            $still = @()
            foreach ($job in $runningJobs) {
            if ($job.Handle.IsCompleted) {
                $elapsed = $job.StartTime.Elapsed
                $rawResult = $job.PS.EndInvoke($job.Handle)
                $hasErrors = $job.PS.Streams.Error.Count -gt 0
                if ($hasErrors) {
                    foreach ($err in $job.PS.Streams.Error) {
                        $results.Errors += "Parallel check error (job $($job.Index)): $err"
                    }
                }
                $job.PS.Dispose()
                [void]$workers.Remove($job.PS)
                if ($rawResult -and $rawResult.Count -gt 0) {
                    $hasErrors = $hasErrors -or $rawResult[0].Errors.Count -gt 0
                    $collectedResults[$job.Index] = $rawResult[0]
                }
                $progress = "{0,$padWidth}/{1}" -f ($job.Index + 1), $Total
                $elapsedLabel = '{0:N1}s' -f $elapsed.TotalSeconds
                if ($hasErrors) {
                    $description = "Completed with errors: $($job.Name)"
                    $threadStatusLines[$job.Index] = "  $ColorYellow! [$progress] {0,-$descriptionWidth}  {1,$durationWidth}$ColorReset" -f $description, $elapsedLabel
                } else {
                    $description = "Completed: $($job.Name)"
                    $threadStatusLines[$job.Index] = "  $ColorGreen$successIcon [$progress] {0,-$descriptionWidth}  {1,$durationWidth}$ColorReset" -f $description, $elapsedLabel
                }
                if ($supportsStatusUpdates) { & $renderThreadStatuses } else { Write-Host $threadStatusLines[$job.Index] }
            } elseif ($job.StartTime.Elapsed.TotalSeconds -ge $TimeoutSec) {
                # Kill the runspace that exceeded the timeout
                $job.PS.Stop()
                $job.PS.Dispose()
                [void]$workers.Remove($job.PS)
                # Provide a minimal result so the merge loop can handle it
                $progress = "{0,$padWidth}/{1}" -f ($job.Index + 1), $Total
                $description = "Timed out: $($job.Name)"
                $threadStatusLines[$job.Index] = "  $ColorRed✗ [$progress] {0,-$descriptionWidth}  {1,$durationWidth}$ColorReset" -f $description, "${TimeoutSec}s"
                if ($supportsStatusUpdates) { & $renderThreadStatuses } else { Write-Host $threadStatusLines[$job.Index] }
                $collectedResults[$job.Index] = New-ParallelCheckTimeoutResult -Index $job.Index -Name $job.Name -TimeoutSec $TimeoutSec
                } else {
                    $still += $job
                }
            }
            $runningJobs = $still
            if ($runningJobs.Count -gt 0) {
                if ($supportsStatusUpdates) { & $renderThreadStatuses }
                Start-Sleep -Milliseconds 250
            }
        }
    } catch {
        $operationError = $_
        throw
    } finally {
        $cleanupErrors = @()
        foreach ($worker in $workers) {
            try { $worker.Stop() } catch { $cleanupErrors += $_ }
            try { $worker.Dispose() } catch { $cleanupErrors += $_ }
        }
        $workers.Clear()
        if ($null -ne $pool) {
            try { $pool.Close() } catch { $cleanupErrors += $_ }
            try { $pool.Dispose() } catch { $cleanupErrors += $_ }
        }
        $parallelStopwatch.Stop()
        if ($supportsStatusUpdates) {
            try { $Host.UI.Write("`e[?25h") } catch { $cleanupErrors += $_ }
        }
        if (-not $operationError -and $cleanupErrors.Count -gt 0) { throw $cleanupErrors[0] }
    }
    Write-Host ""

    # Print output and merge results in original order
    for ($i = 0; $i -lt $Checks.Count; $i++) {
        if (-not $collectedResults.ContainsKey($i)) { continue }
        Merge-ParallelCheckResult -CheckResult $collectedResults[$i]
    }
}

# Compare Git for Windows release tags with their numeric package versions.
#region Public entry points
function Compare-ToolVersions {
    param([string]$Version1, [string]$Version2, [string]$Version1Source, [string]$Version2Source)

    $Version1 = $Version1 -replace '^v?(\d+\.\d+\.\d+)\.windows\.(\d+)$', '$1.$2'
    $Version2 = $Version2 -replace '^v?(\d+\.\d+\.\d+)\.windows\.(\d+)$', '$1.$2'
    # WinGet omits the revision for the first Git for Windows build.
    $Version1 = $Version1 -replace '^v?(\d+\.\d+\.\d+)\.1$', '$1'
    $Version2 = $Version2 -replace '^v?(\d+\.\d+\.\d+)\.1$', '$1'
    Compare-SemanticVersions -Version1 $Version1 -Version2 $Version2
}
#endregion

#region Private helpers
#endregion

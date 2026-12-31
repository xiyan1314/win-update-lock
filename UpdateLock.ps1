#Requires -Version 5.1
<#
    WinUpdateLock CLI entry.
    Usage:
      UpdateLock.ps1 -Action menu|lock|unlock|update|status|help
      UpdateLock.ps1 -Action update -DryRun
#>

[CmdletBinding()]
param(
    [ValidateSet('menu', 'lock', 'unlock', 'update', 'status', 'help', 'autolock')]
    [string]$Action = 'menu',

    [switch]$DryRun,
    [switch]$IncludeFeatureUpdates,
    [switch]$NoPause
)

. (Join-Path $PSScriptRoot 'UpdateLock.Core.ps1')

if (-not (Test-IsAdministrator)) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'))
    if ($Action -ne 'menu') { $argList += @('-Action', $Action) }
    if ($DryRun) { $argList += '-DryRun' }
    if ($IncludeFeatureUpdates) { $argList += '-IncludeFeatureUpdates' }
    if ($NoPause) { $argList += '-NoPause' }
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs | Out-Null
    } catch {
        Write-Host '需要管理员权限，UAC 被取消或失败。'
        if (-not $NoPause) { Read-Host '按回车退出' | Out-Null }
    }
    exit
}

switch ($Action) {
    'lock' { Invoke-Lock }
    'unlock' { Invoke-Unlock }
    'update' { Invoke-UpdateFlow -DryRunMode:$DryRun -IncludeFeature:$IncludeFeatureUpdates }
    'status' { Write-Get-Status }
    'help' { Show-Help }
    'autolock' { Remove-UpdateWatchdog; Invoke-Lock }
    default { Show-Menu }
}

if ($Action -ne 'menu' -and -not $NoPause) { Read-Host '按回车退出' | Out-Null }

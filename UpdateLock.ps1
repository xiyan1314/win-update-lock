#Requires -Version 5.1
<#
    WinUpdateLock CLI entry.
    Usage:
      UpdateLock.ps1 -Action menu|lock|unlock|update|status|selfcheck|help
      UpdateLock.ps1 -Action update -DryRun
#>

[CmdletBinding()]
param(
    [ValidateSet('menu', 'lock', 'unlock', 'update', 'status', 'help', 'autolock', 'checkupdate', 'updateapp', 'selfcheck')]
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
        Start-Process -FilePath $script:PowerShellExePath -ArgumentList $argList -Verb RunAs | Out-Null
    } catch {
        Write-Host (T '需要管理员权限，UAC 被取消或失败。')
        if (-not $NoPause) { Read-Host (T '按回车退出') | Out-Null }
    }
    exit
}

# autolock is the scheduled timeout safety net. If the machine-wide mutex is free it
# performs the normal lock; if a stuck operation still holds it, it must not wait and
# must instead run the emergency lock (services/policies/service-key ACLs only, no shared
# SYSTEM helper task). This keeps the safety net working without racing a stuck job.
$mutatingAction = @('lock', 'unlock', 'update', 'updateapp') -contains $Action
$cliOperationLockAcquired = $false
try {
if ($mutatingAction) {
    if (-not (Enter-UpdateOperationLock -Kind $Action)) {
        Write-Host (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。')
        if (-not $NoPause) { Read-Host (T '按回车退出') | Out-Null }
        exit 1
    }
    $cliOperationLockAcquired = $true
}
switch ($Action) {
    'lock' { Invoke-Lock }
    'unlock' { Invoke-Unlock }
    'update' { Invoke-UpdateFlow -DryRunMode:$DryRun -IncludeFeature:$IncludeFeatureUpdates }
    'status' { Write-Get-Status }
    'help' { Show-Help }
    'autolock' {
        $autolockMutexHeld = $false
        try {
            $autolockMutexHeld = Enter-UpdateOperationLock -Kind 'autolock' -WaitMs 0
            if ($autolockMutexHeld) {
                try {
                    Invoke-Lock
                } catch {
                    $lockError = [string]$_.Exception.Message
                    try { Write-AppLog ((T '超时守护常规上锁失败，改用应急上锁: ') + $lockError) 'WARN' } catch { }
                    Invoke-WatchdogEmergencyLock
                }
            } else {
                Invoke-WatchdogEmergencyLock
            }
        } finally {
            if ($autolockMutexHeld) { Exit-UpdateOperationLock }
        }
    }
    'checkupdate' {
        try {
            $info = Get-AppUpdateInfo
            if ($info.UpdateAvailable) {
                Write-Host ((T '发现新版本 ') + $info.LatestVersion + (T '（当前 ') + $info.CurrentVersion + (T '）'))
                Write-Host ((T '手动下载地址: ') + $script:AppRepositoryUrl)
                if ($info.Notes) {
                    Write-Host ''
                    Write-Host ((T '更新内容 v') + $info.LatestVersion + ':')
                    Write-Host $info.Notes
                } elseif ($info.NotesError) {
                    Write-Host ((T '无法读取更新说明: ') + $info.NotesError)
                }
            } else {
                Write-Host ((T '当前已是最新版本 ') + $info.CurrentVersion)
            }
        } catch {
            Write-Host ((T '检查更新失败: ') + $_.Exception.Message)
            Write-Host ((T '手动下载地址: ') + $script:AppRepositoryUrl)
        }
    }
    'selfcheck' {
        try {
            $report = Get-LockSelfCheck
            if ($report.Healthy) {
                Write-Host ((T '锁状态自检通过（当前状态: ') + $report.State + (T '）'))
            } else {
                Write-Host ((T '锁状态自检发现问题（当前状态: ') + $report.State + (T '，') + $report.IssueCount + (T ' 项）'))
                foreach ($issue in @($report.Issues)) { Write-Host ('  - ' + [string]$issue) }
            }
        } catch { Write-Host ((T '锁状态自检失败: ') + $_.Exception.Message) }
    }
    'updateapp' {
        try {
            $pre = Get-AppUpdateInfo
            if ($pre.UpdateAvailable) {
                Write-Host ((T '发现新版本 ') + $pre.LatestVersion + (T '（当前 ') + $pre.CurrentVersion + (T '）'))
                Write-Host ((T '手动下载地址: ') + $script:AppRepositoryUrl)
                if ($pre.Notes) {
                    Write-Host ''
                    Write-Host ((T '更新内容 v') + $pre.LatestVersion + ':')
                    Write-Host $pre.Notes
                } elseif ($pre.NotesError) {
                    Write-Host ((T '无法读取更新说明: ') + $pre.NotesError)
                }
                Write-Host ''
            }
            $res = Invoke-AppUpdate
            if ($res.Installed) {
                Write-Host ((T '软件更新已安装: ') + $res.NewVersion + (T '；请重新打开程序。旧文件备份在: ') + $res.BackupDir)
            } else {
                Write-Host $res.Message
            }
        } catch {
            Write-Host ((T '软件更新失败: ') + $_.Exception.Message)
            Write-Host ((T '手动下载地址: ') + $script:AppRepositoryUrl)
        }
    }
    default { Show-Menu }
}
}
finally {
    if ($cliOperationLockAcquired) { Exit-UpdateOperationLock }
}

if ($Action -ne 'menu' -and -not $NoPause) { Read-Host (T '按回车退出') | Out-Null }

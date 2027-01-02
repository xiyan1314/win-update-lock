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

# A green package or an old clone must not keep running as the long-lived application.
# Deploy/upgrade the protected runtime, migrate old tasks/shortcuts, then run from the runtime.
$startupWasRuntime = Test-UpdateAppRootIsRuntime

# The timeout watchdog must remain able to lock even if deployment is blocked by an
# update session or a stuck operation mutex. If a healthy runtime exists, run it directly.
if ($Action -eq 'autolock' -and -not $startupWasRuntime) {
    $autolockRuntime = $null
    try { $autolockRuntime = Get-UpdateRuntimeInstalledInfo -RuntimeRoot (Get-UpdateRuntimeRoot) } catch { $autolockRuntime = $null }
    if ($autolockRuntime -and $autolockRuntime.Healthy) {
        $runtimeCli = Join-Path $autolockRuntime.Root 'UpdateLock.ps1'
        if (Test-Path -LiteralPath $runtimeCli -PathType Leaf) {
            $autolockArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $runtimeCli + '"'), '-Action', 'autolock')
            if ($NoPause) { $autolockArgs += '-NoPause' }
            & $script:PowerShellExePath @autolockArgs
            $autolockExit = $LASTEXITCODE
            if ($null -eq $autolockExit) { $autolockExit = 0 }
            exit $autolockExit
        }
    }
    try {
        $autolockPrep = Invoke-UpdateRuntimeDeployment -PackageRoot $script:AppRoot -EntryKind 'CLI' -IgnoreActiveChecks
        foreach ($notice in @(Get-UpdateRuntimeDeploymentNotices -Result $autolockPrep)) { Write-Host $notice }
        $runtimeCli = Join-Path $autolockPrep.RuntimeRoot 'UpdateLock.ps1'
        if (-not (Test-Path -LiteralPath $runtimeCli -PathType Leaf)) { throw (T '找不到 UpdateLock.ps1。') }
        $autolockArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $runtimeCli + '"'), '-Action', 'autolock')
        if ($NoPause) { $autolockArgs += '-NoPause' }
        & $script:PowerShellExePath @autolockArgs
        $autolockExit = $LASTEXITCODE
        if ($null -eq $autolockExit) { $autolockExit = 0 }
        exit $autolockExit
    } catch {
        $deployError = [string]$_.Exception.Message
        try {
            Write-Host ((T '无法部署受保护运行文件，改用应急上锁: ') + $deployError)
            Invoke-WatchdogEmergencyLock
            exit 0
        } catch {
            Write-Host ((T '应急上锁失败: ') + $_.Exception.Message)
            exit 1
        }
    }
}

$prep = $null
try { $prep = Invoke-UpdateRuntimeEntryPreparation -EntryKind 'CLI' } catch {
    Write-Host ((T '无法部署受保护运行文件: ') + $_.Exception.Message)
    if (-not $NoPause) { Read-Host (T '按回车退出') | Out-Null }
    exit 1
}
if ($prep) {
    foreach ($notice in @(Get-UpdateRuntimeDeploymentNotices -Result $prep)) { Write-Host $notice }
    if ($prep.Errors -and @($prep.Errors).Count -gt 0) {
        if ($Action -ne 'autolock') {
            Write-Host ((T '旧计划任务或快捷方式迁移失败: ') + (@($prep.Errors) -join '; '))
            if (-not $NoPause) { Read-Host (T '按回车退出') | Out-Null }
            exit 1
        }
    }
    if (-not $startupWasRuntime) {
        $runtimeCli = Join-Path $prep.RuntimeRoot 'UpdateLock.ps1'
        if (-not (Test-Path -LiteralPath $runtimeCli -PathType Leaf)) {
            Write-Host (T '找不到 UpdateLock.ps1。')
            if (-not $NoPause) { Read-Host (T '按回车退出') | Out-Null }
            exit 1
        }
        $relaunchArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $runtimeCli + '"'))
        if ($Action -ne 'menu') { $relaunchArgs += @('-Action', $Action) }
        if ($DryRun) { $relaunchArgs += '-DryRun' }
        if ($IncludeFeatureUpdates) { $relaunchArgs += '-IncludeFeatureUpdates' }
        if ($NoPause) { $relaunchArgs += '-NoPause' }
        & $script:PowerShellExePath @relaunchArgs
        $relaunchExit = $LASTEXITCODE
        if ($null -eq $relaunchExit) { $relaunchExit = 0 }
        exit $relaunchExit
    }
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
            if ($info.UpdateAvailable -and (($info.SignatureVerified -ne $true) -or [string]::IsNullOrWhiteSpace([string]$info.SigningKeyId))) {
                throw (T '更新清单签名未通过验证，已拒绝提供自动更新。')
            }
            if ($info.UpdateAvailable) {
                Write-Host ((T '发现新版本 ') + $info.LatestVersion + (T '（当前 ') + $info.CurrentVersion + (T '）'))
                Write-Host ((T '更新清单签名校验通过（Ed25519，密钥: ') + [string]$info.SigningKeyId + (T '）。'))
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
            Write-Host (T '如果错误与签名校验有关，请不要绕过校验手动安装该版本；请等待修复或核对官方说明。')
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
            if ($pre.UpdateAvailable -and (($pre.SignatureVerified -ne $true) -or [string]::IsNullOrWhiteSpace([string]$pre.SigningKeyId))) {
                throw (T '更新清单签名未通过验证，已拒绝提供自动更新。')
            }
            if ($pre.UpdateAvailable) {
                Write-Host ((T '发现新版本 ') + $pre.LatestVersion + (T '（当前 ') + $pre.CurrentVersion + (T '）'))
                Write-Host ((T '更新清单签名校验通过（Ed25519，密钥: ') + [string]$pre.SigningKeyId + (T '）。'))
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
            Write-Host (T '如果错误与签名校验有关，请不要绕过校验手动安装该版本；请等待修复或核对官方说明。')
        }
    }
    default { Show-Menu }
}
}
finally {
    if ($cliOperationLockAcquired) { Exit-UpdateOperationLock }
}

if ($Action -ne 'menu' -and -not $NoPause) { Read-Host (T '按回车退出') | Out-Null }

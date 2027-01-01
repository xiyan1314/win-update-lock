#Requires -Version 5.1
<#
    WinUpdateLock monthly reminder.
    Scheduled task WinUpdateLock-Reminder calls this script with highest privileges.
    Shows a lock self-check summary and optionally opens the main GUI.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
} catch { }

. (Join-Path $PSScriptRoot 'UpdateLock.Core.ps1')

if (-not (Test-IsAdministrator)) {
    $argList = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'))
    try { Start-Process -FilePath $script:PowerShellExePath -ArgumentList $argList -Verb RunAs | Out-Null } catch { }
    exit
}

$startupWasRuntime = Test-UpdateAppRootIsRuntime
$prep = $null
try { $prep = Invoke-UpdateRuntimeEntryPreparation -EntryKind 'Reminder' } catch {
    try { [System.Windows.Forms.MessageBox]::Show(((T '无法部署受保护运行文件: ') + $_.Exception.Message), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null } catch { }
    exit 1
}
if ($prep) {
    if ($prep.Errors -and @($prep.Errors).Count -gt 0) {
        try {
            [System.Windows.Forms.MessageBox]::Show(((T '旧计划任务或快捷方式迁移失败: ') + (@($prep.Errors) -join [Environment]::NewLine)), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch { }
        exit 1
    }
    if (-not $startupWasRuntime) {
        $runtimeReminder = Join-Path $prep.RuntimeRoot 'UpdateLock.Reminder.ps1'
        if (-not (Test-Path -LiteralPath $runtimeReminder -PathType Leaf)) {
            try { [System.Windows.Forms.MessageBox]::Show((T '找不到 UpdateLock.Reminder.ps1。'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null } catch { }
            exit 1
        }
        $runtimeArgs = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $runtimeReminder + '"'))
        try { Start-Process -FilePath $script:PowerShellExePath -ArgumentList $runtimeArgs -WorkingDirectory $prep.RuntimeRoot | Out-Null } catch { }
        exit
    }
}

$report = $null
$checkError = ''
try { $report = Get-LockSelfCheck } catch { $checkError = [string]$_.Exception.Message }

$lines = @()
$lines += (T '已经过了一个月，记得按需检查 Windows 更新。')
$lines += (T 'Windows 更新由 WinUpdateLock 控制，只会在你操作时发生。')
$lines += ''
if ($checkError) {
    $lines += ((T '锁状态自检失败: ') + $checkError)
} elseif ($report) {
    $lines += ((T '当前状态: ') + $report.State)
    if ($report.Healthy) {
        $lines += (T '锁状态自检：通过（服务、任务、策略、服务键 ACL、备份均正常）。')
    } else {
        $lines += ((T '锁状态自检：发现 ') + @($report.Issues).Count + (T ' 个问题。'))
        foreach ($issue in @($report.Issues)) { $lines += (' - ' + [string]$issue) }
        $lines += ''
        $lines += (T '打开 WinUpdateLock 可以查看状态并重新锁定。')
    }
}
$lines += ''
$lines += (T '要现在打开 WinUpdateLock 吗？')

if ($report -and -not $report.Healthy) {
    $icon = [System.Windows.Forms.MessageBoxIcon]::Warning
} else {
    $icon = [System.Windows.Forms.MessageBoxIcon]::Information
}

$result = [System.Windows.Forms.MessageBox]::Show(
    ($lines -join [Environment]::NewLine),
    (T 'WinUpdateLock 每月提醒'),
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    $icon,
    [System.Windows.Forms.MessageBoxDefaultButton]::Button2
)
if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
    try { Start-Process -FilePath (Join-Path $PSScriptRoot 'UpdateLock.GUI.cmd') } catch { }
}

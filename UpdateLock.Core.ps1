<#
    WinUpdateLock shared core (dot-sourced by UpdateLock.ps1 and UpdateLock.GUI.ps1).
    All functions and script-scope settings live here.
#>

$ErrorActionPreference = 'Continue'
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding = [Console]::OutputEncoding
    $Host.UI.RawUI.WindowTitle = 'WinUpdateLock'
} catch { }

$script:Version = '0.8.0'
$script:DataDir = Join-Path $env:ProgramData 'WinUpdateLock'
$script:BackupFile = Join-Path $script:DataDir 'backup.json'
$script:LogDir = $script:DataDir
$script:LogFile = Join-Path $script:DataDir 'update-lock.log'
$script:AppRoot = $PSScriptRoot
$script:AppRepositorySlug = 'xiyan1314/win-update-lock'
$script:AppRepositoryUrl = 'https://github.com/xiyan1314/win-update-lock'
$script:HelperSource = Join-Path $PSScriptRoot 'SystemTaskAction.ps1'
$script:HelperCopy = Join-Path $script:DataDir 'SystemTaskAction.ps1'
$script:TaskRequest = Join-Path $script:DataDir 'task-request.json'
$script:TaskResult = Join-Path $script:DataDir 'task-result.json'
$script:SystemTaskName = 'WinUpdateLock-SystemTaskAction'
$script:AutoRelockTaskName = 'WinUpdateLock-AutoRelock'
$script:ReminderTaskName = 'WinUpdateLock-Reminder'
$script:StartupTaskName = 'WinUpdateLock-Startup'
$script:SettingsFile = Join-Path $script:DataDir 'settings.json'
$script:UpdateModeMarker = Join-Path $script:DataDir 'update-mode.json'
$script:UpdateWatchdogMinutes = 30
$script:UpdateInstallWatchdogMinutes = 120
if ($env:WINUPDATELOCK_UPDATE_TIMEOUT_MINUTES) {
    $watchdogOverride = 0
    if ([int]::TryParse([string]$env:WINUPDATELOCK_UPDATE_TIMEOUT_MINUTES, [ref]$watchdogOverride) -and $watchdogOverride -ge 1) {
        $script:UpdateWatchdogMinutes = $watchdogOverride
        $script:UpdateInstallWatchdogMinutes = $watchdogOverride
    }
}
$script:ServiceNames = @('wuauserv', 'UsoSvc', 'WaaSMedicSvc')
$script:PolicyRoot = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$script:PolicyAu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
$script:UxSettings = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
$script:PolicyRootNames = @('DisableWindowsUpdateAccess', 'SetDisableUXWUAccess')
$script:PolicyAuNames = @('NoAutoUpdate')
$script:PauseNames = @('PauseUpdatesStartTime', 'PauseUpdatesExpiryTime', 'PauseFeatureUpdatesStartTime', 'PauseFeatureUpdatesEndTime', 'PauseQualityUpdatesStartTime', 'PauseQualityUpdatesEndTime')
$script:TaskPaths = @('\Microsoft\Windows\UpdateOrchestrator\*', '\Microsoft\Windows\WindowsUpdate\*')
$script:TaskFolders = @('\Microsoft\Windows\UpdateOrchestrator', '\Microsoft\Windows\WindowsUpdate')
$script:DefaultServiceStarts = @{ wuauserv = 3; UsoSvc = 2; WaaSMedicSvc = 3 }

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Initialize-AppData {
    if (-not (Test-Path -LiteralPath $script:DataDir)) {
        New-Item -ItemType Directory -Force -Path $script:DataDir | Out-Null
    }
}

function Write-AppLog {
    param(
        [string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    try {
        Initialize-AppData
        $logDir = Split-Path -Parent $script:LogFile
        if ($logDir -and -not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Force -Path $logDir | Out-Null }
        Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch { }
}

function Get-PropertyOrNull {
    param([string]$Path, [string]$Name)
    try {
        $item = Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop
        if ($null -ne $item -and $item.PSObject.Properties.Name -contains $Name) {
            return $item.$Name
        }
    } catch { }
    return $null
}

function Get-ServiceStartNumber {
    param([string]$Name)
    try {
        $item = Get-ItemProperty -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name) -Name Start -ErrorAction Stop
        return [int]$item.Start
    } catch {
        return $null
    }
}

function Set-ServiceStartNumber {
    param([string]$Name, [int]$Start)
    $mapping = @{ 2 = 'Automatic'; 3 = 'Manual'; 4 = 'Disabled' }
    if ($mapping.ContainsKey($Start)) {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if (-not ($svc -and $svc.StartType -eq $mapping[$Start])) {
            try { Set-Service -Name $Name -StartupType $mapping[$Start] -ErrorAction Stop }
            catch {
                if ($Name -ne 'WaaSMedicSvc') {
                    Write-AppLog ("设置服务 " + $Name + " 启动类型失败（可能是受保护服务）: " + $_.Exception.Message) 'WARN'
                }
            }
        }
    }
    try {
        Set-ItemProperty -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name) -Name Start -Value $Start -ErrorAction Stop
    } catch {
        Write-AppLog ("写入服务 " + $Name + " 的注册表 Start 失败: " + $_.Exception.Message) 'WARN'
    }
}

function Get-ServiceKeyDaclSddl {
    param([string]$Name)
    $sub = 'SYSTEM\CurrentControlSet\Services\' + $Name
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadSubTree)
    if (-not $key) { throw ('无法打开服务键 ' + $Name) }
    try {
        $security = $key.GetAccessControl([System.Security.AccessControl.AccessControlSections]::Access)
        return $security.GetSecurityDescriptorSddlForm([System.Security.AccessControl.AccessControlSections]::Access)
    } finally {
        $key.Close()
    }
}

function Set-ServiceKeyLockedAcl {
    param([string]$Name)
    $adminSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $systemSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
    $denyRights = [System.Security.AccessControl.RegistryRights]::SetValue -bor
        [System.Security.AccessControl.RegistryRights]::CreateSubKey -bor
        [System.Security.AccessControl.RegistryRights]::Delete -bor
        [System.Security.AccessControl.RegistryRights]::ChangePermissions -bor
        [System.Security.AccessControl.RegistryRights]::TakeOwnership
    $openRights = [System.Security.AccessControl.RegistryRights]::ReadPermissions -bor
        [System.Security.AccessControl.RegistryRights]::ChangePermissions -bor
        [System.Security.AccessControl.RegistryRights]::TakeOwnership
    $sub = 'SYSTEM\CurrentControlSet\Services\' + $Name
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $openRights)
    if (-not $key) { throw ('无法打开服务键 ' + $Name) }
    try {
        $acl = $key.GetAccessControl()
        $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        foreach ($rule in $rules) {
            if ($rule.IdentityReference.Value -eq 'S-1-5-18' -and $rule.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Deny) {
                [void]$acl.RemoveAccessRuleSpecific($rule)
            }
        }
        [void]$acl.AddAccessRule((New-Object System.Security.AccessControl.RegistryAccessRule($adminSid, [System.Security.AccessControl.RegistryRights]::FullControl, [System.Security.AccessControl.AccessControlType]::Allow)))
        [void]$acl.AddAccessRule((New-Object System.Security.AccessControl.RegistryAccessRule($systemSid, [System.Security.AccessControl.RegistryRights]::FullControl, [System.Security.AccessControl.AccessControlType]::Allow)))
        [void]$acl.AddAccessRule((New-Object System.Security.AccessControl.RegistryAccessRule($systemSid, $denyRights, [System.Security.AccessControl.AccessControlType]::Deny)))
        $acl.SetOwner($adminSid)
        $key.SetAccessControl($acl)
    } finally {
        $key.Close()
    }
}

function Restore-ServiceKeyAcl {
    param([string]$Name, [string]$Sddl)
    $openRights = [System.Security.AccessControl.RegistryRights]::ReadPermissions -bor
        [System.Security.AccessControl.RegistryRights]::ChangePermissions -bor
        [System.Security.AccessControl.RegistryRights]::TakeOwnership
    $sub = 'SYSTEM\CurrentControlSet\Services\' + $Name
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $openRights)
    if (-not $key) { throw ('无法打开服务键 ' + $Name) }
    try {
        if ($Sddl) {
            try {
                $security = New-Object System.Security.AccessControl.RegistrySecurity
                $security.SetSecurityDescriptorSddlForm($Sddl)
                $key.SetAccessControl($security)
                return
            } catch {
                Write-AppLog ("还原 " + $Name + " 原始 ACL 失败，使用兼容还原: " + $_.Exception.Message) 'WARN'
            }
        }
        $acl = $key.GetAccessControl()
        $systemSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
        $adminSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
        $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        foreach ($rule in $rules) {
            if ($rule.IdentityReference.Value -eq 'S-1-5-18' -and $rule.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Deny) {
                [void]$acl.RemoveAccessRuleSpecific($rule)
            }
        }
        [void]$acl.AddAccessRule((New-Object System.Security.AccessControl.RegistryAccessRule($systemSid, [System.Security.AccessControl.RegistryRights]::FullControl, [System.Security.AccessControl.AccessControlType]::Allow)))
        [void]$acl.AddAccessRule((New-Object System.Security.AccessControl.RegistryAccessRule($adminSid, [System.Security.AccessControl.RegistryRights]::FullControl, [System.Security.AccessControl.AccessControlType]::Allow)))
        $key.SetAccessControl($acl)
    } finally {
        $key.Close()
    }
}

function Test-ServiceKeyAclLocked {
    param([string]$Name)
    try {
        $acl = Get-Acl -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name) -ErrorAction Stop
        $systemSid = 'S-1-5-18'
        $denied = 0
        foreach ($rule in @($acl.Access)) {
            if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Deny) { continue }
            $sid = $null
            if ($rule.IdentityReference -is [System.Security.Principal.SecurityIdentifier]) {
                $sid = $rule.IdentityReference.Value
            } else {
                try { $sid = $rule.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value } catch { $sid = $null }
            }
            if ($sid -eq $systemSid) { $denied = $denied -bor [int]$rule.RegistryRights }
        }
        $required = [int]([System.Security.AccessControl.RegistryRights]::SetValue -bor
            [System.Security.AccessControl.RegistryRights]::CreateSubKey -bor
            [System.Security.AccessControl.RegistryRights]::Delete -bor
            [System.Security.AccessControl.RegistryRights]::ChangePermissions -bor
            [System.Security.AccessControl.RegistryRights]::TakeOwnership)
        return (($denied -band $required) -eq $required)
    } catch {
        return $false
    }
}

function Get-UpdateTaskObjects {
    return @(Get-ScheduledTask -TaskPath $script:TaskPaths -ErrorAction SilentlyContinue)
}

function ConvertTo-TaskStateName {
    param($State)
    $number = 0
    if ([int]::TryParse([string]$State, [ref]$number)) {
        switch ($number) {
            0 { return 'Unknown' }
            1 { return 'Disabled' }
            2 { return 'Queued' }
            3 { return 'Ready' }
            4 { return 'Running' }
            default { return ('State' + $number) }
        }
    }
    return [string]$State
}

function Get-TaskSnapshot {
    # The ScheduledTasks module/cmdlets are expensive to load and query (~1s).
    # Reading the Task Scheduler 2.0 COM API is much faster and avoids loading the module.
    $out = @()
    $folderFailed = $false
    try {
        $scheduler = New-Object -ComObject Schedule.Service
        $scheduler.Connect()
        foreach ($folderPath in $script:TaskFolders) {
            try {
                $folder = $scheduler.GetFolder($folderPath)
                $tasks = $folder.GetTasks(1)
                foreach ($t in $tasks) {
                    $out += [ordered]@{
                        TaskPath = $folderPath.TrimEnd('\') + '\'
                        TaskName = [string]$t.Name
                        State = (ConvertTo-TaskStateName -State $t.State)
                    }
                }
            } catch {
                $folderFailed = $true
            }
        }
        if ($out.Count -gt 0 -and -not $folderFailed) {
            return ,@($out | Sort-Object { $_.TaskPath }, { $_.TaskName })
        }
    } catch { }
    $out = @()
    try {
        foreach ($t in Get-UpdateTaskObjects) {
            $out += [ordered]@{ TaskPath = [string]$t.TaskPath; TaskName = [string]$t.TaskName; State = [string]$t.State }
        }
    } catch { }
    return ,$out
}

function Test-ScheduledTaskExists {
    param(
        [string]$TaskName,
        [string]$TaskPath = '\'
    )
    if (-not $TaskName) { return $false }
    try {
        $scheduler = New-Object -ComObject Schedule.Service
        $scheduler.Connect()
        $folderPath = [string]$TaskPath
        if (-not $folderPath) { $folderPath = '\' }
        if (-not $folderPath.EndsWith('\')) { $folderPath += '\' }
        $folder = $scheduler.GetFolder($folderPath)
        $null = $folder.GetTask($TaskName)
        return $true
    } catch {
        return $false
    }
}

function Invoke-SystemTaskAction {
    param([object[]]$TaskStates)
    if (-not $TaskStates -or $TaskStates.Count -eq 0) { return $null }
    Initialize-AppData
    if (-not (Test-Path -LiteralPath $script:HelperSource)) {
        throw ('缺少辅助脚本: ' + $script:HelperSource)
    }
    Copy-Item -LiteralPath $script:HelperSource -Destination $script:HelperCopy -Force
    Remove-Item -LiteralPath $script:TaskResult -Force -ErrorAction SilentlyContinue
    $request = [ordered]@{
        GeneratedAt = (Get-Date).ToString('o')
        Tasks = @($TaskStates | ForEach-Object {
            [ordered]@{ TaskPath = [string]$_.TaskPath; TaskName = [string]$_.TaskName; State = [string]$_.State }
        })
    }
    $request | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:TaskRequest -Encoding UTF8
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script:HelperCopy + '" -RequestPath "' + $script:TaskRequest + '" -ResultPath "' + $script:TaskResult + '"'
    $taskAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argLine
    $trigger = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(5))
    $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
    try {
        Register-ScheduledTask -TaskName $script:SystemTaskName -Action $taskAction -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        Start-ScheduledTask -TaskName $script:SystemTaskName
        $deadline = (Get-Date).AddSeconds(90)
        while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $script:TaskResult)) {
            Start-Sleep -Milliseconds 500
        }
    } finally {
        Unregister-ScheduledTask -TaskName $script:SystemTaskName -Confirm:$false -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path -LiteralPath $script:TaskResult)) {
        throw 'SYSTEM 任务操作超时，没有拿到结果。'
    }
    $result = Get-Content -LiteralPath $script:TaskResult -Raw -Encoding UTF8 | ConvertFrom-Json
    Remove-Item -LiteralPath $script:TaskRequest -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:TaskResult -Force -ErrorAction SilentlyContinue
    if ($result.Results) {
        foreach ($r in @($result.Results)) {
            if (-not $r.Success) {
                Write-AppLog ("任务 " + $r.TaskName + " 设置失败: " + $r.Error) 'WARN'
            }
        }
    }
    return $result
}

function Get-PolicySnapshot {
    $root = [ordered]@{}
    foreach ($n in $script:PolicyRootNames) {
        $root[$n] = Get-PropertyOrNull -Path $script:PolicyRoot -Name $n
    }
    $au = [ordered]@{}
    foreach ($n in $script:PolicyAuNames) {
        $au[$n] = Get-PropertyOrNull -Path $script:PolicyAu -Name $n
    }
    return [ordered]@{ Root = $root; Au = $au }
}

function Set-PolicyLock {
    foreach ($keyPath in @($script:PolicyRoot, $script:PolicyAu)) {
        if (-not (Test-Path -LiteralPath $keyPath)) {
            New-Item -Path $keyPath -Force | Out-Null
        }
    }
    foreach ($n in $script:PolicyRootNames) {
        New-ItemProperty -Path $script:PolicyRoot -Name $n -Value 1 -PropertyType DWord -Force | Out-Null
    }
    foreach ($n in $script:PolicyAuNames) {
        New-ItemProperty -Path $script:PolicyAu -Name $n -Value 1 -PropertyType DWord -Force | Out-Null
    }
}

function Restore-PolicySnapshot {
    param($Snapshot)
    foreach ($n in $script:PolicyRootNames) {
        $value = $null
        if ($Snapshot -and $Snapshot.Root -and $Snapshot.Root.PSObject.Properties[$n]) {
            $value = $Snapshot.Root.PSObject.Properties[$n].Value
        }
        try {
            if ($null -eq $value) {
                Remove-ItemProperty -Path $script:PolicyRoot -Name $n -ErrorAction SilentlyContinue
            } else {
                if (-not (Test-Path -LiteralPath $script:PolicyRoot)) { New-Item -Path $script:PolicyRoot -Force | Out-Null }
                New-ItemProperty -Path $script:PolicyRoot -Name $n -Value ([int]$value) -PropertyType DWord -Force | Out-Null
            }
        } catch { Write-AppLog ("恢复策略 " + $n + " 失败: " + $_.Exception.Message) 'WARN' }
    }
    foreach ($n in $script:PolicyAuNames) {
        $value = $null
        if ($Snapshot -and $Snapshot.Au -and $Snapshot.Au.PSObject.Properties[$n]) {
            $value = $Snapshot.Au.PSObject.Properties[$n].Value
        }
        try {
            if ($null -eq $value) {
                Remove-ItemProperty -Path $script:PolicyAu -Name $n -ErrorAction SilentlyContinue
            } else {
                if (-not (Test-Path -LiteralPath $script:PolicyAu)) { New-Item -Path $script:PolicyAu -Force | Out-Null }
                New-ItemProperty -Path $script:PolicyAu -Name $n -Value ([int]$value) -PropertyType DWord -Force | Out-Null
            }
        } catch { Write-AppLog ("恢复策略 " + $n + " 失败: " + $_.Exception.Message) 'WARN' }
    }
}

function Clear-PauseSettings {
    foreach ($n in $script:PauseNames) {
        try { Remove-ItemProperty -Path $script:UxSettings -Name $n -ErrorAction SilentlyContinue } catch { }
    }
}

function Get-OverallState {
    $fullyDisabled = 0
    $startLockPresent = 0
    $aclLocked = 0
    $running = 0
    foreach ($n in $script:ServiceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        $regStart = Get-ServiceStartNumber -Name $n
        if (($svc -and $svc.StartType -eq 'Disabled') -or $regStart -eq 4) { $startLockPresent++ }
        if ($svc -and $svc.StartType -eq 'Disabled' -and $regStart -eq 4) { $fullyDisabled++ }
        if ($svc -and $svc.Status -eq 'Running') { $running++ }
        if (Test-ServiceKeyAclLocked -Name $n) { $aclLocked++ }
    }
    $p1 = Get-PropertyOrNull -Path $script:PolicyRoot -Name 'DisableWindowsUpdateAccess'
    $p2 = Get-PropertyOrNull -Path $script:PolicyRoot -Name 'SetDisableUXWUAccess'
    $p3 = Get-PropertyOrNull -Path $script:PolicyAu -Name 'NoAutoUpdate'
    $rootPolicyOn = (($p1 -eq 1) -and ($p2 -eq 1))
    $fullPolicyOn = ($rootPolicyOn -and ($p3 -eq 1))
    $tasks = Get-TaskSnapshot
    $taskLocked = (@($tasks | Where-Object { $_.State -ne 'Disabled' }).Count -eq 0)
    if ($fullyDisabled -eq 3 -and $running -eq 0 -and $aclLocked -eq 3 -and $fullPolicyOn -and $taskLocked) { return 'Locked' }
    # Keep the original Unlocked semantics: this is also used by the CLI update
    # flow and the uninstaller while update mode temporarily releases services.
    if ($startLockPresent -eq 0 -and $aclLocked -eq 0 -and -not $rootPolicyOn) { return 'Unlocked' }
    return 'Mixed'
}

function Get-LockSelfCheck {
    $issues = New-Object System.Collections.Generic.List[string]
    if (-not (Test-IsAdministrator)) { $issues.Add('当前进程未以管理员身份运行，无法完整检查或管理系统级配置') }
    $state = Get-OverallState
    if ($state -ne 'Locked') { $issues.Add('总体状态不是已锁定: ' + $state) }
    foreach ($n in $script:ServiceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        if (-not $svc) { $issues.Add(($n + ': 服务不存在')); continue }
        $regStart = Get-ServiceStartNumber -Name $n
        if ($svc.StartType -ne 'Disabled' -or $regStart -ne 4) { $issues.Add(($n + ': 启动类型未完全禁用')) }
        if ($svc.Status -ne 'Stopped') { $issues.Add(($n + ': 服务当前在运行')) }
        if (-not (Test-ServiceKeyAclLocked -Name $n)) { $issues.Add(($n + ': 服务键 ACL 未锁定')) }
    }
    $tasks = Get-TaskSnapshot
    $badTasks = @($tasks | Where-Object { $_.State -ne 'Disabled' }).Count
    if ($badTasks -gt 0) { $issues.Add(('有 ' + $badTasks + ' 个 Windows 更新任务未禁用')) }
    if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name 'DisableWindowsUpdateAccess') -ne 1) { $issues.Add('策略 DisableWindowsUpdateAccess 未启用') }
    if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name 'SetDisableUXWUAccess') -ne 1) { $issues.Add('策略 SetDisableUXWUAccess 未启用') }
    if ((Get-PropertyOrNull -Path $script:PolicyAu -Name 'NoAutoUpdate') -ne 1) { $issues.Add('策略 NoAutoUpdate 未启用') }
    if (-not (Test-Path -LiteralPath $script:BackupFile)) {
        $issues.Add('备份文件 backup.json 不存在')
    } else {
        $backup = Read-Backup
        if (-not $backup) { $issues.Add('备份文件 backup.json 损坏或无法读取') }
        elseif (-not (Test-BackupIntegrity -Backup $backup)) { $issues.Add('备份文件内容不完整，无法完整还原系统状态') }
    }
    if (Test-UpdateModeActive) { $issues.Add('当前处于更新模式（更新会话进行中）') }
    if (Test-ScheduledTaskExists -TaskName $script:AutoRelockTaskName) { $issues.Add('更新超时守护任务仍在计划中') }
    return [pscustomobject]@{
        CheckedAt = (Get-Date).ToString('o')
        State = $state
        IssueCount = $issues.Count
        Issues = @($issues)
        Healthy = ($issues.Count -eq 0)
    }
}

function Normalize-AppDirectoryPath {
    param([string]$Path)
    if (-not $Path) { throw '路径为空。' }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    return $full
}

function ConvertTo-UpdateReminderTime {
    param([string]$Time)
    if ($Time -notmatch '^\s*(\d{1,2}):(\d{2})\s*$') { throw '提醒时间格式应为 HH:mm。' }
    $hour = [int]$Matches[1]
    $minute = [int]$Matches[2]
    if ($hour -lt 0 -or $hour -gt 23 -or $minute -lt 0 -or $minute -gt 59) { throw '提醒时间格式应为 HH:mm（00:00-23:59）。' }
    return ('{0:00}:{1:00}' -f $hour, $minute)
}

function Get-DefaultAppSettings {
    return [pscustomobject]@{
        Version = 1
        CloseToTray = $false
        ReminderDay = 1
        ReminderTime = '10:00'
        LogDir = $script:DataDir
    }
}

function Read-AppSettings {
    $settings = Get-DefaultAppSettings
    if (-not (Test-Path -LiteralPath $script:SettingsFile)) { return $settings }
    $raw = $null
    try {
        $raw = Get-Content -LiteralPath $script:SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        $bad = $script:SettingsFile + '.bad'
        try { Copy-Item -LiteralPath $script:SettingsFile -Destination $bad -Force } catch { }
        Write-AppLog ('读取设置失败，使用默认值；原文件备份到 ' + $bad + ': ' + $_.Exception.Message) 'WARN'
        return $settings
    }
    if ($raw) {
        if ($raw.PSObject.Properties['CloseToTray'] -and $raw.CloseToTray -is [bool]) { $settings.CloseToTray = [bool]$raw.CloseToTray }
        if ($raw.PSObject.Properties['ReminderDay']) {
            $day = 0
            if ([int]::TryParse([string]$raw.ReminderDay, [ref]$day) -and $day -ge 1 -and $day -le 28) { $settings.ReminderDay = $day }
        }
        if ($raw.PSObject.Properties['ReminderTime'] -and $raw.ReminderTime) {
            try { $settings.ReminderTime = ConvertTo-UpdateReminderTime -Time ([string]$raw.ReminderTime) } catch { }
        }
        if ($raw.PSObject.Properties['LogDir'] -and $raw.LogDir) {
            try { $settings.LogDir = Normalize-AppDirectoryPath -Path ([string]$raw.LogDir) } catch { }
        }
    }
    return $settings
}

function Save-AppSettings {
    param($Settings)
    $normalized = Get-DefaultAppSettings
    try {
        $existing = Read-AppSettings
        if ($existing -and $existing.LogDir) { $normalized.LogDir = $existing.LogDir }
    } catch { }
    if ($Settings) {
        if ($Settings.PSObject.Properties['CloseToTray']) { $normalized.CloseToTray = [bool]$Settings.CloseToTray }
        if ($Settings.PSObject.Properties['ReminderDay']) {
            $day = 0
            if (-not [int]::TryParse([string]$Settings.ReminderDay, [ref]$day) -or $day -lt 1 -or $day -gt 28) { throw '每月提醒日期必须在 1-28 之间。' }
            $normalized.ReminderDay = $day
        }
        if ($Settings.PSObject.Properties['ReminderTime']) { $normalized.ReminderTime = ConvertTo-UpdateReminderTime -Time ([string]$Settings.ReminderTime) }
        if ($Settings.PSObject.Properties['LogDir'] -and $Settings.LogDir) { $normalized.LogDir = Normalize-AppDirectoryPath -Path ([string]$Settings.LogDir) }
    }
    Initialize-AppData
    $json = $normalized | ConvertTo-Json -Depth 5
    $temp = $script:SettingsFile + '.tmp-' + [guid]::NewGuid().ToString('N')
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        [IO.File]::WriteAllText($temp, $json, $utf8)
        if (Test-Path -LiteralPath $script:SettingsFile) {
            [IO.File]::Replace($temp, $script:SettingsFile, $null)
        } else {
            [IO.File]::Move($temp, $script:SettingsFile)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    }
    return $normalized
}

function Move-UpdateLogFile {
    param([string]$FromDir, [string]$ToDir)
    $fromDirPath = Normalize-AppDirectoryPath -Path $FromDir
    $toDirPath = Normalize-AppDirectoryPath -Path $ToDir
    $from = Join-Path $fromDirPath 'update-lock.log'
    $to = Join-Path $toDirPath 'update-lock.log'
    if ($from.Equals($to, [System.StringComparison]::OrdinalIgnoreCase)) { return $to }
    if (-not (Test-Path -LiteralPath $toDirPath)) { New-Item -ItemType Directory -Force -Path $toDirPath | Out-Null }
    if (-not (Test-Path -LiteralPath $toDirPath -PathType Container)) { throw ('日志位置不是文件夹: ' + $toDirPath) }
    if (-not (Test-Path -LiteralPath $from -PathType Leaf)) { return $to }
    if (Test-Path -LiteralPath $to -PathType Leaf) {
        $sourceText = [IO.File]::ReadAllText($from, (New-Object System.Text.UTF8Encoding($false)))
        $targetText = [IO.File]::ReadAllText($to, (New-Object System.Text.UTF8Encoding($false)))
        if ($targetText.Length -gt 0 -and -not $targetText.EndsWith([Environment]::NewLine)) {
            $sourceText = [Environment]::NewLine + $sourceText
        }
        [IO.File]::AppendAllText($to, $sourceText, (New-Object System.Text.UTF8Encoding($false)))
        Remove-Item -LiteralPath $from -Force
    } else {
        Move-Item -LiteralPath $from -Destination $to -Force
    }
    return $to
}

function Set-UpdateLogDirectory {
    param([string]$NewDir)
    $target = Normalize-AppDirectoryPath -Path $NewDir
    if (-not (Test-Path -LiteralPath $target)) { New-Item -ItemType Directory -Force -Path $target | Out-Null }
    if (-not (Test-Path -LiteralPath $target -PathType Container)) { throw ('日志保存位置不是文件夹: ' + $target) }
    $current = Read-AppSettings
    $oldDir = $current.LogDir
    if (-not $oldDir) { $oldDir = $script:DataDir }
    $current.LogDir = $target
    # Save the setting first, then move the log. If the move fails,
    # restore the previous location so settings and log never stay out of sync.
    $saved = Save-AppSettings -Settings $current
    if ((-not $oldDir.Equals($target, [System.StringComparison]::OrdinalIgnoreCase))) {
        try {
            Move-UpdateLogFile -FromDir $oldDir -ToDir $target | Out-Null
        } catch {
            $moveError = $_.Exception.Message
            $rollbackNote = ''
            try {
                $rollback = Read-AppSettings
                $rollback.LogDir = $oldDir
                [void](Save-AppSettings -Settings $rollback)
            } catch {
                $rollbackNote = '；回滚设置失败: ' + $_.Exception.Message
            }
            throw ('移动日志失败: ' + $moveError + $rollbackNote)
        }
    }
    $script:LogDir = $saved.LogDir
    $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
    return $saved
}

function Clear-UpdateLogFile {
    param([string]$Path = $script:LogFile)
    if (Test-Path -LiteralPath $Path -PathType Leaf) { Remove-Item -LiteralPath $Path -Force }
}

function Get-UpdateLogSummary {
    param([string]$Path = $script:LogFile)
    $result = [pscustomobject]@{
        Path = $Path
        Exists = $false
        TotalBytes = [long]0
        Earliest = $null
        InfoBytes = [long]0
        WarnBytes = [long]0
        ErrorBytes = [long]0
        InfoCount = 0
        WarnCount = 0
        ErrorCount = 0
        Error = ''
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $result }
    try {
        $result.Exists = $true
        $result.TotalBytes = (Get-Item -LiteralPath $Path).Length
        $earliest = $null
        $enc = New-Object System.Text.UTF8Encoding($false)
        foreach ($line in [IO.File]::ReadLines($Path, [Text.Encoding]::UTF8)) {
            $lineBytes = [long]$enc.GetByteCount([string]$line) + 2
            if ([string]$line -match '\[ERROR\]') { $result.ErrorBytes += $lineBytes; $result.ErrorCount++ }
            elseif ([string]$line -match '\[WARN\]') { $result.WarnBytes += $lineBytes; $result.WarnCount++ }
            else { $result.InfoBytes += $lineBytes; $result.InfoCount++ }
            $m = [regex]::Match([string]$line, '^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\]')
            if ($m.Success) {
                try {
                    $dt = [datetime]::ParseExact($m.Groups[1].Value, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
                    if (-not $earliest -or $dt -lt $earliest) { $earliest = $dt }
                } catch { }
            }
        }
        $result.Earliest = $earliest
    } catch { $result.Error = [string]$_.Exception.Message }
    return $result
}

function Get-UpdateDesktopLauncherPath {
    param([ValidateSet('currentUser', 'public')][string]$Location)
    if ($Location -eq 'public') {
        $folder = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)
    } else {
        $folder = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    }
    if (-not $folder) { throw ('无法确定桌面文件夹: ' + $Location) }
    return (Join-Path $folder 'Windows更新开关.lnk')
}

function Test-UpdateDesktopLauncherOwned {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $wsh = New-Object -ComObject WScript.Shell
        $shortcut = $wsh.CreateShortcut($Path)
        $target = [string]$shortcut.TargetPath
        $arguments = [string]$shortcut.Arguments
        $guiCmd = Join-Path $script:AppRoot 'UpdateLock.GUI.cmd'
        $guiPs1 = Join-Path $script:AppRoot 'UpdateLock.GUI.ps1'
        if ($target -and ($target.Equals($guiCmd, [System.StringComparison]::OrdinalIgnoreCase) -or $target.Equals($guiPs1, [System.StringComparison]::OrdinalIgnoreCase))) { return $true }
        if ($arguments -and $arguments.IndexOf($guiPs1, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
        if ($arguments -and $arguments.IndexOf($guiCmd, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
        return $false
    } catch { return $false }
}

function Get-UpdateDesktopLauncherLocation {
    $current = Get-UpdateDesktopLauncherPath -Location 'currentUser'
    $public = Get-UpdateDesktopLauncherPath -Location 'public'
    if (Test-UpdateDesktopLauncherOwned -Path $current) { return 'currentUser' }
    if (Test-UpdateDesktopLauncherOwned -Path $public) { return 'public' }
    return 'none'
}

function Set-UpdateDesktopLauncher {
    param([ValidateSet('none', 'currentUser', 'public')][string]$Location)
    $current = Get-UpdateDesktopLauncherPath -Location 'currentUser'
    $public = Get-UpdateDesktopLauncherPath -Location 'public'
    $paths = @($current, $public)
    $targetPath = $current
    if ($Location -eq 'public') { $targetPath = $public }
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) {
            if (Test-UpdateDesktopLauncherOwned -Path $p) {
                Remove-Item -LiteralPath $p -Force -ErrorAction Stop
            } elseif ($Location -ne 'none' -and $p.Equals($targetPath, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw ('目标位置存在不是本程序创建的快捷方式: ' + $p)
            }
        }
    }
    if ($Location -eq 'none') {
        Write-AppLog '已移除桌面启动器。'
        return
    }
    $folder = Split-Path -Parent $targetPath
    if (-not (Test-Path -LiteralPath $folder)) { throw ('桌面目录不存在: ' + $folder) }
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($targetPath)
    $shortcut.TargetPath = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
    $shortcut.Arguments = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $script:AppRoot 'UpdateLock.GUI.ps1') + '"'
    $shortcut.WorkingDirectory = $script:AppRoot
    $sourceIcon = Join-Path $script:AppRoot 'assets\win-updatelock.ico'
    if (Test-Path -LiteralPath $sourceIcon) {
        Initialize-AppData
        $launcherIcon = Join-Path $script:DataDir 'win-updatelock.ico'
        Copy-Item -LiteralPath $sourceIcon -Destination $launcherIcon -Force -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $launcherIcon)) { throw '复制桌面启动器图标失败。' }
        $shortcut.IconLocation = ($launcherIcon + ',0')
    }
    $shortcut.Description = 'WinUpdateLock - 默认锁定 Windows 更新，想更新时点一下（图形界面）'
    $shortcut.Save()
    if (-not (Test-Path -LiteralPath $targetPath)) { throw '创建桌面启动器后未找到快捷方式文件。' }
    Write-AppLog ('已创建桌面启动器: ' + $targetPath)
}

function Test-UpdateStartupEnabled {
    return [bool](Test-ScheduledTaskExists -TaskName $script:StartupTaskName)
}

function Enable-UpdateStartup {
    $scriptFile = Join-Path $script:AppRoot 'UpdateLock.GUI.ps1'
    if (-not (Test-Path -LiteralPath $scriptFile)) { throw '找不到 UpdateLock.GUI.ps1。' }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $argLine = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $scriptFile + '" -Hidden'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argLine
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $script:StartupTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Write-AppLog '已开启登录 Windows 时启动到托盘。'
}

function Disable-UpdateStartup {
    $task = Get-ScheduledTask -TaskName $script:StartupTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $script:StartupTaskName -Confirm:$false -ErrorAction Stop
            Write-AppLog '已关闭登录 Windows 时启动。'
        } catch {
            throw ('关闭登录启动任务失败: ' + $_.Exception.Message)
        }
    }
}

function Test-UpdateReminderEnabled {
    return [bool](Test-ScheduledTaskExists -TaskName $script:ReminderTaskName)
}

function Enable-UpdateReminder {
    param([int]$DayOfMonth = 1, [string]$Time = '10:00')
    $scriptFile = Join-Path $script:AppRoot 'UpdateLock.Reminder.ps1'
    if (-not (Test-Path -LiteralPath $scriptFile)) { throw '找不到 UpdateLock.Reminder.ps1。' }
    if ($DayOfMonth -lt 1 -or $DayOfMonth -gt 28) { throw '每月提醒日期必须在 1-28 之间。' }
    $normalizedTime = ConvertTo-UpdateReminderTime -Time $Time
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $schArgs = @('/Create', '/TN', $script:ReminderTaskName, '/TR', 'cmd.exe /c exit', '/SC', 'MONTHLY', '/D', [string]$DayOfMonth, '/ST', $normalizedTime, '/RL', 'HIGHEST', '/RU', $user, '/IT', '/F')
    $out = & schtasks.exe @schArgs 2>&1
    if ($LASTEXITCODE -ne 0) { throw ('创建每月提醒计划任务失败: ' + ($out -join ' ')) }
    try {
        $argLine = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $scriptFile + '"'
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argLine
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
        Set-ScheduledTask -TaskName $script:ReminderTaskName -Action $action -Settings $settings -ErrorAction Stop | Out-Null
    } catch {
        try { Unregister-ScheduledTask -TaskName $script:ReminderTaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { }
        throw ('设置每月提醒计划任务失败: ' + $_.Exception.Message)
    }
    Write-AppLog ('已开启每月更新提醒（每月 ' + $DayOfMonth + ' 日 ' + $normalizedTime + '）。')
}

function Disable-UpdateReminder {
    $task = Get-ScheduledTask -TaskName $script:ReminderTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $script:ReminderTaskName -Confirm:$false -ErrorAction Stop
            Write-AppLog '已关闭每月更新提醒。'
        } catch {
            throw ('关闭每月提醒计划任务失败: ' + $_.Exception.Message)
        }
    }
}

function Read-Backup {
    if (-not (Test-Path -LiteralPath $script:BackupFile)) { return $null }
    try {
        return (Get-Content -LiteralPath $script:BackupFile -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        Write-AppLog ("读取备份失败: " + $_.Exception.Message) 'WARN'
        return $null
    }
}

function Test-BackupIntegrity {
    param($Backup)
    if (-not $Backup) { return $false }
    foreach ($name in @('Services', 'Acl', 'Policies', 'Tasks')) {
        if (-not $Backup.PSObject.Properties[$name]) { return $false }
    }
    if (-not $Backup.Services -or -not $Backup.Acl -or -not $Backup.Policies) { return $false }
    if ($null -eq $Backup.Tasks) { return $false }
    foreach ($n in $script:ServiceNames) {
        if (-not $Backup.Services.PSObject.Properties[$n]) { return $false }
        if (-not $Backup.Acl.PSObject.Properties[$n]) { return $false }
        $svc = $Backup.Services.PSObject.Properties[$n].Value
        if (-not $svc) { return $false }
        if (-not $svc.PSObject.Properties['Start'] -or -not $svc.PSObject.Properties['Running']) { return $false }
    }
    if (-not $Backup.Policies.PSObject.Properties['Root'] -or -not $Backup.Policies.PSObject.Properties['Au']) { return $false }
    if (-not $Backup.Policies.Root -or -not $Backup.Policies.Au) { return $false }
    foreach ($n in $script:PolicyRootNames) {
        if (-not $Backup.Policies.Root.PSObject.Properties[$n]) { return $false }
    }
    foreach ($n in $script:PolicyAuNames) {
        if (-not $Backup.Policies.Au.PSObject.Properties[$n]) { return $false }
    }
    return $true
}

function Save-Backup {
    param($Snapshot)
    Initialize-AppData
    $json = $Snapshot | ConvertTo-Json -Depth 8
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $temp = $script:BackupFile + '.tmp-' + [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($temp, $json, $utf8)
        if (Test-Path -LiteralPath $script:BackupFile) {
            [IO.File]::Replace($temp, $script:BackupFile, $null)
        } else {
            [IO.File]::Move($temp, $script:BackupFile)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    }
}

function Write-Get-Status {
    $state = Get-OverallState
    $stateText = switch ($state) {
        'Locked' { '已锁定（Windows 更新已停用）' }
        'Unlocked' { '未锁定（Windows 更新正常功能）' }
        default { '混合状态（部分锁定，建议重新执行上锁）' }
    }
    Write-AppLog ("当前状态: " + $stateText)
    foreach ($n in $script:ServiceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        $regStart = Get-ServiceStartNumber -Name $n
        $aclLocked = Test-ServiceKeyAclLocked -Name $n
        Write-Host ("  " + $n + ": Status=" + $svc.Status + " StartType=" + $svc.StartType + " RegStart=" + $regStart + " AclLocked=" + $aclLocked)
    }
    $tasks = Get-TaskSnapshot
    $disabled = @($tasks | Where-Object { $_.State -eq 'Disabled' }).Count
    $enabled = @($tasks | Where-Object { $_.State -ne 'Disabled' }).Count
    Write-Host ("  更新计划任务: 共 " + $tasks.Count + " 项，可用/就绪=" + $enabled + "，禁用=" + $disabled)
    $polRoot = Get-ItemProperty -Path $script:PolicyRoot -ErrorAction SilentlyContinue
    $polAu = Get-ItemProperty -Path $script:PolicyAu -ErrorAction SilentlyContinue
    Write-Host ("  策略: DisableWindowsUpdateAccess=" + $polRoot.DisableWindowsUpdateAccess + " SetDisableUXWUAccess=" + $polRoot.SetDisableUXWUAccess + " NoAutoUpdate=" + $polAu.NoAutoUpdate)
    if (Test-UpdateModeActive) { Write-Host '  更新模式: 是（自动更新任务/策略保持关闭，更新结束后保留原备份）' }
    $backup = Read-Backup
    if ($backup) {
        Write-Host ("  备份: 存在（" + $backup.CreatedAt + "，服务启动值/任务状态/策略/DACL 已记录）")
    } else {
        Write-Host '  备份: 不存在（解锁时将使用 Windows 默认值）'
    }
    Write-Host ("  日志: " + $script:LogFile)
}

function Register-UpdateWatchdog {
    param([int]$Minutes = $script:UpdateWatchdogMinutes)
    if ($Minutes -lt 1) { $Minutes = 1 }
    $cli = Join-Path $PSScriptRoot 'UpdateLock.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $cli + '" -Action autolock -NoPause'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argLine -WorkingDirectory $PSScriptRoot
    $trigger = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes($Minutes))
    $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    Register-ScheduledTask -TaskName $script:AutoRelockTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Write-AppLog ('更新超时守护已设置: ' + $Minutes + ' 分钟后自动上锁。')
}

function Remove-UpdateWatchdog {
    $task = Get-ScheduledTask -TaskName $script:AutoRelockTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $script:AutoRelockTaskName -Confirm:$false -ErrorAction Stop
            Write-AppLog '已取消更新超时守护。'
        } catch {
            Write-AppLog ('取消更新超时守护失败: ' + $_.Exception.Message) 'WARN'
        }
    }
}

function Get-AppReleaseNotes {
    param([string]$Tag)
    $version = $Tag -replace '^v', ''
    $url = 'https://raw.githubusercontent.com/' + $script:AppRepositorySlug + '/' + $Tag + '/CHANGELOG.md'
    try {
        $response = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
        $raw = [string]$response.Content
    } catch {
        throw ('无法读取 CHANGELOG.md: ' + $_.Exception.Message)
    }
    $lines = $raw -split "\r?\n"
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match ('^##\s+v?' + [regex]::Escape($version) + '(\s|$)')) { $start = $i; break }
    }
    if ($start -lt 0) { throw ('CHANGELOG.md 中没有 v' + $version + ' 的更新内容。') }
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^##\s+') { break }
        if ($line -match '^###\s+(.+)$') { $out.Add('【' + $Matches[1].Trim() + '】'); continue }
        if ($line -match '^####\s+(.+)$') { $out.Add('【' + $Matches[1].Trim() + '】'); continue }
        if ($line -match '^(\s*)-\s+(.+)$') { $out.Add($Matches[1] + '• ' + $Matches[2]); continue }
        $out.Add($line)
    }
    $result = ($out -join [Environment]::NewLine).Trim()
    if (-not $result) { throw ('CHANGELOG.md 中的 v' + $version + ' 更新内容为空。') }
    return $result
}

function Get-AppUpdateInfo {
    $tagsUrl = 'https://api.github.com/repos/' + $script:AppRepositorySlug + '/tags?per_page=100'
    $headers = @{ 'User-Agent' = ('WinUpdateLock/' + $script:Version) }
    try {
        $response = Invoke-WebRequest -Uri $tagsUrl -Headers $headers -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
        $parsedTags = $response.Content | ConvertFrom-Json
        $tags = @($parsedTags)
    } catch {
        throw ('无法连接 GitHub 检查更新: ' + $_.Exception.Message)
    }
    $best = $null
    foreach ($tag in $tags) {
        $name = [string]$tag.name
        if ($name -match '^v?(\d+(?:\.\d+){1,2})$') {
            $versionText = $Matches[1]
            $ver = $null
            try { $ver = [version]$versionText } catch { continue }
            if (-not $best -or $ver -gt $best.Version) {
                $best = [pscustomobject]@{ Version = $ver; VersionString = $versionText; Tag = $name }
            }
        }
    }
    if (-not $best) { throw '无法从 GitHub 标签中确定最新版本。' }
    $current = [version]$script:Version
    $notes = ''
    $notesError = ''
    if ($best.Version -gt $current) {
        try { $notes = Get-AppReleaseNotes -Tag $best.Tag } catch { $notesError = [string]$_.Exception.Message }
    }
    return [pscustomobject]@{
        CurrentVersion = $script:Version
        LatestVersion = $best.VersionString
        LatestTag = $best.Tag
        UpdateAvailable = ($best.Version -gt $current)
        Repository = $script:AppRepositorySlug
        RepositoryUrl = $script:AppRepositoryUrl
        Notes = $notes
        NotesError = $notesError
    }
}

function Invoke-AppUpdate {
    param([switch]$CheckOnly)
    $info = Get-AppUpdateInfo
    if ($CheckOnly) { return $info }
    if (-not $info.UpdateAvailable) {
        return [pscustomobject]@{
            Installed = $false
            CurrentVersion = $info.CurrentVersion
            NewVersion = $info.LatestVersion
            LatestTag = $info.LatestTag
            BackupDir = ''
            Message = ('当前已是最新版本 ' + $info.CurrentVersion)
        }
    }
    if (Test-UpdateModeActive) {
        throw '当前正在 Windows 更新会话中，请先完成或取消更新，再安装软件更新。'
    }
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('WinUpdateLockUpdate-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
    try {
        $zipPath = Join-Path $tempRoot 'release.zip'
        $extractDir = Join-Path $tempRoot 'extract'
        $zipUrl = 'https://github.com/' + $info.Repository + '/archive/refs/tags/' + $info.LatestTag + '.zip'
        Write-AppLog ('开始下载软件更新 ' + $info.LatestTag + '...')
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 180 -ErrorAction Stop
        Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force -ErrorAction Stop
        $candidate = Get-ChildItem -LiteralPath $extractDir -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'UpdateLock.Core.ps1') } | Select-Object -First 1
        if (-not $candidate) { throw '下载包中没有找到 UpdateLock.Core.ps1。' }
        $newRoot = $candidate.FullName
        foreach ($required in @('UpdateLock.Core.ps1', 'UpdateLock.GUI.ps1', 'UpdateLock.ps1', 'SystemTaskAction.ps1', 'UpdateLock.cmd', 'UpdateLock.GUI.cmd')) {
            if (-not (Test-Path -LiteralPath (Join-Path $newRoot $required))) {
                throw ('下载包缺少必需文件: ' + $required)
            }
        }
        $remoteCoreText = Get-Content -LiteralPath (Join-Path $newRoot 'UpdateLock.Core.ps1') -Raw -Encoding UTF8
        if ($remoteCoreText -notmatch "Version\s*=\s*'([0-9]+\.[0-9]+\.[0-9]+)'") {
            throw '无法读取下载包的版本号。'
        }
        $newVersionText = $Matches[1]
        if ([version]$newVersionText -ne [version]$info.LatestVersion) {
            throw ('下载包版本 ' + $newVersionText + ' 与标签 ' + $info.LatestVersion + ' 不一致。')
        }
        foreach ($ps1 in Get-ChildItem -LiteralPath $newRoot -Filter '*.ps1' -File -Recurse) {
            $tokens = $null
            $errors = $null
            [System.Management.Automation.Language.Parser]::ParseFile($ps1.FullName, [ref]$tokens, [ref]$errors) | Out-Null
            if ($errors -and $errors.Count -gt 0) {
                throw ('下载的 ' + $ps1.Name + ' 无法通过语法检查。')
            }
        }
        $backupDir = Join-Path $script:DataDir ('app-backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $script:Version)
        New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
        foreach ($item in Get-ChildItem -LiteralPath $script:AppRoot -Force) {
            if ($item.Name -eq '.git') { continue }
            Copy-Item -LiteralPath $item.FullName -Destination $backupDir -Recurse -Force
        }
        Write-AppLog ('已备份当前程序文件到 ' + $backupDir)
        try {
            foreach ($item in Get-ChildItem -LiteralPath $newRoot -Force) {
                Copy-Item -LiteralPath $item.FullName -Destination $script:AppRoot -Recurse -Force
            }
        } catch {
            Write-AppLog ('更新文件时出错，尝试回滚: ' + $_.Exception.Message) 'ERROR'
            foreach ($item in Get-ChildItem -LiteralPath $backupDir -Force) {
                Copy-Item -LiteralPath $item.FullName -Destination $script:AppRoot -Recurse -Force
            }
            throw
        }
        Write-AppLog ('软件更新已安装: ' + $info.LatestVersion + '（需要重新打开程序）')
        return [pscustomobject]@{
            Installed = $true
            CurrentVersion = $info.CurrentVersion
            NewVersion = $info.LatestVersion
            LatestTag = $info.LatestTag
            BackupDir = $backupDir
            Message = ('已更新到 ' + $info.LatestVersion)
        }
    } finally {
        try { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
}

function Test-UpdateModeActive {
    return (Test-Path -LiteralPath $script:UpdateModeMarker)
}

function Set-UpdateModeActive {
    Initialize-AppData
    [ordered]@{ StartedAt = (Get-Date).ToString('o'); ProcessId = $PID } | ConvertTo-Json | Set-Content -LiteralPath $script:UpdateModeMarker -Encoding UTF8
}

function Clear-UpdateModeMarker {
    Remove-Item -LiteralPath $script:UpdateModeMarker -Force -ErrorAction SilentlyContinue
}

function Set-UpdateModePolicy {
    foreach ($keyPath in @($script:PolicyRoot, $script:PolicyAu)) {
        if (-not (Test-Path -LiteralPath $keyPath)) { New-Item -Path $keyPath -Force | Out-Null }
    }
    foreach ($n in $script:PolicyRootNames) {
        Remove-ItemProperty -Path $script:PolicyRoot -Name $n -ErrorAction SilentlyContinue
    }
    New-ItemProperty -Path $script:PolicyAu -Name 'NoAutoUpdate' -Value 1 -PropertyType DWord -Force | Out-Null
}

function Enter-UpdateMode {
    Initialize-AppData
    $state = Get-OverallState
    $alreadyInMode = Test-UpdateModeActive
    Write-AppLog '进入更新模式（自动更新任务/策略保持关闭）...'

    if (-not $alreadyInMode -and $state -eq 'Unlocked') {
        $baseline = [ordered]@{
            Version = 1
            CreatedAt = (Get-Date).ToString('o')
            Computer = $env:COMPUTERNAME
            Services = [ordered]@{}
            Acl = [ordered]@{}
            Tasks = @()
            Policies = (Get-PolicySnapshot)
        }
        foreach ($n in $script:ServiceNames) {
            $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
            $start = Get-ServiceStartNumber -Name $n
            if ($null -eq $start) { $start = $script:DefaultServiceStarts[$n] }
            $baseline.Services[$n] = [ordered]@{ Start = [int]$start; Running = [bool]($svc -and $svc.Status -eq 'Running') }
            $baseline.Acl[$n] = Get-ServiceKeyDaclSddl -Name $n
        }
        $baseline.Tasks = Get-TaskSnapshot
        Save-Backup -Snapshot $baseline
        Write-AppLog '已保存更新前的正常状态备份。'
    }

    if (-not $alreadyInMode) { Set-UpdateModeActive }

    Set-UpdateModePolicy

    if ($state -ne 'Unlocked') {
        $backup = Read-Backup
        foreach ($n in $script:ServiceNames) {
            $sddl = $null
            if ($backup -and $backup.Acl) {
                $p = $backup.Acl.PSObject.Properties[$n]
                if ($p) { $sddl = [string]$p.Value }
            }
            try { Restore-ServiceKeyAcl -Name $n -Sddl $sddl }
            catch { Write-AppLog ("更新模式恢复 " + $n + " 的 ACL 失败: " + $_.Exception.Message) 'ERROR' }
        }
        foreach ($n in $script:ServiceNames) {
            $start = $script:DefaultServiceStarts[$n]
            if ($backup -and $backup.Services) {
                $p = $backup.Services.PSObject.Properties[$n]
                if ($p) { $start = [int]$p.Value.Start }
            }
            Set-ServiceStartNumber -Name $n -Start $start
        }
    }

    Clear-PauseSettings
    foreach ($n in @('UsoSvc', 'wuauserv')) {
        try { Start-Service -Name $n -ErrorAction Stop }
        catch { Write-AppLog ("更新模式启动服务 " + $n + " 失败: " + $_.Exception.Message) 'WARN' }
    }

    # Disable after starting the update services: Windows may re-enable a couple of update tasks when they start.
    $tasks = Get-TaskSnapshot
    $enabledTasks = @($tasks | Where-Object { $_.State -ne 'Disabled' })
    if ($enabledTasks.Count -gt 0) {
        $requests = @($tasks | ForEach-Object { [ordered]@{ TaskPath = [string]$_.TaskPath; TaskName = [string]$_.TaskName; State = 'Disabled' } })
        try {
            $result = Invoke-SystemTaskAction -TaskStates $requests
            if ($result -and -not $result.Success) { Write-AppLog '更新模式：部分更新任务禁用失败。' 'WARN' }
        } catch { Write-AppLog ("更新模式禁用更新任务失败: " + $_.Exception.Message) 'ERROR' }
    }

    Write-AppLog '更新模式已开启：Windows 更新可手动查询/安装，自动更新保持关闭。'
}

function Invoke-Lock {
    Initialize-AppData
    $state = Get-OverallState
    if ($state -eq 'Locked') {
        $currentBackup = Read-Backup
        if (-not $currentBackup -or -not (Test-BackupIntegrity -Backup $currentBackup)) {
            Write-AppLog 'Windows 更新已经处于锁定状态，但 backup.json 缺失、损坏或不完整。请先使用“永久解锁”恢复系统默认，再重新锁定以建立可信备份。' 'WARN'
        } else {
            Write-AppLog 'Windows 更新已经处于锁定状态。'
        }
        Remove-UpdateWatchdog
        Clear-UpdateModeMarker
        Write-Get-Status
        return
    }
    Write-AppLog '开始锁定 Windows 更新...'
    $backupPathExists = Test-Path -LiteralPath $script:BackupFile
    $backupValid = $false
    if ($backupPathExists) {
        $existingBackup = Read-Backup
        $backupValid = Test-BackupIntegrity -Backup $existingBackup
    }
    $createNewBackup = $false
    if (Test-UpdateModeActive) {
        Write-AppLog '从更新模式重新锁定：保留进入更新模式前的备份。'
        if (-not $backupValid) { Write-AppLog '现有备份缺失或不可用；不会用更新模式中的状态覆盖它，请稍后运行锁状态自检。' 'WARN' }
    } elseif ($state -eq 'Unlocked') {
        $createNewBackup = $true
    } elseif ($state -eq 'Mixed') {
        if ($backupValid) {
            Write-AppLog '从部分锁定状态重新锁定：保留现有备份，避免覆盖最初保存的系统状态。'
        } elseif ($backupPathExists) {
            Write-AppLog '从部分锁定状态重新锁定：现有备份无法读取或不完整，已保留原文件以等待修复。' 'WARN'
        } else {
            Write-AppLog '当前是部分锁定状态且没有可用备份；不会把半锁定状态保存为基线。请先永久解锁再重新锁定，以建立新的备份。' 'WARN'
        }
    }
    if ($createNewBackup) {
        $snapshot = [ordered]@{
            Version = 1
            CreatedAt = (Get-Date).ToString('o')
            Computer = $env:COMPUTERNAME
            Services = [ordered]@{}
            Acl = [ordered]@{}
            Tasks = @()
            Policies = (Get-PolicySnapshot)
        }
        foreach ($n in $script:ServiceNames) {
            $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
            $start = Get-ServiceStartNumber -Name $n
            if ($null -eq $start) { $start = $script:DefaultServiceStarts[$n] }
            $snapshot.Services[$n] = [ordered]@{ Start = [int]$start; Running = [bool]($svc -and $svc.Status -eq 'Running') }
            $snapshot.Acl[$n] = Get-ServiceKeyDaclSddl -Name $n
        }
        $snapshot.Tasks = Get-TaskSnapshot
        Save-Backup -Snapshot $snapshot
        Write-AppLog ("已备份当前状态到 " + $script:BackupFile)
    }
    foreach ($n in $script:ServiceNames) {
        try {
            $svc = Get-Service -Name $n -ErrorAction Stop
            if ($svc.Status -ne 'Stopped') { Stop-Service -Name $n -Force -ErrorAction Stop }
        } catch { Write-AppLog ("停止服务 " + $n + " 失败: " + $_.Exception.Message) 'WARN' }
    }
    foreach ($n in $script:ServiceNames) {
        Set-ServiceStartNumber -Name $n -Start 4
    }
    Set-PolicyLock
    foreach ($n in $script:ServiceNames) {
        try { Set-ServiceKeyLockedAcl -Name $n }
        catch { Write-AppLog ("锁定 " + $n + " 的 ACL 失败: " + $_.Exception.Message) 'ERROR' }
    }
    $allTasks = Get-TaskSnapshot
    if ($allTasks.Count -gt 0) {
        $requests = @($allTasks | ForEach-Object { [ordered]@{ TaskPath = $_.TaskPath; TaskName = $_.TaskName; State = 'Disabled' } })
        try {
            $result = Invoke-SystemTaskAction -TaskStates $requests
            if ($result -and -not $result.Success) {
                Write-AppLog '部分更新任务禁用失败，详见上方警告。' 'WARN'
            }
        } catch { Write-AppLog ("禁用更新任务失败: " + $_.Exception.Message) 'ERROR' }
    }
    foreach ($n in $script:ServiceNames) {
        try { Stop-Service -Name $n -Force -ErrorAction SilentlyContinue } catch { }
    }
    Write-AppLog '锁定完成。' 'OK'
    Remove-UpdateWatchdog
    Clear-UpdateModeMarker
    Write-Get-Status
}

function Invoke-Unlock {
    Initialize-AppData
    Write-AppLog '开始解锁 Windows 更新...'
    $backup = Read-Backup
    if (-not $backup) {
        Write-AppLog '没有找到备份，将按 Windows 默认值恢复。' 'WARN'
    }
    foreach ($n in $script:ServiceNames) {
        $sddl = $null
        if ($backup -and $backup.Acl) {
            $p = $backup.Acl.PSObject.Properties[$n]
            if ($p) { $sddl = [string]$p.Value }
        }
        try { Restore-ServiceKeyAcl -Name $n -Sddl $sddl }
        catch { Write-AppLog ("恢复 " + $n + " 的 ACL 失败: " + $_.Exception.Message) 'ERROR' }
    }
    foreach ($n in $script:ServiceNames) {
        $start = $script:DefaultServiceStarts[$n]
        if ($backup -and $backup.Services) {
            $p = $backup.Services.PSObject.Properties[$n]
            if ($p) { $start = [int]$p.Value.Start }
        }
        Set-ServiceStartNumber -Name $n -Start $start
    }
    if ($backup -and $backup.Policies) {
        Restore-PolicySnapshot -Snapshot $backup.Policies
    } else {
        Restore-PolicySnapshot -Snapshot $null
    }
    Clear-PauseSettings
    if ($backup -and $backup.Tasks) {
        $requests = @($backup.Tasks | ForEach-Object { [ordered]@{ TaskPath = [string]$_.TaskPath; TaskName = [string]$_.TaskName; State = [string]$_.State } })
        if ($requests.Count -gt 0) {
            try { [void](Invoke-SystemTaskAction -TaskStates $requests) }
            catch { Write-AppLog ("恢复更新任务失败: " + $_.Exception.Message) 'ERROR' }
        }
    } else {
        $current = Get-TaskSnapshot
        $requests = @($current | ForEach-Object { [ordered]@{ TaskPath = $_.TaskPath; TaskName = $_.TaskName; State = 'Ready' } })
        if ($requests.Count -gt 0) {
            try { [void](Invoke-SystemTaskAction -TaskStates $requests) }
            catch { Write-AppLog ("恢复更新任务失败: " + $_.Exception.Message) 'ERROR' }
        }
    }
    foreach ($n in $script:ServiceNames) {
        $running = $false
        if ($backup -and $backup.Services) {
            $p = $backup.Services.PSObject.Properties[$n]
            if ($p) { $running = [bool]$p.Value.Running }
        }
        if ($n -ne 'WaaSMedicSvc' -and $running) {
            try { Start-Service -Name $n -ErrorAction Stop }
            catch { Write-AppLog ("启动服务 " + $n + " 失败: " + $_.Exception.Message) 'WARN' }
        }
    }
    if (-not $backup) {
        foreach ($n in @('UsoSvc', 'wuauserv')) {
            try { Start-Service -Name $n -ErrorAction Stop }
            catch { Write-AppLog ("启动服务 " + $n + " 失败: " + $_.Exception.Message) 'WARN' }
        }
    }
    Remove-UpdateWatchdog
    Clear-UpdateModeMarker
    Write-AppLog '解锁完成，Windows 更新已恢复正常。' 'OK'
    Write-Get-Status
}

function Get-UpdateResultText {
    param($Code)
    switch ([int]$Code) {
        0 { return '未开始' }
        1 { return '进行中' }
        2 { return '成功' }
        3 { return '部分成功（有错误）' }
        4 { return '失败' }
        5 { return '已中止' }
        default { return ('代码 ' + $Code) }
    }
}

function Invoke-UpdateFlow {
    param([switch]$DryRunMode, [switch]$IncludeFeature)
    Write-AppLog '进入“我要更新”流程...'
    try {
        Register-UpdateWatchdog -Minutes $script:UpdateWatchdogMinutes
        Enter-UpdateMode
        Clear-PauseSettings
        try { Start-Service -Name 'wuauserv' -ErrorAction Stop } catch { Write-AppLog ("启动 wuauserv 失败: " + $_.Exception.Message) 'WARN' }

        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        Write-Host '正在向 Windows 更新查询可用更新...'
        $searchResult = $searcher.Search('IsInstalled=0 and IsHidden=0')
        $items = @()
        $hiddenFeatures = 0
        foreach ($u in $searchResult.Updates) {
            $title = [string]$u.Title
            $type = 0
            try { $type = [int]$u.Type } catch { }
            $isFeature = (($type -eq 1) -and ($title -match '^Windows\s+\d+,\s*version'))
            if ($isFeature -and -not $IncludeFeature) { $hiddenFeatures++; continue }
            $driverClass = ''
            try { $driverClass = [string]$u.DriverClass } catch { }
            $kb = ''
            try { $kb = ($u.KBArticleIDs -join ',') } catch { }
            $sizeMb = 0
            try { $sizeMb = [math]::Round($u.MaxDownloadSize / 1MB, 1) } catch { }
            $items += [pscustomobject]@{
                Update = $u
                Title = $title
                Type = $type
                DriverClass = $driverClass
                KB = $kb
                SizeMB = $sizeMb
            }
        }
        if ($hiddenFeatures -gt 0) {
            Write-Host ("已隐藏 " + $hiddenFeatures + " 个功能更新/大版本升级（用 -IncludeFeatureUpdates 可显示）。")
        }
        if ($items.Count -eq 0) {
            Write-AppLog '没有可用更新。'
            return
        }
        Write-Host ''
        Write-Host '可用更新:'
        for ($i = 0; $i -lt $items.Count; $i++) {
            $it = $items[$i]
            $kind = '软件'
            if ($it.Type -eq 2) {
                $kind = '驱动'
                if ($it.DriverClass) { $kind = $kind + '/' + $it.DriverClass }
            }
            $kbText = ''
            if ($it.KB) { $kbText = ' KB=' + $it.KB }
            Write-Host ("  [" + ($i + 1) + "] " + $it.Title + " | " + $kind + $kbText + " | " + $it.SizeMB + " MB")
        }
        Write-Host ''
        if ($DryRunMode) {
            Write-AppLog 'DryRun：只列出更新，不下载不安装。'
            return
        }
        $indices = $null
        while ($true) {
            $answer = Read-Host '输入要安装的编号（如 1,3）; a=全部; q/回车=取消'
            if ([string]::IsNullOrWhiteSpace($answer) -or $answer.Trim().ToLower() -eq 'q') {
                Write-AppLog '用户取消了本次更新。'
                return
            }
            if ($answer.Trim().ToLower() -eq 'a') {
                $indices = @(0..($items.Count - 1))
                break
            }
            $parts = $answer -split '[,，\s]+' | Where-Object { $_ -ne '' }
            $tmp = @()
            $ok = $true
            foreach ($p in $parts) {
                if ($p -match '^\d+$') {
                    $num = [int]$p
                    if ($num -ge 1 -and $num -le $items.Count) { $tmp += ($num - 1) } else { $ok = $false }
                } else { $ok = $false }
            }
            if ($ok -and $tmp.Count -gt 0) {
                $indices = @($tmp | Sort-Object -Unique)
                break
            }
            Write-Host '输入无效，请重试。'
        }
        if ((Get-OverallState) -ne 'Unlocked') {
            Write-AppLog '更新会话已超时并重新上锁，请重新运行更新流程。' 'WARN'
            return
        }
        Register-UpdateWatchdog -Minutes $script:UpdateInstallWatchdogMinutes
        Enter-UpdateMode
        $collection = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($idx in $indices) {
            $u = $items[$idx].Update
            try { $u.AcceptEula() } catch { }
            [void]$collection.Add($u)
        }
        Write-AppLog ("开始下载 " + $collection.Count + " 个更新（Windows 更新仍处于解锁状态）...")
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $collection
        $downloadResult = $downloader.Download()
        Write-AppLog ("下载结果: " + (Get-UpdateResultText $downloadResult.ResultCode) + " (代码 " + $downloadResult.ResultCode + ")")
        if ([int]$downloadResult.ResultCode -notin 2, 3) {
            Write-AppLog '下载没有成功，本次不安装。' 'ERROR'
            return
        }
        Write-AppLog '开始安装...'
        $installer = $session.CreateUpdateInstaller()
        $installer.Updates = $collection
        $installResult = $installer.Install()
        Write-AppLog ("安装结果: " + (Get-UpdateResultText $installResult.ResultCode) + " (代码 " + $installResult.ResultCode + ")，需要重启: " + $installResult.RebootRequired)
        for ($i = 0; $i -lt $collection.Count; $i++) {
            $ur = $installResult.GetUpdateResult($i)
            Write-Host ("  " + $collection.Item($i).Title + " -> " + (Get-UpdateResultText $ur.ResultCode) + "，需要重启=" + $ur.RebootRequired)
        }
        if ($installResult.RebootRequired) {
            Write-Host '系统需要重启才能完成安装；本工具会先重新上锁，重启后已暂存的更新会继续完成。'
        }
    } catch {
        Write-AppLog ("更新流程出错: " + $_.Exception.Message) 'ERROR'
    } finally {
        if ((Get-OverallState) -ne 'Locked') {
            Write-AppLog '更新流程结束，正在重新上锁...'
            Invoke-Lock
        }
        Remove-UpdateWatchdog
    }
}

function Show-Help {
    Write-Host ('WinUpdateLock v' + $script:Version)
    Write-Host '默认永久锁定 Windows 更新；想更新时用“我要更新”，更新完自动再锁。'
    Write-Host ''
    Write-Host '用法:'
    Write-Host '  UpdateLock.GUI.cmd             打开图形界面（推荐）'
    Write-Host '  UpdateLock.cmd                 打开命令行菜单'
    Write-Host '  UpdateLock.ps1 -Action lock    上锁（自动备份原状态）'
    Write-Host '  UpdateLock.ps1 -Action unlock  永久解锁，恢复系统的正常更新'
    Write-Host '  UpdateLock.ps1 -Action update  临时解锁 -> 选择更新 -> 安装 -> 自动上锁'
    Write-Host '  UpdateLock.ps1 -Action status  查看状态'
    Write-Host '  UpdateLock.ps1 -Action selfcheck   自检 Windows 更新锁状态'
    Write-Host '  UpdateLock.ps1 -Action checkupdate  检查 WinUpdateLock 自身更新'
    Write-Host '  UpdateLock.ps1 -Action updateapp    下载并安装 WinUpdateLock 自身更新'
    Write-Host ''
    Write-Host '更新流程参数:'
    Write-Host '  -DryRun                 只列出更新，不下载不安装'
    Write-Host '  -IncludeFeatureUpdates  显示 Windows 大版本升级（默认隐藏）'
    Write-Host '  -NoPause                执行完不按回车等待'
    Write-Host ''
    Write-Host '更新超时保护: 选择阶段 30 分钟 / 安装阶段 120 分钟，到期自动重新上锁。'
    Write-Host '更新模式期间自动更新任务/策略保持关闭，只下载/安装你明确选择的更新。'
    Write-Host 'GUI 快捷键: F5 刷新, F1 帮助, Ctrl+E 我要更新, Ctrl+L 锁定, Ctrl+U 永久解锁, Ctrl+Shift+U 检查软件更新。'
    Write-Host ''
    Write-Host '文件必须放在一起: UpdateLock.ps1, UpdateLock.Core.ps1, UpdateLock.GUI.ps1, UpdateLock.GUI.cmd, SystemTaskAction.ps1, UpdateLock.Reminder.ps1, UpdateLock.cmd, Uninstall.ps1, Uninstall.cmd, assets\win-updatelock.ico'
    Write-Host ('备份和日志在: ' + $script:DataDir)
    Write-Host '注意: 长期不安装安全更新有安全风险；Windows 大版本升级后建议重新检查状态。'
}

function Show-Menu {
    while ($true) {
        Write-Host ''
        Write-Host ('========== WinUpdateLock v' + $script:Version + ' ==========')
        Write-Host ('当前状态: ' + (Get-OverallState))
        Write-Host '  1) 锁定 Windows 更新（默认）'
        Write-Host '  2) 我要更新...（解锁 -> 选择更新 -> 安装后自动再锁）'
        Write-Host '  3) 永久解锁（恢复系统默认更新）'
        Write-Host '  4) 查看状态'
        Write-Host '  5) 帮助'
        Write-Host '  0) 退出'
        $choice = Read-Host '请输入 0-5'
        switch ($choice) {
            '1' { Invoke-Lock }
            '2' { Invoke-UpdateFlow -DryRunMode:$DryRun -IncludeFeature:$IncludeFeatureUpdates }
            '3' {
                $confirm = Read-Host '确认永久解锁？系统将恢复自动更新。输入 y 确认'
                if ($confirm -match '^(y|yes)$') { Invoke-Unlock } else { Write-Host '已取消。' }
            }
            '4' { Write-Get-Status }
            '5' { Show-Help }
            '0' { return }
            default { Write-Host '无效输入。' }
        }
        if ($choice -ne '0') { Read-Host '按回车继续' | Out-Null }
    }
}


function Test-UpdateIsSecurity {
    param([string[]]$Categories, [string]$MsrcSeverity, [bool]$IsFeature)
    if ($IsFeature) { return $false }
    $sev = ([string]$MsrcSeverity).Trim()
    if ($sev -and ($sev -notmatch '^(None|Unspecified|Unknown|无|未知)$')) { return $true }
    foreach ($c in @($Categories)) {
        if ([string]$c -match 'Security|Critical|Definition|安全|关键|定义') { return $true }
    }
    return $false
}

function Test-UpdateAutoRestartNeeded {
    param($InstallResult, [bool]$Requested, [string]$LockState)
    if (-not $Requested) { return $false }
    if (-not $InstallResult) { return $false }
    if ($InstallResult.Error) { return $false }
    $installCode = -1
    try { $installCode = [int]$InstallResult.InstallCode } catch { }
    if ($installCode -ne 2) { return $false }
    $reboot = $false
    try { $reboot = [bool]$InstallResult.RebootRequired } catch { }
    if (-not $reboot) { return $false }
    if ($LockState -ne 'Locked') { return $false }
    return $true
}

function Get-UpdateAutoRestartArguments {
    return @('/r', '/t', '60', '/c', 'WinUpdateLock: Windows 更新需要重启，60 秒后自动重启。可用 shutdown /a 取消。')
}

function Get-PendingUpdateInfo {
    param([switch]$IncludeFeatureUpdates)
    $session = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $searchResult = $searcher.Search('IsInstalled=0 and IsHidden=0')
    $items = @()
    $hidden = 0
    foreach ($u in $searchResult.Updates) {
        $title = [string]$u.Title
        $type = 0
        try { $type = [int]$u.Type } catch { }
        $isFeature = (($type -eq 1) -and ($title -match '^Windows\s+\d+,\s*version'))
        if ($isFeature -and -not $IncludeFeatureUpdates) { $hidden++; continue }
        $driverClass = ''
        try { $driverClass = [string]$u.DriverClass } catch { }
        $kb = ''
        try { $kb = ($u.KBArticleIDs -join ',') } catch { }
        $size = 0
        try { $size = [math]::Round($u.MaxDownloadSize / 1MB, 1) } catch { }
        $categories = @()
        try { foreach ($c in $u.Categories) { if ($c -and $c.Name) { $categories += [string]$c.Name } } } catch { }
        $severity = ''
        try { $severity = [string]$u.MsrcSeverity } catch { }
        $isSecurity = Test-UpdateIsSecurity -Categories $categories -MsrcSeverity $severity -IsFeature $isFeature
        $items += [pscustomobject]@{
            Title = $title
            Type = $type
            DriverClass = $driverClass
            KB = $kb
            SizeMB = $size
            IsFeature = [bool]$isFeature
            Categories = ($categories -join '; ')
            MsrcSeverity = $severity
            IsSecurity = [bool]$isSecurity
        }
    }
    return [pscustomobject]@{ HiddenFeatureCount = $hidden; Items = @($items) }
}

function Install-UpdatesByTitles {
    param([object[]]$Selected)
    $result = [ordered]@{
        DownloadCode = 0
        DownloadText = ''
        InstallCode = 0
        InstallText = ''
        RebootRequired = $false
        Selected = @()
        Missing = @()
        Details = @()
        Error = ''
    }
    try {
        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        $searchResult = $searcher.Search('IsInstalled=0 and IsHidden=0')
        $coll = New-Object -ComObject Microsoft.Update.UpdateColl
        $wanted = @{}
        foreach ($s in @($Selected)) {
            $key = [string]$s.Title + '|' + [string]$s.KB + '|' + [string]$s.Type
            $wanted[$key] = $true
        }
        $selectedTitles = @()
        foreach ($u in $searchResult.Updates) {
            $title = [string]$u.Title
            $type = 0
            try { $type = [int]$u.Type } catch { }
            $kb = ''
            try { $kb = ($u.KBArticleIDs -join ',') } catch { }
            $key = $title + '|' + $kb + '|' + $type
            if ($wanted.ContainsKey($key)) {
                try { $u.AcceptEula() } catch { }
                [void]$coll.Add($u)
                $selectedTitles += $title
                $wanted.Remove($key)
            }
        }
        $result.Selected = @($selectedTitles)
        $result.Missing = @($wanted.Keys)
        if ($coll.Count -eq 0) {
            $result.Error = '没有找到匹配的待安装更新。'
            return [pscustomobject]$result
        }
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $coll
        $dr = $downloader.Download()
        $result.DownloadCode = [int]$dr.ResultCode
        $result.DownloadText = Get-UpdateResultText $dr.ResultCode
        if ([int]$dr.ResultCode -notin 2, 3) {
            $result.Error = '下载失败。'
            return [pscustomobject]$result
        }
        $installer = $session.CreateUpdateInstaller()
        $installer.Updates = $coll
        $ir = $installer.Install()
        $result.InstallCode = [int]$ir.ResultCode
        $result.InstallText = Get-UpdateResultText $ir.ResultCode
        $result.RebootRequired = [bool]$ir.RebootRequired
        $details = @()
        for ($i = 0; $i -lt $coll.Count; $i++) {
            $ur = $ir.GetUpdateResult($i)
            $details += [pscustomobject]@{
                Title = [string]$coll.Item($i).Title
                Code = [int]$ur.ResultCode
                Text = (Get-UpdateResultText $ur.ResultCode)
                RebootRequired = [bool]$ur.RebootRequired
            }
        }
        $result.Details = @($details)
        return [pscustomobject]$result
    } catch {
        $result.Error = [string]$_.Exception.Message
        return [pscustomobject]$result
    }
}

try {
    $initialSettings = Read-AppSettings
    if ($initialSettings -and $initialSettings.LogDir) {
        $script:LogDir = $initialSettings.LogDir
        $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
    }
} catch { }

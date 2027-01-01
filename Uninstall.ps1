#Requires -Version 5.1
<#
    WinUpdateLock uninstaller.
    - Permanently unlocks Windows Update (unless -SkipWindowsUpdateRestore is used for testing)
    - Removes WinUpdateLock scheduled tasks, desktop shortcuts, app data (default or custom data directory) and program files
    Optional parameters:
      -Force                      skip the confirmation prompt
      -KeepData                   do not delete the program data directory (default or custom)
      -KeepFiles                  do not delete the program folder
      -SkipWindowsUpdateRestore   test/maintenance: skip invoking Windows Update unlock
      -WaitForPid <pid>           wait for a process (for example the GUI) to exit first
      -DataPath <path>            override the data directory (used for isolated testing)
#>

[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$KeepData,
    [switch]$KeepFiles,
    [switch]$SkipWindowsUpdateRestore,
    [int]$WaitForPid = 0,
    [string]$DataPath = ''
)

$ErrorActionPreference = 'Continue'
$script:UninstallRoot = $PSScriptRoot
. (Join-Path $PSScriptRoot 'UpdateLock.Core.ps1')

$script:UninstallFailures = New-Object System.Collections.Generic.List[string]

if ($DataPath) {
    $dataPathFull = ''
    try { $dataPathFull = [IO.Path]::GetFullPath($DataPath) } catch { }
    if ($dataPathFull.Length -gt 3) { $dataPathFull = $dataPathFull.TrimEnd('\') }
    $tempRoots = @()
    foreach ($tempValue in @($env:TEMP, $env:TMP)) {
        if (-not $tempValue) { continue }
        try { $tempRoots += ([IO.Path]::GetFullPath($tempValue).TrimEnd('\')) } catch { }
    }
    $underTemp = $false
    if ($dataPathFull) {
        foreach ($tempRoot in $tempRoots) {
            if ($dataPathFull.StartsWith(($tempRoot + [IO.Path]::DirectorySeparatorChar), [System.StringComparison]::OrdinalIgnoreCase)) {
                $underTemp = $true
                break
            }
        }
    }
    if (-not $underTemp -or -not (Test-Path -LiteralPath $dataPathFull -PathType Container) -or -not (Test-AppDataPointerPathAllowed -Path $dataPathFull)) {
        Write-Host (T '错误: -DataPath 只能指向 %TEMP% 下已存在且可信的本地目录。')
        exit 1
    }
    $DataPath = $dataPathFull
}

if (-not (Test-IsAdministrator)) {
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    if ($Force) { $argLine += ' -Force' }
    if ($KeepData) { $argLine += ' -KeepData' }
    if ($KeepFiles) { $argLine += ' -KeepFiles' }
    if ($SkipWindowsUpdateRestore) { $argLine += ' -SkipWindowsUpdateRestore' }
    if ($WaitForPid -gt 0) { $argLine += (' -WaitForPid ' + $WaitForPid) }
    if ($DataPath) { $argLine += (' -DataPath ' + (ConvertTo-WindowsCommandLineArgument -Value $DataPath)) }
    try {
        Start-Process -FilePath $script:PowerShellExePath -ArgumentList $argLine -Verb RunAs | Out-Null
    } catch {
        Write-Host (T '需要管理员权限，UAC 被取消或失败。')
    }
    exit 1
}

if ($WaitForPid -gt 0) {
    Write-Host ((T '等待进程 ') + $WaitForPid + (T ' 退出...'))
    $deadline = (Get-Date).AddSeconds(60)
    while ((Get-Date) -lt $deadline) {
        $proc = Get-Process -Id $WaitForPid -ErrorAction SilentlyContinue
        if (-not $proc) { break }
        Start-Sleep -Milliseconds 300
    }
    if (Get-Process -Id $WaitForPid -ErrorAction SilentlyContinue) {
        Write-Host (T '进程仍在运行，停止卸载。')
        exit 1
    }
}

$usingDataPathOverride = $false
if ($DataPath) {
    $usingDataPathOverride = $true
    $script:DataDirIsCustom = $false
    $script:DataDir = $DataPath
    $script:BackupFile = Join-Path $DataPath 'backup.json'
    $script:LogDir = $DataPath
    $script:LogFile = Join-Path $DataPath 'update-lock.log'
    $script:SettingsFile = Join-Path $DataPath 'settings.json'
    $script:HelperCopy = Join-Path $DataPath 'SystemTaskAction.ps1'
    $script:TaskRequest = Join-Path $DataPath 'task-request.json'
    $script:TaskResult = Join-Path $DataPath 'task-result.json'
    $script:UpdateModeMarker = Join-Path $DataPath 'update-mode.json'
    $script:DiscoveryFile = Join-Path $DataPath 'discovery.json'
    try {
        $uninstallSettings = Read-AppSettings
        if ($uninstallSettings -and $uninstallSettings.LogDir) {
            $script:LogDir = $uninstallSettings.LogDir
            $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
        }
    } catch { }
}

$customLogFile = $null
try {
    if ($script:LogDir -and $script:DataDir) {
        $logDirFull = [IO.Path]::GetFullPath($script:LogDir).TrimEnd('\')
        $dataDirFull = [IO.Path]::GetFullPath($script:DataDir).TrimEnd('\')
        if (-not $logDirFull.Equals($dataDirFull, [System.StringComparison]::OrdinalIgnoreCase)) {
            $customLogFile = Join-Path $logDirFull 'update-lock.log'
        }
    }
} catch { }

if (-not $Force) {
    Write-Host ''
    Write-Host (T '=== WinUpdateLock 卸载程序 ===')
    Write-Host (T '将执行以下操作：')
    Write-Host (T '  1. 永久恢复 Windows 更新（关闭本工具的锁定）')
    Write-Host (T '  2. 删除 WinUpdateLock 的 Windows 计划任务')
    Write-Host (T '  3. 删除桌面上指向本程序的快捷方式')
    if (-not $KeepData) { Write-Host (T '  4. 删除程序数据目录（含备份；自定义数据目录与 data-dir.json 指针也会清理）') }
    if (-not $KeepFiles) { Write-Host (T '  5. 删除程序文件夹（本目录）') }
    Write-Host ''
    $answer = Read-Host (T '如果确定继续，请输入 UNINSTALL')
    if ($answer -cne 'UNINSTALL') {
        Write-Host (T '已取消卸载。')
        exit 1
    }
}

if (-not (Enter-UpdateOperationLock -Kind 'uninstall')) {
    Write-Host (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。')
    exit 1
}

try { Initialize-AppData }
catch {
    Write-Host ((T '错误: 无法安全访问程序数据目录: ') + $_.Exception.Message)
    exit 1
}

if (-not $SkipWindowsUpdateRestore) {
    Write-Host (T '正在永久恢复 Windows 更新...')
    Invoke-Unlock
    $verification = $null
    try { $verification = Test-UpdateRestoreComplete } catch { $verification = $null }
    if (-not $verification -or -not $verification.Success) {
        Write-Host (T '错误: Windows 更新恢复校验未通过，为安全起见已停止卸载，未删除程序或数据。')
        if ($verification -and $verification.Issues) {
            foreach ($issue in @($verification.Issues)) { Write-Host ('  - ' + [string]$issue) }
        }
        exit 1
    }
    Write-Host (T 'Windows 更新已恢复。')
} else {
    Write-Host (T '跳过 Windows 更新恢复（SkipWindowsUpdateRestore）。')
}

(T '正在删除 WinUpdateLock 计划任务...')
foreach ($taskName in @($script:AutoRelockTaskName, $script:SystemTaskName, $script:ReminderTaskName, $script:StartupTaskName)) {
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
            Write-Host ((T '  已删除计划任务: ') + $taskName)
        } catch {
            Write-Host ((T '  无法删除计划任务 ') + $taskName + ': ' + $_.Exception.Message)
            [void]$script:UninstallFailures.Add(((T '无法删除计划任务 ') + $taskName + ': ' + $_.Exception.Message))
        }
    }
}

(T '正在删除本程序的桌面/开始菜单快捷方式...')
$wsh = New-Object -ComObject WScript.Shell
$appRootPrefix = $script:AppRoot.TrimEnd('\') + '\'
$shortcutFolders = @()
$desktopPath = [Environment]::GetFolderPath('Desktop')
if ($desktopPath) { $shortcutFolders += $desktopPath }
$publicDesktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)
if ($publicDesktop) { $shortcutFolders += $publicDesktop }
$startMenu = Join-Path ([Environment]::GetFolderPath('StartMenu')) 'Programs'
if ($startMenu -and (Test-Path -LiteralPath $startMenu)) { $shortcutFolders += $startMenu }
foreach ($folder in $shortcutFolders) {
    if (-not (Test-Path -LiteralPath $folder)) { continue }
    foreach ($lnk in @(Get-ChildItem -LiteralPath $folder -Filter '*.lnk' -Recurse -Force -ErrorAction SilentlyContinue)) {
        try {
            $sc = $wsh.CreateShortcut($lnk.FullName)
            $target = [string]$sc.TargetPath
            $shortcutArgs = [string]$sc.Arguments
            $targetsApp = ($target -and ($target.StartsWith($appRootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or $target.Equals($script:AppRoot, [System.StringComparison]::OrdinalIgnoreCase)))
            $argsApp = ($shortcutArgs -and ($shortcutArgs.IndexOf($appRootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0))
            if ($targetsApp -or $argsApp) {
                try {
                    Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction Stop
                    Write-Host ((T '  已删除快捷方式: ') + $lnk.FullName)
                } catch {
                    Write-Host ((T '  无法删除快捷方式 ') + $lnk.FullName + ': ' + $_.Exception.Message)
                    [void]$script:UninstallFailures.Add(((T '无法删除快捷方式 ') + $lnk.FullName + ': ' + $_.Exception.Message))
                }
            }
        } catch { }
    }
}

if (-not $KeepData) {
    $dataDeleted = $true
    if (Test-Path -LiteralPath $script:DataDir) {
        $dataDirSafe = $true
        $dataDirProblem = ''
        try {
            $dataItem = Get-Item -LiteralPath $script:DataDir -Force -ErrorAction Stop
            if (($dataItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { $dataDirProblem = (T '数据目录是符号链接或目录联接') }
            elseif (-not (Test-AppTrustedPathOwner -Path $script:DataDir)) { $dataDirProblem = (T '数据目录所有者不可信') }
            else {
                $dataFull = [IO.Path]::GetFullPath($script:DataDir)
                $driveRoot = [IO.Path]::GetPathRoot($dataFull)
                if ($driveRoot -and $dataFull.Equals($driveRoot, [System.StringComparison]::OrdinalIgnoreCase)) { $dataDirProblem = (T '数据目录不能是磁盘根目录') }
                elseif (Test-UpdateDirectoryHasReparsePoint -Path $script:DataDir) { $dataDirProblem = (T '数据目录包含符号链接或目录联接') }
            }
        } catch { $dataDirProblem = [string]$_.Exception.Message }
        if ($dataDirProblem) {
            $dataDirSafe = $false
            Write-Host ((T '错误: 数据目录不安全，已停止删除: ') + $dataDirProblem)
            [void]$script:UninstallFailures.Add(((T '数据目录不安全，已停止删除: ') + $dataDirProblem))
        }
        if ($dataDirSafe) {
            try {
                Remove-Item -LiteralPath $script:DataDir -Recurse -Force -ErrorAction Stop
                Write-Host ((T '已删除数据目录: ') + $script:DataDir)
            } catch {
                $dataDeleted = $false
                Write-Host ((T '无法删除数据目录 ') + $script:DataDir + ': ' + $_.Exception.Message)
                [void]$script:UninstallFailures.Add(((T '无法删除数据目录 ') + $script:DataDir + ': ' + $_.Exception.Message))
            }
        } else {
            $dataDeleted = $false
        }
    }
    if (-not $usingDataPathOverride -and $script:DataDirIsCustom) {
        if ($dataDeleted) {
            try {
                if (Test-Path -LiteralPath $script:DataDirPointerFile -PathType Leaf) {
                    Remove-Item -LiteralPath $script:DataDirPointerFile -Force -ErrorAction Stop
                    Write-Host ((T '已删除数据目录指针: ') + $script:DataDirPointerFile)
                }
                if (Test-Path -LiteralPath $script:DefaultDataDir -PathType Container) {
                    $remaining = @(Get-ChildItem -LiteralPath $script:DefaultDataDir -Force -ErrorAction SilentlyContinue)
                    if ($remaining.Count -eq 0) {
                        Remove-Item -LiteralPath $script:DefaultDataDir -Force -ErrorAction Stop
                        Write-Host ((T '已删除空的默认数据目录: ') + $script:DefaultDataDir)
                    } else {
                        Write-Host ((T '默认数据目录中仍有其他内容，已保留: ') + $script:DefaultDataDir)
                    }
                }
            } catch {
                Write-Host ((T '无法清理数据目录指针: ') + $_.Exception.Message)
                [void]$script:UninstallFailures.Add(((T '无法清理数据目录指针: ') + $_.Exception.Message))
            }
        } else {
            Write-Host (T '自定义数据目录未完全删除，已保留 data-dir.json 指针；请手动处理该目录。')
        }
    }
    if ($customLogFile -and (Test-Path -LiteralPath $customLogFile -PathType Leaf)) {
        try {
            Remove-Item -LiteralPath $customLogFile -Force -ErrorAction Stop
            Write-Host ((T '已删除自定义位置的操作日志: ') + $customLogFile)
        } catch {
            Write-Host ((T '无法删除自定义位置的操作日志 ') + $customLogFile + ': ' + $_.Exception.Message)
            [void]$script:UninstallFailures.Add(((T '无法删除自定义位置的操作日志 ') + $customLogFile + ': ' + $_.Exception.Message))
        }
    }
} else {
    Write-Host ((T '数据目录保留: ') + $script:DataDir)
}

if (-not $KeepFiles) {
    $escapedRoot = $script:AppRoot.Replace("'", "''")
    $cleanupLines = @(
        'Start-Sleep -Seconds 3',
        'for ($i = 0; $i -lt 20; $i++) {',
        ("    if (-not (Test-Path -LiteralPath '" + $escapedRoot + "')) { break }"),
        ("    Remove-Item -LiteralPath '" + $escapedRoot + "' -Recurse -Force -ErrorAction SilentlyContinue"),
        '    Start-Sleep -Milliseconds 500',
        '}',
        'Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue'
    )
    $cleanupPath = Join-Path $env:TEMP ('WinUpdateLock-uninstall-' + (Get-Date -Format 'yyyyMMddHHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,6) + '.ps1')
    try {
        Set-Content -LiteralPath $cleanupPath -Value ($cleanupLines -join [Environment]::NewLine) -Encoding UTF8 -ErrorAction Stop
        Start-Process -FilePath $script:PowerShellExePath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $cleanupPath + '"')) -WorkingDirectory $env:TEMP -WindowStyle Hidden -ErrorAction Stop | Out-Null
        Write-Host (T '程序文件夹将在本卸载进程退出后删除：')
        Write-Host ('  ' + $script:AppRoot)
    } catch {
        Write-Host ((T '无法启动程序文件夹清理: ') + $_.Exception.Message)
        [void]$script:UninstallFailures.Add(((T '无法启动程序文件夹清理: ') + $_.Exception.Message))
    }
} else {
    Write-Host ((T '程序文件保留: ') + $script:AppRoot)
}

Write-Host ''
if ($script:UninstallFailures.Count -gt 0) {
    Write-Host (T '卸载未完全完成，以下项目失败: ') -ForegroundColor Yellow
    foreach ($failure in @($script:UninstallFailures)) { Write-Host ('  - ' + [string]$failure) }
    exit 1
}
Write-Host (T 'WinUpdateLock 卸载流程完成。') -ForegroundColor Green
exit 0

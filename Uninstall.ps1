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

$script:PackageRoot = $PSScriptRoot
$script:RuntimeRoot = Get-UpdateRuntimeRoot
$script:RuntimeDetected = $false
$script:RuntimeRemovalAllowed = $false
if (-not $usingDataPathOverride) {
    try {
        if (Test-Path -LiteralPath $script:RuntimeRoot) {
            $script:RuntimeDetected = $true
            $runtimeProblem = ''
            if (Test-Path -LiteralPath $script:RuntimeRoot -PathType Leaf) {
                $runtimeProblem = (T '受保护运行目录不是本程序的目录: ') + $script:RuntimeRoot
            } elseif (Test-AppPathHasReparsePoint -Path $script:RuntimeRoot) {
                $runtimeProblem = (T '受保护运行目录包含符号链接或目录联接: ') + $script:RuntimeRoot
            } elseif (Test-UpdateDirectoryHasReparsePoint -Path $script:RuntimeRoot) {
                $runtimeProblem = (T '受保护运行目录包含符号链接或目录联接: ') + $script:RuntimeRoot
            } elseif (-not (Test-AppTrustedPathOwner -Path $script:RuntimeRoot)) {
                $runtimeProblem = (T '受保护运行目录所有者不可信: ') + $script:RuntimeRoot
            } elseif (-not (Test-UpdateRuntimeIsOurs -RuntimeRoot $script:RuntimeRoot)) {
                $runtimeProblem = (T '受保护运行目录不是本程序的目录: ') + $script:RuntimeRoot
            }
            if ($runtimeProblem) {
                Write-Host ((T '受保护运行目录不安全，未删除: ') + $script:RuntimeRoot)
                Write-Host ('  ' + $runtimeProblem)
                [void]$script:UninstallFailures.Add(((T '受保护运行目录不安全，未删除: ') + $script:RuntimeRoot + ' (' + $runtimeProblem + ')'))
            } else {
                $script:RuntimeRemovalAllowed = $true
                $script:AppRoot = $script:RuntimeRoot
                $script:HelperSource = Join-Path $script:RuntimeRoot 'SystemTaskAction.ps1'
            }
        }
    } catch {
        $runtimeProblem = [string]$_.Exception.Message
        if ($script:RuntimeDetected) {
            Write-Host ((T '受保护运行目录不安全，未删除: ') + $script:RuntimeRoot + ' (' + $runtimeProblem + ')')
            [void]$script:UninstallFailures.Add(((T '受保护运行目录不安全，未删除: ') + $script:RuntimeRoot + ' (' + $runtimeProblem + ')'))
        }
    }
}

if (-not $Force) {
    Write-Host ''
    Write-Host (T '=== WinUpdateLock 卸载程序 ===')
    Write-Host (T '将执行以下操作：')
    Write-Host (T '  1. 永久恢复 Windows 更新（关闭本工具的锁定）')
    Write-Host (T '  2. 删除 WinUpdateLock 的 Windows 计划任务')
    Write-Host (T '  3. 删除桌面上指向本程序的快捷方式')
    if (-not $KeepData) { Write-Host (T '  4. 删除程序数据目录（含备份；自定义数据目录与 data-dir.json 指针也会清理）') }
    if (-not $KeepFiles) { Write-Host (T '  5. 删除受保护运行目录（若已部署；下载的绿色包目录请手动删除）') }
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
$taskCleanupFailed = $false
foreach ($taskName in @($script:AutoRelockTaskName, $script:SystemTaskName, $script:ReminderTaskName, $script:StartupTaskName)) {
    $task = $null
    try {
        $task = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
    } catch {
        $queryMessage = [string]$_.Exception.Message
        if (Test-UpdateTaskQueryMissingError -Message $queryMessage) { continue }
        Write-Host ((T '  无法查询计划任务 ') + $taskName + ': ' + $queryMessage)
        [void]$script:UninstallFailures.Add(((T '无法删除计划任务 ') + $taskName + ': ' + $queryMessage))
        $taskCleanupFailed = $true
        continue
    }
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
            Write-Host ((T '  已删除计划任务: ') + $taskName)
        } catch {
            Write-Host ((T '  无法删除计划任务 ') + $taskName + ': ' + $_.Exception.Message)
            [void]$script:UninstallFailures.Add(((T '无法删除计划任务 ') + $taskName + ': ' + $_.Exception.Message))
            $taskCleanupFailed = $true
        }
    }
}

(T '正在删除本程序的桌面/开始菜单/任务栏快捷方式...')
$shortcutCleanupFailed = $false
$wsh = $null
try { $wsh = New-Object -ComObject WScript.Shell } catch { $wsh = $null }
if (-not $wsh) {
    Write-Host (T '无法创建快捷方式处理对象。')
    [void]$script:UninstallFailures.Add((T '无法创建快捷方式处理对象。'))
    $shortcutCleanupFailed = $true
} else {
    foreach ($folder in @(Get-UpdateShortcutFolders)) {
        if (-not (Test-Path -LiteralPath $folder)) { continue }
        foreach ($lnk in @(Get-ChildItem -LiteralPath $folder -Filter '*.lnk' -Recurse -Force -ErrorAction SilentlyContinue)) {
            try {
                $sc = $wsh.CreateShortcut($lnk.FullName)
                $target = [string]$sc.TargetPath
                $shortcutArgs = [string]$sc.Arguments
                $description = [string]$sc.Description
                $iconLocation = [string]$sc.IconLocation
                $targetsApp = Test-UpdateShortcutOwnedByApp -ShortcutPath $lnk.FullName -TargetPath $target -Arguments $shortcutArgs -Description $description -IconLocation $iconLocation
                if ($targetsApp) {
                    try {
                        Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction Stop
                        Write-Host ((T '  已删除快捷方式: ') + $lnk.FullName)
                    } catch {
                        Write-Host ((T '  无法删除快捷方式 ') + $lnk.FullName + ': ' + $_.Exception.Message)
                        [void]$script:UninstallFailures.Add(((T '无法删除快捷方式 ') + $lnk.FullName + ': ' + $_.Exception.Message))
                        $shortcutCleanupFailed = $true
                    }
                }
            } catch { }
        }
    }
}
$cleanupBlocked = $taskCleanupFailed -or $shortcutCleanupFailed -or ($script:RuntimeDetected -and -not $script:RuntimeRemovalAllowed)

if (-not $KeepData -and -not $cleanupBlocked) {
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
} elseif ($cleanupBlocked) {
    Write-Host ((T '任务、快捷方式或运行目录清理未完成，已保留数据目录: ') + $script:DataDir)
} else {
    Write-Host ((T '数据目录保留: ') + $script:DataDir)
}

if (-not $KeepFiles) {
    if ($script:RuntimeRemovalAllowed -and -not $cleanupBlocked) {
        $removalRoot = $script:RuntimeRoot
        $runningFromRuntime = $false
        try {
            $packageFull = [IO.Path]::GetFullPath($script:PackageRoot).TrimEnd('\')
            $runningFromRuntime = $packageFull.Equals($script:RuntimeRoot, [System.StringComparison]::OrdinalIgnoreCase)
        } catch { $runningFromRuntime = $false }
        if ($runningFromRuntime) {
            $escapedRoot = $removalRoot.Replace("'", "''")
            $q = [char]39
            $cleanupCommand = 'Start-Sleep -Seconds 3; for ($i = 0; $i -lt 24; $i++) { if (-not (Test-Path -LiteralPath ' + $q + $escapedRoot + $q + ')) { break }; Remove-Item -LiteralPath ' + $q + $escapedRoot + $q + ' -Recurse -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }'
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cleanupCommand))
            try {
                Start-Process -FilePath $script:PowerShellExePath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-EncodedCommand', $encoded) -WorkingDirectory $env:TEMP -WindowStyle Hidden -ErrorAction Stop | Out-Null
                Write-Host (T '程序文件夹将在本卸载进程退出后删除：')
                Write-Host ('  ' + $removalRoot)
            } catch {
                Write-Host ((T '无法启动程序文件夹清理: ') + $_.Exception.Message)
                [void]$script:UninstallFailures.Add(((T '无法启动程序文件夹清理: ') + $_.Exception.Message))
            }
        } else {
            try {
                Remove-Item -LiteralPath $removalRoot -Recurse -Force -ErrorAction Stop
                if (Test-Path -LiteralPath $removalRoot) { throw (T '删除后目录仍存在。') }
                Write-Host ((T '已删除受保护运行目录: ') + $removalRoot)
            } catch {
                Write-Host ((T '无法删除受保护运行目录: ') + $removalRoot + ': ' + $_.Exception.Message)
                [void]$script:UninstallFailures.Add(((T '无法删除受保护运行目录: ') + $removalRoot + ': ' + $_.Exception.Message))
            }
        }
    } elseif ($script:RuntimeDetected -or $cleanupBlocked) {
        Write-Host ((T '程序文件保留: ') + $script:RuntimeRoot)
    } else {
        Write-Host ((T '未发现受保护运行目录；绿色包目录请手动删除: ') + $script:PackageRoot)
    }
} else {
    if ($script:RuntimeDetected) { Write-Host ((T '程序文件保留: ') + $script:RuntimeRoot) }
    else { Write-Host ((T '未发现受保护运行目录；绿色包目录请手动删除: ') + $script:PackageRoot) }
}

Write-Host ''
if ($script:UninstallFailures.Count -gt 0) {
    Write-Host (T '卸载未完全完成，以下项目失败: ') -ForegroundColor Yellow
    foreach ($failure in @($script:UninstallFailures)) { Write-Host ('  - ' + [string]$failure) }
    exit 1
}
Write-Host (T 'WinUpdateLock 卸载流程完成。') -ForegroundColor Green
exit 0

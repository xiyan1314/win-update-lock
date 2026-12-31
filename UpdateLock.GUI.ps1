#Requires -Version 5.1
<#
    WinUpdateLock GUI (v0.7.1)
    Requires: UpdateLock.Core.ps1, SystemTaskAction.ps1, and optionally assets\win-updatelock.ico
    in the same folder. Handles long operations (lock/unlock/update queries/install)
    in background jobs and re-locks automatically after an update run.
#>

[CmdletBinding()]
param(
    [switch]$SmokeTest,
    [switch]$Hidden
)

$ErrorActionPreference = 'Continue'
try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
} catch { }

. (Join-Path $PSScriptRoot 'UpdateLock.Core.ps1')

if (-not (Test-IsAdministrator)) {
    $argList = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $PSCommandPath + '"'))
    if ($SmokeTest) { $argList += '-SmokeTest' }
    if ($Hidden) { $argList += '-Hidden' }
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show('需要管理员权限。', 'WinUpdateLock') | Out-Null
    }
    exit
}

try { [System.Windows.Forms.Application]::EnableVisualStyles() } catch { }

# Single-instance guard. A second launch signals the running instance to show its window.
try {
    $script:ShowEvent = [System.Threading.EventWaitHandle]::new($false, [System.Threading.EventResetMode]::AutoReset, 'WinUpdateLock-GUI-Show')
    $createdNew = $false
    $script:InstanceMutex = [System.Threading.Mutex]::new($true, 'WinUpdateLock-GUI', [ref]$createdNew)
    if (-not $createdNew) {
        if (-not $Hidden) { try { [void]$script:ShowEvent.Set() } catch { } }
        try { $script:ShowEvent.Dispose() } catch { }
        try { $script:InstanceMutex.Dispose() } catch { }
        exit
    }
} catch {
    $script:ShowEvent = $null
    $script:InstanceMutex = $null
}

$script:Settings = Get-DefaultAppSettings
try { $script:Settings = Read-AppSettings } catch { }
$script:SettingsDialog = $null
$script:ExitRequested = $false
$script:HiddenContext = $null
$script:CorePath = Join-Path $PSScriptRoot 'UpdateLock.Core.ps1'
$script:JobStatusFile = Join-Path $script:DataDir 'gui-job-status.json'
$script:QueryFile = Join-Path $script:DataDir 'gui-query.json'
$script:InstallFile = Join-Path $script:DataDir 'gui-install.json'
$script:SelectionFile = Join-Path $script:DataDir 'gui-selection.json'
$script:Busy = $false
$script:Job = $null
$script:JobKind = ''
$script:SelItems = @()
$script:SelResult = $null
$script:SelDialog = $null
$script:SelShownIndices = @()
$script:SelFeatureCheck = $null
$script:SelTimedOut = $false
$script:SelTimer = $null
$script:SelAutoRestart = $false
$script:SelAutoRestartCheck = $null
$script:PendingAutoRestart = $false
$script:IconPath = Join-Path $PSScriptRoot 'assets\win-updatelock.ico'
$script:AppIcon = $null
$script:FooterLabel = $null
$script:DataHistoryDialog = $null
$script:DataHistoryUiControls = $null
try {
    if (Test-Path -LiteralPath $script:IconPath) { $script:AppIcon = New-Object System.Drawing.Icon($script:IconPath) }
} catch { }
if (-not $script:AppIcon) {
    try { $script:AppIcon = [System.Drawing.SystemIcons]::Shield } catch { $script:AppIcon = [System.Drawing.SystemIcons]::Application }
}
$script:Tray = $null
$script:TrayMenu = $null
$script:TrayStatusItem = $null
$script:TrayLockItem = $null
$script:TrayUnlockItem = $null
$script:MoreLink = $null
$script:MoreMenu = $null
$script:UpdateNoticeDialog = $null
$script:UpdateNoticeResult = 'close'
$script:UpdateNoticeUrl = ''
$script:HidingToTray = $false

function Get-UiFont {
    param([single]$Size = 9.5, [switch]$Bold)
    $style = [System.Drawing.FontStyle]::Regular
    if ($Bold) { $style = [System.Drawing.FontStyle]::Bold }
    return New-Object System.Drawing.Font('Microsoft YaHei UI', $Size, $style)
}

function Format-UpdateItem {
    param($Item)
    $kind = '软件'
    if ($Item.PSObject.Properties['IsFeature'] -and [bool]$Item.IsFeature) { $kind = '功能更新' }
    if ([int]$Item.Type -eq 2) {
        $kind = '驱动'
        if ($Item.DriverClass) { $kind = $kind + '/' + $Item.DriverClass }
    }
    $securityText = ''
    if ($Item.PSObject.Properties['IsSecurity'] -and [bool]$Item.IsSecurity) { $securityText = '[安全] ' }
    $kbText = ''
    if ($Item.KB) { $kbText = ' KB=' + [string]$Item.KB }
    return $securityText + '[' + $kind + '] ' + [string]$Item.Title + $kbText + ' (' + [string]$Item.SizeMB + ' MB)'
}

function Set-UiBusy {
    param([bool]$Busy, [string]$Text = '')
    $script:Busy = $Busy
    foreach ($b in @($script:UpdateButton, $script:LockButton, $script:UnlockButton, $script:RefreshButton, $script:ExitButton)) {
        if ($b) { $b.Enabled = -not $Busy }
    }
    if ($script:BusyLabel) {
        $script:BusyLabel.Text = $Text
        $script:BusyLabel.Visible = [bool]$Text
    }
    if ($script:ProgressBar) {
        $script:ProgressBar.Visible = $Busy
    }
    if ($script:Form) { $script:Form.Refresh() }
}

function Show-MainWindow {
    if (-not $script:Form) { return }
    $script:Form.ShowInTaskbar = $true
    if ($script:Form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized) {
        $script:Form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    }
    if (-not $script:Form.Visible) { $script:Form.Show() }
    $script:Form.Activate()
    $script:Form.BringToFront()
}

function Update-UiState {
    $state = Get-OverallState
    $stateText = '混合状态'
    $stateColor = [System.Drawing.Color]::FromArgb(185, 28, 28)
    switch ($state) {
        'Locked' {
            $stateText = '已锁定（Windows 更新已停用）'
            $stateColor = [System.Drawing.Color]::FromArgb(21, 128, 61)
        }
        'Unlocked' {
            $stateText = '未锁定（Windows 更新正常运转）'
            $stateColor = [System.Drawing.Color]::FromArgb(180, 83, 9)
        }
        default {
            $stateText = '混合状态（建议重新锁定）'
        }
    }
    $shortState = '混合'
    if ($state -eq 'Locked') { $shortState = '已锁定' }
    elseif ($state -eq 'Unlocked') { $shortState = '未锁定' }
    if ($script:Tray) {
        try { $script:Tray.Text = 'WinUpdateLock - ' + $shortState } catch { }
    }
    if ($script:TrayStatusItem) { $script:TrayStatusItem.Text = '状态: ' + $shortState }
    if ($script:StatusLabel) {
        $script:StatusLabel.Text = $stateText
        $script:StatusLabel.ForeColor = $stateColor
    }
    $detail = @()
    foreach ($n in $script:ServiceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        $reg = Get-ServiceStartNumber -Name $n
        $detail += ($n + ': ' + $svc.Status + ' / ' + $svc.StartType + ' (Start=' + $reg + ')')
    }
    $tasks = Get-TaskSnapshot
    $enabled = @($tasks | Where-Object { $_.State -ne 'Disabled' }).Count
    $disabled = @($tasks | Where-Object { $_.State -eq 'Disabled' }).Count
    $detail += ('更新任务: 可用/就绪=' + $enabled + '，禁用=' + $disabled)
    $backupText = '不存在'
    if (Test-Path -LiteralPath $script:BackupFile) {
        $b = Read-Backup
        if ($b) { $backupText = '存在（' + [string]$b.CreatedAt + '）' }
        else { $backupText = '存在但读取失败' }
    }
    $detail += ('备份: ' + $backupText)
    if ($script:DetailLabel) {
        $script:DetailLabel.Text = ($detail -join [Environment]::NewLine)
    }
    if ($script:LockButton) { $script:LockButton.Visible = ($state -ne 'Locked') }
    if ($script:UnlockButton) { $script:UnlockButton.Visible = ($state -ne 'Unlocked') }
    if (-not $script:Busy) {
        foreach ($b in @($script:UpdateButton, $script:LockButton, $script:UnlockButton, $script:RefreshButton, $script:ExitButton)) {
            if ($b) { $b.Enabled = $true }
        }
    }
    if ($script:LogBox) {
        try {
            $lines = @(Get-Content -LiteralPath $script:LogFile -Tail 25 -ErrorAction SilentlyContinue)
            if ($lines.Count -gt 0) { $script:LogBox.Text = ($lines -join [Environment]::NewLine) }
            else { $script:LogBox.Text = '（暂无日志）' }
            $script:LogBox.SelectionStart = $script:LogBox.Text.Length
            $script:LogBox.ScrollToCaret()
        } catch { }
    }
}

function Start-UiJob {
    param(
        [string]$Kind,
        [scriptblock]$JobScript,
        [object[]]$Arguments,
        [string]$BusyText
    )
    if ($script:Busy) { return }
    Initialize-AppData
    Remove-Item -LiteralPath $script:JobStatusFile -Force -ErrorAction SilentlyContinue
    Set-UiBusy -Busy $true -Text $BusyText
    $script:JobKind = $Kind
    $script:Job = Start-Job -ScriptBlock $JobScript -ArgumentList $Arguments
    if ($script:UiTimer) { $script:UiTimer.Start() }
}

function Show-UiMessage {
    param([string]$Text, [string]$Title = 'WinUpdateLock', [string]$Icon = 'Information')
    $iconValue = [System.Windows.Forms.MessageBoxIcon]::Information
    if ($Icon -eq 'Error') { $iconValue = [System.Windows.Forms.MessageBoxIcon]::Error }
    if ($Icon -eq 'Warning') { $iconValue = [System.Windows.Forms.MessageBoxIcon]::Warning }
    [System.Windows.Forms.MessageBox]::Show($Text, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, $iconValue) | Out-Null
}

function Update-UpdateSelectionList {
    if (-not $script:SelList) { return }
    $checkedOriginal = @{}
    for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) {
        if ($script:SelList.GetItemChecked($i) -and ($i -lt $script:SelShownIndices.Count)) {
            $orig = [int]$script:SelShownIndices[$i]
            $checkedOriginal[$orig] = $true
        }
    }
    $showFeatures = $false
    if ($script:SelFeatureCheck) { $showFeatures = [bool]$script:SelFeatureCheck.Checked }
    $script:SelList.BeginUpdate()
    try {
        $script:SelList.Items.Clear()
        $script:SelShownIndices = @()
        for ($i = 0; $i -lt $script:SelItems.Count; $i++) {
            $it = $script:SelItems[$i]
            $isFeature = $false
            if ($it.PSObject.Properties['IsFeature']) { $isFeature = [bool]$it.IsFeature }
            if ($isFeature -and -not $showFeatures) { continue }
            [void]$script:SelList.Items.Add((Format-UpdateItem $it))
            $script:SelShownIndices += $i
            if ($checkedOriginal.ContainsKey($i)) {
                $script:SelList.SetItemChecked($script:SelList.Items.Count - 1, $true)
            }
        }
    } finally {
        $script:SelList.EndUpdate()
    }
}

function Show-UpdateSelection {
    param($Items, [int]$FeatureCount)
    $script:SelItems = @($Items)
    $script:SelResult = $null
    $script:SelShownIndices = @()
    $script:SelFeatureCheck = $null
    $script:SelTimedOut = $false
    $script:SelTimer = $null
    $script:SelAutoRestart = $false
    $script:SelAutoRestartCheck = $null
    $script:SelDialog = New-Object System.Windows.Forms.Form
    $script:SelDialog.Text = '选择要安装的更新'
    $script:SelDialog.ClientSize = New-Object System.Drawing.Size(620, 430)
    $script:SelDialog.StartPosition = 'CenterParent'
    $script:SelDialog.FormBorderStyle = 'FixedDialog'
    $script:SelDialog.MaximizeBox = $false
    $script:SelDialog.MinimizeBox = $false
    $script:SelDialog.BackColor = [System.Drawing.Color]::FromArgb(247, 249, 252)
    $script:SelDialog.Font = Get-UiFont 9.5

    $note = '请勾选要安装的更新。Windows 更新已临时开放，但自动更新任务保持关闭；取消会立即重新上锁。'
    if ($FeatureCount -gt 0) {
        $note += [Environment]::NewLine + ('有 ' + $FeatureCount + ' 个功能更新/大版本升级，默认隐藏；勾选“显示功能更新”后可选择。')
    }
    $note += [Environment]::NewLine + ('如果 ' + $script:UpdateWatchdogMinutes + ' 分钟内不操作，将自动重新上锁。')
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $note
    $lbl.Location = New-Object System.Drawing.Point(16, 14)
    $noteHeight = 72
    $listY = 88
    $listHeight = 274
    if ($FeatureCount -gt 0) {
        $noteHeight = 110
        $listY = 154
        $listHeight = 176
    } else {
        $noteHeight = 72
        $listY = 88
        $listHeight = 242
    }
    $lbl.Size = New-Object System.Drawing.Size(588, $noteHeight)
    $lbl.ForeColor = [System.Drawing.Color]::FromArgb(75, 85, 99)
    $script:SelDialog.Controls.Add($lbl)

    $script:SelFeatureCheck = New-Object System.Windows.Forms.CheckBox
    $script:SelFeatureCheck.Text = '显示功能更新（大版本升级，可能耗时更长并需要重启）'
    $script:SelFeatureCheck.Location = New-Object System.Drawing.Point(16, ($listY - 26))
    $script:SelFeatureCheck.AutoSize = $true
    $script:SelFeatureCheck.Visible = ($FeatureCount -gt 0)
    $script:SelFeatureCheck.Add_CheckedChanged({ Update-UpdateSelectionList })
    $script:SelDialog.Controls.Add($script:SelFeatureCheck)

    $script:SelList = New-Object System.Windows.Forms.CheckedListBox
    $script:SelList.Location = New-Object System.Drawing.Point(16, $listY)
    $script:SelList.Size = New-Object System.Drawing.Size(588, $listHeight)
    $script:SelList.CheckOnClick = $true
    $script:SelList.HorizontalScrollbar = $true
    $script:SelList.IntegralHeight = $false
    $script:SelDialog.Controls.Add($script:SelList)
    Update-UpdateSelectionList

    $script:SelAutoRestartCheck = New-Object System.Windows.Forms.CheckBox
    $script:SelAutoRestartCheck.Text = '更新完成后如需重启，60 秒后自动重启（可用 shutdown /a 取消）'
    $script:SelAutoRestartCheck.Location = New-Object System.Drawing.Point(16, 336)
    $script:SelAutoRestartCheck.AutoSize = $true
    $script:SelDialog.Controls.Add($script:SelAutoRestartCheck)

    $btnAll = New-Object System.Windows.Forms.Button
    $btnAll.Text = '全选'
    $btnAll.Location = New-Object System.Drawing.Point(16, 374)
    $btnAll.Size = New-Object System.Drawing.Size(76, 34)
    $btnAll.Add_Click({
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) { $script:SelList.SetItemChecked($i, $true) }
    })
    $script:SelDialog.Controls.Add($btnAll)

    $btnNone = New-Object System.Windows.Forms.Button
    $btnNone.Text = '清空'
    $btnNone.Location = New-Object System.Drawing.Point(100, 374)
    $btnNone.Size = New-Object System.Drawing.Size(76, 34)
    $btnNone.Add_Click({
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) { $script:SelList.SetItemChecked($i, $false) }
    })
    $script:SelDialog.Controls.Add($btnNone)

    $btnSecurity = New-Object System.Windows.Forms.Button
    $btnSecurity.Text = '只选安全更新'
    $btnSecurity.Location = New-Object System.Drawing.Point(188, 374)
    $btnSecurity.Size = New-Object System.Drawing.Size(120, 34)
    $btnSecurity.Add_Click({
        $visibleSecurity = 0
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) {
            $orig = [int]$script:SelShownIndices[$i]
            $it = $script:SelItems[$orig]
            if ($it.PSObject.Properties['IsSecurity'] -and [bool]$it.IsSecurity) { $visibleSecurity++ }
        }
        if ($visibleSecurity -eq 0) {
            Show-UiMessage '当前显示的项目中没有安全更新。' 'WinUpdateLock' 'Information'
            return
        }
        $script:SelList.BeginUpdate()
        try {
            for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) {
                $orig = [int]$script:SelShownIndices[$i]
                $it = $script:SelItems[$orig]
                $isSec = $false
                if ($it.PSObject.Properties['IsSecurity']) { $isSec = [bool]$it.IsSecurity }
                $script:SelList.SetItemChecked($i, $isSec)
            }
        } finally { $script:SelList.EndUpdate() }
    })
    $script:SelDialog.Controls.Add($btnSecurity)

    $btnInstall = New-Object System.Windows.Forms.Button
    $btnInstall.Text = '安装选中项'
    $btnInstall.Location = New-Object System.Drawing.Point(400, 374)
    $btnInstall.Size = New-Object System.Drawing.Size(120, 34)
    $btnInstall.BackColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
    $btnInstall.ForeColor = [System.Drawing.Color]::White
    $btnInstall.FlatStyle = 'Flat'
    $btnInstall.Add_Click({
        $sel = @()
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) {
            if ($script:SelList.GetItemChecked($i)) { $sel += [int]$script:SelShownIndices[$i] }
        }
        if ($sel.Count -eq 0) {
            Show-UiMessage '请至少选择一个更新。' 'WinUpdateLock' 'Warning'
            return
        }
        $script:SelResult = @($sel)
        $script:SelDialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $script:SelDialog.Close()
    })
    $script:SelDialog.Controls.Add($btnInstall)
    $script:SelDialog.AcceptButton = $btnInstall

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = '取消并上锁'
    $btnCancel.Location = New-Object System.Drawing.Point(528, 374)
    $btnCancel.Size = New-Object System.Drawing.Size(76, 34)
    $btnCancel.Add_Click({
        $script:SelResult = $null
        $script:SelDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $script:SelDialog.Close()
    })
    $script:SelDialog.Controls.Add($btnCancel)
    $script:SelDialog.CancelButton = $btnCancel

    $script:SelTimer = New-Object System.Windows.Forms.Timer
    $script:SelTimer.Interval = 3000
    $script:SelTimer.Add_Tick({
        if (-not $script:SelDialog) { return }
        try {
            if ($script:SelDialog.IsDisposed) { return }
            if (-not (Test-UpdateModeActive)) {
                $script:SelTimedOut = $true
                $script:SelResult = $null
                if ($script:SelTimer) { $script:SelTimer.Stop() }
                $script:SelDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
                $script:SelDialog.Close()
            }
        } catch { }
    })
    $script:SelTimer.Start()

    $script:SelDialog.Add_FormClosing({
        param($sender, $e)
        if ($script:SelTimer) { $script:SelTimer.Stop() }
        if ($script:SelDialog.DialogResult -eq [System.Windows.Forms.DialogResult]::None) {
            $script:SelResult = $null
            $script:SelDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        }
    })

    [void]$script:SelDialog.ShowDialog($script:Form)
    $result = $script:SelResult
    $script:SelAutoRestart = $false
    if ($script:SelAutoRestartCheck) { $script:SelAutoRestart = [bool]$script:SelAutoRestartCheck.Checked }
    $script:SelDialog.Dispose()
    $script:SelDialog = $null
    $script:SelFeatureCheck = $null
    $script:SelAutoRestartCheck = $null
    if ($script:SelTimer) {
        try { $script:SelTimer.Stop(); $script:SelTimer.Dispose() } catch { }
        $script:SelTimer = $null
    }
    return $result
}

function Invoke-UpdateQueryResult {
    Show-MainWindow
    if (-not (Test-Path -LiteralPath $script:QueryFile)) {
        Show-UiMessage '查询结果文件不存在。' 'WinUpdateLock' 'Error'
        return
    }
    $data = $null
    try {
        $data = Get-Content -LiteralPath $script:QueryFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Show-UiMessage ('读取查询结果失败: ' + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $items = @($data.Items)
    if ($items.Count -eq 0) {
        Show-UiMessage '当前没有可用的 Windows 更新。' 'WinUpdateLock' 'Information'
        return
    }
    $featureCount = @($items | Where-Object { $_.PSObject.Properties['IsFeature'] -and [bool]$_.IsFeature }).Count
    $indices = Show-UpdateSelection -Items $items -FeatureCount $featureCount
    if ($script:SelTimedOut) {
        Update-UiState
        Show-UiMessage '等待超时，Windows 更新已自动重新上锁，本次更新选择已取消。' 'WinUpdateLock' 'Information'
    }
    if ($null -eq $indices) { $indices = @() }
    $indices = @($indices)
    $script:PendingAutoRestart = $false
    if ($indices.Count -gt 0) { $script:PendingAutoRestart = [bool]$script:SelAutoRestart }
    if ($indices.Count -eq 0) {
        Start-UiJob -Kind 'relock' -BusyText '正在重新上锁...' -Arguments @($script:CorePath, $script:JobStatusFile, 'relock') -JobScript {
            param($corePath, $statusFile, $action)
            $err = ''
            try {
                . $corePath
                if ((Get-OverallState) -ne 'Locked') { Invoke-Lock }
            } catch { $err = [string]$_.Exception.Message }
            [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
        }
        return
    }
    $selected = @()
    foreach ($idx in @($indices)) {
        $it = $script:SelItems[$idx]
        $selected += [ordered]@{ Title = [string]$it.Title; KB = [string]$it.KB; Type = [int]$it.Type }
    }
    Initialize-AppData
    $selected | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:SelectionFile -Encoding UTF8
    Remove-Item -LiteralPath $script:InstallFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'install' -BusyText '正在下载并安装更新，完成后会自动重新上锁...' -Arguments @($script:CorePath, $script:JobStatusFile, $script:SelectionFile, $script:InstallFile) -JobScript {
        param($corePath, $statusFile, $selectionFile, $installFile)
        $err = ''
        $ok = $false
        try {
            . $corePath
            Register-UpdateWatchdog -Minutes $script:UpdateInstallWatchdogMinutes
            Enter-UpdateMode
            Clear-PauseSettings
            try { Start-Service -Name 'wuauserv' -ErrorAction Stop } catch { }
            $sel = @(Get-Content -LiteralPath $selectionFile -Raw -Encoding UTF8 | ConvertFrom-Json)
            $res = Install-UpdatesByTitles -Selected $sel
            $res | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $installFile -Encoding UTF8
            $ok = $true
        } catch { $err = [string]$_.Exception.Message }
        finally {
            try { if ((Get-OverallState) -ne 'Locked') { Invoke-Lock } } catch { }
            try { Remove-UpdateWatchdog } catch { }
        }
        [ordered]@{ Ok = $ok; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Show-InstallResult {
    $pendingAutoRestart = [bool]$script:PendingAutoRestart
    $script:PendingAutoRestart = $false
    if (-not (Test-Path -LiteralPath $script:InstallFile)) {
        Show-UiMessage '安装结果文件不存在。' 'WinUpdateLock' 'Error'
        return
    }
    try {
        $r = Get-Content -LiteralPath $script:InstallFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Show-UiMessage ('读取安装结果失败: ' + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $lines = @()
    if ($r.Error) { $lines += ('错误: ' + [string]$r.Error) }
    $lines += ('下载: ' + [string]$r.DownloadText + '；安装: ' + [string]$r.InstallText)
    if ($r.RebootRequired) { $lines += '系统需要重启才能完成安装（本工具已经重新上锁）。' }
    else { $lines += '不需要重启。' }
    if ($r.Missing) {
        $missing = @($r.Missing)
        if ($missing.Count -gt 0) { $lines += ('未找到的更新: ' + ($missing -join '; ')) }
    }
    foreach ($d in @($r.Details)) {
        if ($d) { $lines += ([string]$d.Title + ' -> ' + [string]$d.Text) }
    }
    if ($pendingAutoRestart) {
        $lockState = ''
        try { $lockState = Get-OverallState } catch { }
        if (Test-UpdateAutoRestartNeeded -InstallResult $r -Requested $true -LockState $lockState) {
            try {
                Start-Process -FilePath 'shutdown.exe' -ArgumentList (Get-UpdateAutoRestartArguments) -WindowStyle Hidden -ErrorAction Stop
                $lines += '已计划在 60 秒后自动重启（需要取消时，请在命令行运行 shutdown /a）。'
                Write-AppLog '已安排 60 秒后自动重启。'
            } catch {
                $lines += ('自动重启安排失败: ' + $_.Exception.Message)
                Write-AppLog ('自动重启安排失败: ' + $_.Exception.Message) 'ERROR'
            }
        } elseif ($r.RebootRequired) {
            $lines += '已勾选自动重启，但本次未自动重启（需要安装完全成功且系统已重新上锁）。'
        }
    }
    Show-UiMessage ($lines -join [Environment]::NewLine) '更新结果'
}

function Check-UiJob {
    if (-not $script:Job) { return }
    $state = $script:Job.State
    if ($state -eq 'Completed' -or $state -eq 'Failed') {
        $job = $script:Job
        $kind = $script:JobKind
        $script:Job = $null
        $script:JobKind = ''
        $jobErrors = @()
        try { Receive-Job -Job $job -ErrorAction SilentlyContinue -ErrorVariable jobErrors | Out-Null } catch { }
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
        $status = $null
        if (Test-Path -LiteralPath $script:JobStatusFile) {
            try { $status = Get-Content -LiteralPath $script:JobStatusFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
        }
        Set-UiBusy -Busy $false
        Update-UiState
        if (-not $status -or -not $status.Ok) {
            $msg = '后台任务失败。'
            if ($status -and $status.Error) { $msg = [string]$status.Error }
            elseif ($jobErrors.Count -gt 0) { $msg = [string]$jobErrors[0] }
            $script:PendingAutoRestart = $false
            Show-UiMessage $msg 'WinUpdateLock' 'Error'
            return
        }
        switch ($kind) {
            'query' { Invoke-UpdateQueryResult }
            'install' { Show-InstallResult }
            default {
                if (-not $script:Form.Visible -and $script:Tray) {
                    $st = Get-OverallState
                    $tip = '操作完成。'
                    if ($st -eq 'Locked') { $tip = 'Windows 更新已锁定。' }
                    elseif ($st -eq 'Unlocked') { $tip = 'Windows 更新已解锁（永久）。' }
                    $script:Tray.BalloonTipTitle = 'WinUpdateLock'
                    $script:Tray.BalloonTipText = $tip
                    $script:Tray.ShowBalloonTip(1500)
                }
            }
        }
    }
}

function Start-UpdateQuery {
    $script:PendingAutoRestart = $false
    Remove-Item -LiteralPath $script:QueryFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'query' -BusyText '正在解锁并查询 Windows 更新，请稍候...' -Arguments @($script:CorePath, $script:JobStatusFile, $script:QueryFile) -JobScript {
        param($corePath, $statusFile, $queryFile)
        $ok = $false
        $err = ''
        try {
            . $corePath
            Register-UpdateWatchdog -Minutes $script:UpdateWatchdogMinutes
            Enter-UpdateMode
            Clear-PauseSettings
            try { Start-Service -Name 'wuauserv' -ErrorAction Stop } catch { }
            $info = Get-PendingUpdateInfo -IncludeFeatureUpdates
            $info | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $queryFile -Encoding UTF8
            if (@($info.Items).Count -eq 0) {
                if ((Get-OverallState) -ne 'Locked') { Invoke-Lock }
            }
            $ok = $true
        } catch {
            $err = [string]$_.Exception.Message
            try { if ((Get-OverallState) -ne 'Locked') { Invoke-Lock } } catch { }
        }
        [ordered]@{ Ok = $ok; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Start-RelockJob {
    if ($script:Busy) { return }
    Start-UiJob -Kind 'relock' -BusyText '正在重新上锁...' -Arguments @($script:CorePath, $script:JobStatusFile) -JobScript {
        param($corePath, $statusFile)
        $err = ''
        try {
            . $corePath
            if ((Get-OverallState) -ne 'Locked') { Invoke-Lock }
        } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Invoke-LockFromUi {
    if ($script:Busy -or $script:SelDialog) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show('锁定 Windows 更新？' + [Environment]::NewLine + '会备份当前状态并立即停止更新功能。', 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Start-UiJob -Kind 'lock' -BusyText '正在锁定 Windows 更新...' -Arguments @($script:CorePath, $script:JobStatusFile, 'lock') -JobScript {
        param($corePath, $statusFile, $action)
        $err = ''
        try { . $corePath; Invoke-Lock } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Invoke-UnlockFromUi {
    if ($script:Busy -or $script:SelDialog) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show('永久解锁？' + [Environment]::NewLine + '系统会恢复自动更新；以后需要手动再点“锁定更新”。', 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Start-UiJob -Kind 'unlock' -BusyText '正在解锁 Windows 更新...' -Arguments @($script:CorePath, $script:JobStatusFile, 'unlock') -JobScript {
        param($corePath, $statusFile, $action)
        $err = ''
        try { . $corePath; Invoke-Unlock } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Show-ShortcutHelp {
    $lines = @(
        'WinUpdateLock 快捷键',
        '',
        'F1            显示此帮助',
        'F5            刷新状态',
        'F6            锁状态自检',
        'F7            开启/关闭每月更新提醒',
        'F8            设置...',
        'Ctrl+E        我要更新...',
        'Ctrl+L        锁定更新',
        'Ctrl+U        永久解锁',
        'Ctrl+Shift+U  检查软件更新',
        '',
        '“更多...”菜单中还有：设置、锁状态自检、每月更新提醒、卸载 WinUpdateLock。'
    )
    Show-UiMessage ($lines -join [Environment]::NewLine) 'WinUpdateLock - 快捷键' 'Information'
}

function Open-SettingsDialog {
    if ($script:Busy -or $script:SelDialog -or $script:SettingsDialog) { return }
    Show-SettingsDialog
}

function Update-SettingsLauncherHint {
    $c = $script:SettingsUiControls
    if (-not $c) { return }
    if ($c.LauncherNone.Checked) {
        $c.LauncherPathLabel.Text = '保存后不会在桌面创建启动器；本程序创建的桌面启动器会被移除。'
        return
    }
    $location = 'currentUser'
    if ($c.LauncherPublic.Checked) { $location = 'public' }
    try {
        $path = Get-UpdateDesktopLauncherPath -Location $location
        $c.LauncherPathLabel.Text = '保存后创建/更新: ' + $path
    } catch {
        $c.LauncherPathLabel.Text = ('无法确定桌面路径: ' + $_.Exception.Message)
    }
}

function Show-SettingsDialog {
    $settings = $script:Settings
    if (-not $settings) { try { $settings = Read-AppSettings } catch { $settings = Get-DefaultAppSettings } }
    $script:SettingsDialog = New-Object System.Windows.Forms.Form
    $dlg = $script:SettingsDialog
    $dlg.Text = 'WinUpdateLock 设置'
    $dlg.ClientSize = New-Object System.Drawing.Size(640, 620)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
    $dlg.Font = Get-UiFont 9.5
    $dlg.Icon = $script:AppIcon
    $controls = @{}
    $script:SettingsUiControls = $controls

    $info = New-Object System.Windows.Forms.Label
    $info.Text = '设置保存在 ' + $script:SettingsFile + '。保存后立即生效。'
    $info.Location = New-Object System.Drawing.Point(20, 14)
    $info.AutoSize = $true
    $info.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $dlg.Controls.Add($info)

    $startupGroup = New-Object System.Windows.Forms.GroupBox
    $startupGroup.Text = '启动与后台'
    $startupGroup.Location = New-Object System.Drawing.Point(16, 42)
    $startupGroup.Size = New-Object System.Drawing.Size(608, 156)
    $startupGroup.BackColor = [System.Drawing.Color]::White
    $dlg.Controls.Add($startupGroup)

    $startupCheck = New-Object System.Windows.Forms.CheckBox
    $startupCheck.Name = 'StartupCheck'
    $startupCheck.Text = '登录 Windows 时启动到托盘'
    $startupCheck.Location = New-Object System.Drawing.Point(16, 26)
    $startupCheck.AutoSize = $true
    try { $startupCheck.Checked = [bool](Test-UpdateStartupEnabled) } catch { }
    $startupGroup.Controls.Add($startupCheck)
    $controls.StartupCheck = $startupCheck

    $startupDesc = New-Object System.Windows.Forms.Label
    $startupDesc.Text = '创建登录计划任务 WinUpdateLock-Startup，以管理员权限在托盘中启动（不弹出主窗口）。下次登录生效。'
    $startupDesc.Location = New-Object System.Drawing.Point(34, 50)
    $startupDesc.AutoSize = $true
    $startupDesc.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $startupDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $startupGroup.Controls.Add($startupDesc)

    $closeTrayCheck = New-Object System.Windows.Forms.CheckBox
    $closeTrayCheck.Name = 'CloseTrayCheck'
    $closeTrayCheck.Text = '关闭主窗口时最小化到托盘（而不是退出）'
    $closeTrayCheck.Location = New-Object System.Drawing.Point(16, 84)
    $closeTrayCheck.AutoSize = $true
    try { $closeTrayCheck.Checked = [bool]$settings.CloseToTray } catch { }
    $startupGroup.Controls.Add($closeTrayCheck)
    $controls.CloseTrayCheck = $closeTrayCheck

    $closeTrayDesc = New-Object System.Windows.Forms.Label
    $closeTrayDesc.Text = '托盘菜单中的“退出”仍会完全退出程序；更新锁定状态在后台保持不变。'
    $closeTrayDesc.Location = New-Object System.Drawing.Point(34, 108)
    $closeTrayDesc.AutoSize = $true
    $closeTrayDesc.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $closeTrayDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $startupGroup.Controls.Add($closeTrayDesc)

    $launcherGroup = New-Object System.Windows.Forms.GroupBox
    $launcherGroup.Text = '桌面启动器'
    $launcherGroup.Location = New-Object System.Drawing.Point(16, 208)
    $launcherGroup.Size = New-Object System.Drawing.Size(608, 190)
    $launcherGroup.BackColor = [System.Drawing.Color]::White
    $dlg.Controls.Add($launcherGroup)

    $launcherDesc = New-Object System.Windows.Forms.Label
    $launcherDesc.Text = '桌面启动器指向本程序的图形界面并使用程序图标。切换位置时，会删除另一位置由本程序创建的启动器。'
    $launcherDesc.Location = New-Object System.Drawing.Point(16, 22)
    $launcherDesc.AutoSize = $true
    $launcherDesc.MaximumSize = New-Object System.Drawing.Size(560, 0)
    $launcherDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $launcherGroup.Controls.Add($launcherDesc)

    $launcherNone = New-Object System.Windows.Forms.RadioButton
    $launcherNone.Name = 'LauncherNone'
    $launcherNone.Text = '不创建'
    $launcherNone.Location = New-Object System.Drawing.Point(16, 56)
    $launcherNone.AutoSize = $true
    $launcherGroup.Controls.Add($launcherNone)
    $controls.LauncherNone = $launcherNone

    $launcherCurrent = New-Object System.Windows.Forms.RadioButton
    $launcherCurrent.Name = 'LauncherCurrent'
    $launcherCurrent.Text = '当前用户桌面'
    $launcherCurrent.Location = New-Object System.Drawing.Point(16, 84)
    $launcherCurrent.AutoSize = $true
    $launcherGroup.Controls.Add($launcherCurrent)
    $controls.LauncherCurrent = $launcherCurrent

    $launcherPublic = New-Object System.Windows.Forms.RadioButton
    $launcherPublic.Name = 'LauncherPublic'
    $launcherPublic.Text = '公共桌面（所有用户）'
    $launcherPublic.Location = New-Object System.Drawing.Point(16, 112)
    $launcherPublic.AutoSize = $true
    $launcherGroup.Controls.Add($launcherPublic)
    $controls.LauncherPublic = $launcherPublic

    $launcherPathLabel = New-Object System.Windows.Forms.Label
    $launcherPathLabel.Name = 'LauncherPathLabel'
    $launcherPathLabel.Text = ''
    $launcherPathLabel.Location = New-Object System.Drawing.Point(34, 142)
    $launcherPathLabel.AutoSize = $true
    $launcherPathLabel.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $launcherPathLabel.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $launcherGroup.Controls.Add($launcherPathLabel)
    $controls.LauncherPathLabel = $launcherPathLabel

    $launcherLocation = 'none'
    try { $launcherLocation = Get-UpdateDesktopLauncherLocation } catch { }
    if ($launcherLocation -eq 'currentUser') { $launcherCurrent.Checked = $true }
    elseif ($launcherLocation -eq 'public') { $launcherPublic.Checked = $true }
    else { $launcherNone.Checked = $true }
    $launcherNone.Add_CheckedChanged({ Update-SettingsLauncherHint })
    $launcherCurrent.Add_CheckedChanged({ Update-SettingsLauncherHint })
    $launcherPublic.Add_CheckedChanged({ Update-SettingsLauncherHint })

    $reminderGroup = New-Object System.Windows.Forms.GroupBox
    $reminderGroup.Text = '每月更新提醒'
    $reminderGroup.Location = New-Object System.Drawing.Point(16, 408)
    $reminderGroup.Size = New-Object System.Drawing.Size(608, 152)
    $reminderGroup.BackColor = [System.Drawing.Color]::White
    $dlg.Controls.Add($reminderGroup)

    $reminderCheck = New-Object System.Windows.Forms.CheckBox
    $reminderCheck.Name = 'ReminderCheck'
    $reminderCheck.Text = '启用每月更新提醒'
    $reminderCheck.Location = New-Object System.Drawing.Point(16, 26)
    $reminderCheck.AutoSize = $true
    try { $reminderCheck.Checked = [bool](Test-UpdateReminderEnabled) } catch { }
    $reminderGroup.Controls.Add($reminderCheck)
    $controls.ReminderCheck = $reminderCheck

    $dayLabel = New-Object System.Windows.Forms.Label
    $dayLabel.Text = '每月'
    $dayLabel.Location = New-Object System.Drawing.Point(34, 64)
    $dayLabel.AutoSize = $true
    $reminderGroup.Controls.Add($dayLabel)

    $reminderDay = New-Object System.Windows.Forms.NumericUpDown
    $reminderDay.Name = 'ReminderDay'
    $reminderDay.Minimum = 1
    $reminderDay.Maximum = 28
    $reminderDay.Value = [decimal][int]$settings.ReminderDay
    $reminderDay.Location = New-Object System.Drawing.Point(74, 60)
    $reminderDay.Size = New-Object System.Drawing.Size(60, 25)
    $reminderGroup.Controls.Add($reminderDay)
    $controls.ReminderDay = $reminderDay

    $daySuffix = New-Object System.Windows.Forms.Label
    $daySuffix.Text = '日'
    $daySuffix.Location = New-Object System.Drawing.Point(140, 64)
    $daySuffix.AutoSize = $true
    $reminderGroup.Controls.Add($daySuffix)

    $timeLabel = New-Object System.Windows.Forms.Label
    $timeLabel.Text = '时间'
    $timeLabel.Location = New-Object System.Drawing.Point(182, 64)
    $timeLabel.AutoSize = $true
    $reminderGroup.Controls.Add($timeLabel)

    $reminderTime = New-Object System.Windows.Forms.DateTimePicker
    $reminderTime.Name = 'ReminderTime'
    $reminderTime.Format = [System.Windows.Forms.DateTimePickerFormat]::Custom
    $reminderTime.CustomFormat = 'HH:mm'
    $reminderTime.ShowUpDown = $true
    $reminderTime.Location = New-Object System.Drawing.Point(222, 58)
    $reminderTime.Size = New-Object System.Drawing.Size(90, 25)
    $timeValue = '10:00'
    try { $timeValue = ConvertTo-UpdateReminderTime -Time ([string]$settings.ReminderTime) } catch { }
    $timeParts = $timeValue.Split(':')
    $reminderTime.Value = (Get-Date).Date.AddHours([int]$timeParts[0]).AddMinutes([int]$timeParts[1])
    $reminderGroup.Controls.Add($reminderTime)
    $controls.ReminderTime = $reminderTime

    $reminderDesc = New-Object System.Windows.Forms.Label
    $reminderDesc.Text = '提醒由计划任务 WinUpdateLock-Reminder 运行；窗口会显示锁状态自检结果，不会自动安装更新或改变锁定状态。'
    $reminderDesc.Location = New-Object System.Drawing.Point(34, 100)
    $reminderDesc.AutoSize = $true
    $reminderDesc.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $reminderDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $reminderGroup.Controls.Add($reminderDesc)

    $reminderCheck.Add_CheckedChanged({
        $c = $script:SettingsUiControls
        if (-not $c) { return }
        $c.ReminderDay.Enabled = $c.ReminderCheck.Checked
        $c.ReminderTime.Enabled = $c.ReminderCheck.Checked
    })
    $reminderDay.Enabled = $reminderCheck.Checked
    $reminderTime.Enabled = $reminderCheck.Checked

    $dataBtn = New-Object System.Windows.Forms.Button
    $dataBtn.Name = 'SettingsDataHistory'
    $dataBtn.Text = '数据与历史...'
    $dataBtn.Location = New-Object System.Drawing.Point(20, 570)
    $dataBtn.Size = New-Object System.Drawing.Size(128, 32)
    $dataBtn.FlatStyle = 'Flat'
    $dataBtn.Add_Click({ Show-DataHistoryDialog })
    $dlg.Controls.Add($dataBtn)

    $saveBtn = New-Object System.Windows.Forms.Button
    $saveBtn.Name = 'SettingsSave'
    $saveBtn.Text = '保存'
    $saveBtn.Location = New-Object System.Drawing.Point(446, 570)
    $saveBtn.Size = New-Object System.Drawing.Size(84, 32)
    $saveBtn.FlatStyle = 'Flat'

    $cancelBtn = New-Object System.Windows.Forms.Button
    $cancelBtn.Name = 'SettingsCancel'
    $cancelBtn.Text = '取消'
    $cancelBtn.Location = New-Object System.Drawing.Point(538, 570)
    $cancelBtn.Size = New-Object System.Drawing.Size(84, 32)
    $cancelBtn.FlatStyle = 'Flat'
    $cancelBtn.Add_Click({
        if ($script:SettingsDialog) {
            $script:SettingsDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $script:SettingsDialog.Close()
        }
    })
    $dlg.Controls.Add($cancelBtn)

    $saveBtn.Add_Click({
        $c = $script:SettingsUiControls
        if (-not $c) { return }
        $errors = New-Object System.Collections.Generic.List[string]
        $timeText = '10:00'
        try { $timeText = $c.ReminderTime.Value.ToString('HH:mm') } catch { $errors.Add('读取提醒时间失败: ' + $_.Exception.Message) }
        $dayNumber = [int]$c.ReminderDay.Value
        $desired = [pscustomobject]@{
            CloseToTray = [bool]$c.CloseTrayCheck.Checked
            ReminderDay = $dayNumber
            ReminderTime = $timeText
            LogDir = [string]$script:LogDir
        }
        $saved = $null
        $savedOk = $false
        try {
            $saved = Save-AppSettings -Settings $desired
            $savedOk = $true
        } catch { $errors.Add('保存设置文件失败: ' + $_.Exception.Message) }
        if ($savedOk) {
            $location = 'none'
            if ($c.LauncherCurrent.Checked) { $location = 'currentUser' }
            elseif ($c.LauncherPublic.Checked) { $location = 'public' }
            try { Set-UpdateDesktopLauncher -Location $location }
            catch { $errors.Add('桌面启动器: ' + $_.Exception.Message) }

            $startupDesired = [bool]$c.StartupCheck.Checked
            try {
                $startupCurrent = [bool](Test-UpdateStartupEnabled)
                if ($startupDesired -and -not $startupCurrent) { Enable-UpdateStartup }
                elseif (-not $startupDesired -and $startupCurrent) { Disable-UpdateStartup }
            } catch { $errors.Add('登录启动: ' + $_.Exception.Message) }

            $reminderDesired = [bool]$c.ReminderCheck.Checked
            try {
                if ($reminderDesired) { Enable-UpdateReminder -DayOfMonth $dayNumber -Time $timeText }
                else { Disable-UpdateReminder }
            } catch { $errors.Add('每月提醒: ' + $_.Exception.Message) }
        }
        if ($saved) {
            $script:Settings = $saved
            if ($saved.LogDir) {
                $script:LogDir = [string]$saved.LogDir
                $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
            }
            Update-LogPathUi
        } else { try { $script:Settings = Read-AppSettings } catch { } }
        if ($errors.Count -gt 0) {
            $message = $errors -join [Environment]::NewLine
            Show-UiMessage $message 'WinUpdateLock - 设置' 'Error'
            return
        }
        Write-AppLog '设置已保存。'
        try { Update-UiState } catch { }
        if ($script:SettingsDialog) {
            $script:SettingsDialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $script:SettingsDialog.Close()
        }
    })
    $dlg.Controls.Add($saveBtn)
    $dlg.AcceptButton = $saveBtn
    $dlg.CancelButton = $cancelBtn

    Update-SettingsLauncherHint
    [void]$dlg.ShowDialog($script:Form)
    try { $dlg.Dispose() } catch { }
    $script:SettingsDialog = $null
    $script:SettingsUiControls = $null
}

function Format-UpdateLogSize {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N2} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N1} KB' -f ($Bytes / 1KB)) }
    return ([string]$Bytes + ' B')
}

function Update-LogPathUi {
    if ($script:FooterLabel) {
        $script:FooterLabel.Text = 'v' + $script:Version + '   F1 快捷键   日志: ' + $script:LogFile
    }
}

function Update-DataHistoryUi {
    $c = $script:DataHistoryUiControls
    if (-not $c) { return }
    $summary = $null
    try { $summary = Get-UpdateLogSummary -Path $script:LogFile } catch { $summary = $null }
    $c.PathLabel.Text = [string]$script:LogDir
    if (-not $summary -or -not $summary.Exists) {
        $c.SummaryLabel.Text = '暂无已保存的历史。'
        $infoBytes = [long]0; $warnBytes = [long]0; $errorBytes = [long]0
        $c.ClearButton.Enabled = $false
    } else {
        $summaryText = '占用 ' + (Format-UpdateLogSize -Bytes $summary.TotalBytes)
        if ($summary.Earliest) { $summaryText += '，最早记录于 ' + $summary.Earliest.ToString('yyyy-MM-dd HH:mm') }
        $summaryText += '。'
        if ($summary.Error) { $summaryText += ' 读取警告: ' + $summary.Error }
        $c.SummaryLabel.Text = $summaryText
        $infoBytes = [long]$summary.InfoBytes
        $warnBytes = [long]$summary.WarnBytes
        $errorBytes = [long]$summary.ErrorBytes
        $c.ClearButton.Enabled = [bool]($summary.TotalBytes -gt 0)
    }
    $c.InfoLegend.Text = '■ 信息 ' + (Format-UpdateLogSize -Bytes $infoBytes)
    $c.WarnLegend.Text = '■ 警告 ' + (Format-UpdateLogSize -Bytes $warnBytes)
    $c.ErrorLegend.Text = '■ 错误 ' + (Format-UpdateLogSize -Bytes $errorBytes)
    $barWidth = 560
    $total = [double]($infoBytes + $warnBytes + $errorBytes)
    if ($total -le 0) {
        $c.BarInfo.Visible = $false
        $c.BarWarn.Visible = $false
        $c.BarError.Visible = $false
        return
    }
    $infoWidth = [int][math]::Round($barWidth * $infoBytes / $total)
    $warnWidth = [int][math]::Round($barWidth * $warnBytes / $total)
    $errorWidth = [int][math]::Round($barWidth * $errorBytes / $total)
    if ($infoBytes -gt 0 -and $infoWidth -lt 1) { $infoWidth = 1 }
    if ($warnBytes -gt 0 -and $warnWidth -lt 1) { $warnWidth = 1 }
    if ($errorBytes -gt 0 -and $errorWidth -lt 1) { $errorWidth = 1 }
    $x = 16
    $c.BarInfo.Location = New-Object System.Drawing.Point($x, 64)
    $c.BarInfo.Size = New-Object System.Drawing.Size($infoWidth, 10)
    $c.BarInfo.Visible = [bool]($infoWidth -gt 0)
    $x += $infoWidth
    $c.BarWarn.Location = New-Object System.Drawing.Point($x, 64)
    $c.BarWarn.Size = New-Object System.Drawing.Size($warnWidth, 10)
    $c.BarWarn.Visible = [bool]($warnWidth -gt 0)
    $x += $warnWidth
    $c.BarError.Location = New-Object System.Drawing.Point($x, 64)
    $c.BarError.Size = New-Object System.Drawing.Size($errorWidth, 10)
    $c.BarError.Visible = [bool]($errorWidth -gt 0)
}

function Show-DataHistoryDialog {
    if ($script:Busy) { return }
    if ($script:DataHistoryDialog) { return }
    $dlg = New-Object System.Windows.Forms.Form
    $script:DataHistoryDialog = $dlg
    $dlg.Text = 'WinUpdateLock 数据与历史'
    $dlg.ClientSize = New-Object System.Drawing.Size(640, 392)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
    $dlg.Font = Get-UiFont 9.5
    $dlg.Icon = $script:AppIcon

    $info = New-Object System.Windows.Forms.Label
    $info.Text = '数据与历史 — 以下操作会立即生效。'
    $info.Location = New-Object System.Drawing.Point(20, 14)
    $info.AutoSize = $true
    $info.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $dlg.Controls.Add($info)

    $locationGroup = New-Object System.Windows.Forms.GroupBox
    $locationGroup.Text = '保存位置'
    $locationGroup.Location = New-Object System.Drawing.Point(16, 42)
    $locationGroup.Size = New-Object System.Drawing.Size(608, 120)
    $locationGroup.BackColor = [System.Drawing.Color]::White
    $dlg.Controls.Add($locationGroup)

    $pathLabel = New-Object System.Windows.Forms.Label
    $pathLabel.Name = 'HistoryPathLabel'
    $pathLabel.Text = ''
    $pathLabel.Location = New-Object System.Drawing.Point(16, 32)
    $pathLabel.Size = New-Object System.Drawing.Size(318, 38)
    $pathLabel.AutoEllipsis = $true
    $pathLabel.ForeColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
    $locationGroup.Controls.Add($pathLabel)

    $openBtn = New-Object System.Windows.Forms.Button
    $openBtn.Name = 'HistoryOpen'
    $openBtn.Text = '打开'
    $openBtn.Location = New-Object System.Drawing.Point(346, 24)
    $openBtn.Size = New-Object System.Drawing.Size(58, 28)
    $openBtn.FlatStyle = 'Flat'
    $locationGroup.Controls.Add($openBtn)

    $changeBtn = New-Object System.Windows.Forms.Button
    $changeBtn.Name = 'HistoryChange'
    $changeBtn.Text = '更改...'
    $changeBtn.Location = New-Object System.Drawing.Point(410, 24)
    $changeBtn.Size = New-Object System.Drawing.Size(72, 28)
    $changeBtn.FlatStyle = 'Flat'
    $locationGroup.Controls.Add($changeBtn)

    $resetBtn = New-Object System.Windows.Forms.Button
    $resetBtn.Name = 'HistoryReset'
    $resetBtn.Text = '恢复默认'
    $resetBtn.Location = New-Object System.Drawing.Point(488, 24)
    $resetBtn.Size = New-Object System.Drawing.Size(86, 28)
    $resetBtn.FlatStyle = 'Flat'
    $locationGroup.Controls.Add($resetBtn)

    $locationDesc = New-Object System.Windows.Forms.Label
    $locationDesc.Text = '保存位置决定操作日志 update-lock.log 的存放目录；更改或恢复默认时会把现有日志一起移动。'
    $locationDesc.Location = New-Object System.Drawing.Point(16, 82)
    $locationDesc.AutoSize = $true
    $locationDesc.MaximumSize = New-Object System.Drawing.Size(570, 0)
    $locationDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $locationGroup.Controls.Add($locationDesc)

    $historyGroup = New-Object System.Windows.Forms.GroupBox
    $historyGroup.Text = '已保存的历史'
    $historyGroup.Location = New-Object System.Drawing.Point(16, 174)
    $historyGroup.Size = New-Object System.Drawing.Size(608, 160)
    $historyGroup.BackColor = [System.Drawing.Color]::White
    $dlg.Controls.Add($historyGroup)

    $summaryLabel = New-Object System.Windows.Forms.Label
    $summaryLabel.Name = 'HistorySummary'
    $summaryLabel.Text = ''
    $summaryLabel.Location = New-Object System.Drawing.Point(16, 30)
    $summaryLabel.AutoSize = $true
    $summaryLabel.MaximumSize = New-Object System.Drawing.Size(470, 0)
    $historyGroup.Controls.Add($summaryLabel)

    $clearBtn = New-Object System.Windows.Forms.Button
    $clearBtn.Name = 'HistoryClear'
    $clearBtn.Text = '清除'
    $clearBtn.Location = New-Object System.Drawing.Point(518, 22)
    $clearBtn.Size = New-Object System.Drawing.Size(66, 28)
    $clearBtn.FlatStyle = 'Flat'
    $historyGroup.Controls.Add($clearBtn)

    $colorInfo = [System.Drawing.Color]::FromArgb(37, 99, 235)
    $colorWarn = [System.Drawing.Color]::FromArgb(124, 58, 237)
    $colorError = [System.Drawing.Color]::FromArgb(180, 83, 9)

    $barInfo = New-Object System.Windows.Forms.Panel
    $barInfo.Location = New-Object System.Drawing.Point(16, 64)
    $barInfo.Size = New-Object System.Drawing.Size(0, 10)
    $barInfo.BackColor = $colorInfo
    $historyGroup.Controls.Add($barInfo)
    $barWarn = New-Object System.Windows.Forms.Panel
    $barWarn.Location = New-Object System.Drawing.Point(16, 64)
    $barWarn.Size = New-Object System.Drawing.Size(0, 10)
    $barWarn.BackColor = $colorWarn
    $historyGroup.Controls.Add($barWarn)
    $barError = New-Object System.Windows.Forms.Panel
    $barError.Location = New-Object System.Drawing.Point(16, 64)
    $barError.Size = New-Object System.Drawing.Size(0, 10)
    $barError.BackColor = $colorError
    $historyGroup.Controls.Add($barError)

    $infoLegend = New-Object System.Windows.Forms.Label
    $infoLegend.Location = New-Object System.Drawing.Point(16, 84)
    $infoLegend.AutoSize = $true
    $infoLegend.ForeColor = $colorInfo
    $historyGroup.Controls.Add($infoLegend)
    $warnLegend = New-Object System.Windows.Forms.Label
    $warnLegend.Location = New-Object System.Drawing.Point(180, 84)
    $warnLegend.AutoSize = $true
    $warnLegend.ForeColor = $colorWarn
    $historyGroup.Controls.Add($warnLegend)
    $errorLegend = New-Object System.Windows.Forms.Label
    $errorLegend.Location = New-Object System.Drawing.Point(344, 84)
    $errorLegend.AutoSize = $true
    $errorLegend.ForeColor = $colorError
    $historyGroup.Controls.Add($errorLegend)

    $historyDesc = New-Object System.Windows.Forms.Label
    $historyDesc.Text = '操作历史来自 update-lock.log；清除只删除日志文件，不会影响 Windows 更新备份、设置文件或锁定状态。'
    $historyDesc.Location = New-Object System.Drawing.Point(16, 112)
    $historyDesc.AutoSize = $true
    $historyDesc.MaximumSize = New-Object System.Drawing.Size(570, 0)
    $historyDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $historyGroup.Controls.Add($historyDesc)

    $closeBtn = New-Object System.Windows.Forms.Button
    $closeBtn.Name = 'HistoryClose'
    $closeBtn.Text = '关闭'
    $closeBtn.Location = New-Object System.Drawing.Point(532, 346)
    $closeBtn.Size = New-Object System.Drawing.Size(84, 32)
    $closeBtn.FlatStyle = 'Flat'
    $dlg.Controls.Add($closeBtn)
    $dlg.CancelButton = $closeBtn

    $script:DataHistoryUiControls = @{
        PathLabel = $pathLabel
        SummaryLabel = $summaryLabel
        ClearButton = $clearBtn
        OpenButton = $openBtn
        ChangeButton = $changeBtn
        ResetButton = $resetBtn
        BarInfo = $barInfo
        BarWarn = $barWarn
        BarError = $barError
        InfoLegend = $infoLegend
        WarnLegend = $warnLegend
        ErrorLegend = $errorLegend
    }

    $openBtn.Add_Click({
        try {
            if (-not (Test-Path -LiteralPath $script:LogDir)) { New-Item -ItemType Directory -Force -Path $script:LogDir | Out-Null }
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $script:LogDir + '"')
        } catch { Show-UiMessage ('打开保存位置失败: ' + $_.Exception.Message) 'WinUpdateLock - 数据与历史' 'Error' }
    })

    $changeBtn.Add_Click({
        $folderDlg = New-Object System.Windows.Forms.FolderBrowserDialog
        try {
            $folderDlg.Description = '选择 WinUpdateLock 操作历史的保存位置'
            $folderDlg.SelectedPath = $script:LogDir
            $folderDlg.ShowNewFolderButton = $true
            if ($folderDlg.ShowDialog($script:DataHistoryDialog) -ne [System.Windows.Forms.DialogResult]::OK) { return }
            $newDir = [string]$folderDlg.SelectedPath
            if (-not $newDir -or $newDir.Equals($script:LogDir, [System.StringComparison]::OrdinalIgnoreCase)) { return }
            try {
                $saved = Set-UpdateLogDirectory -NewDir $newDir
                $script:Settings = $saved
                Write-AppLog ('已更改操作历史保存位置: ' + $saved.LogDir)
                Update-LogPathUi
                try { Update-UiState } catch { }
                Update-DataHistoryUi
            } catch { Show-UiMessage ('更改保存位置失败: ' + $_.Exception.Message) 'WinUpdateLock - 数据与历史' 'Error' }
        } finally { try { $folderDlg.Dispose() } catch { } }
    })

    $resetBtn.Add_Click({
        try {
            $defaultDir = $script:DataDir
            if ([string]$script:LogDir -ne $defaultDir) {
                $saved = Set-UpdateLogDirectory -NewDir $defaultDir
                $script:Settings = $saved
                Write-AppLog ('已恢复默认操作历史保存位置: ' + $saved.LogDir)
                Update-LogPathUi
                try { Update-UiState } catch { }
                Update-DataHistoryUi
            }
        } catch { Show-UiMessage ('恢复默认保存位置失败: ' + $_.Exception.Message) 'WinUpdateLock - 数据与历史' 'Error' }
    })

    $clearBtn.Add_Click({
        if (-not $script:LogFile -or -not (Test-Path -LiteralPath $script:LogFile -PathType Leaf)) { Update-DataHistoryUi; return }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            ('清除已保存的操作历史？' + [Environment]::NewLine + [Environment]::NewLine + '将删除日志文件：' + [Environment]::NewLine + $script:LogFile + [Environment]::NewLine + [Environment]::NewLine + 'Windows 更新备份、设置文件和锁定状态不会受影响。此操作不可撤销。'),
            'WinUpdateLock - 数据与历史',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        try {
            Clear-UpdateLogFile -Path $script:LogFile
            try { Update-UiState } catch { }
            Update-DataHistoryUi
        } catch { Show-UiMessage ('清除操作历史失败: ' + $_.Exception.Message) 'WinUpdateLock - 数据与历史' 'Error' }
    })

    $closeBtn.Add_Click({
        if ($script:DataHistoryDialog) {
            $script:DataHistoryDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $script:DataHistoryDialog.Close()
        }
    })

    Update-DataHistoryUi
    try {
        if ($script:SettingsDialog) { [void]$dlg.ShowDialog($script:SettingsDialog) }
        else { [void]$dlg.ShowDialog($script:Form) }
    } finally {
        try { $dlg.Dispose() } catch { }
        $script:DataHistoryDialog = $null
        $script:DataHistoryUiControls = $null
    }
}

function Invoke-LockSelfCheckFromUi {
    if ($script:Busy -or $script:SelDialog) { return }
    $r = $null
    try {
        $script:Form.UseWaitCursor = $true
        $r = Get-LockSelfCheck
    } catch {
        Show-UiMessage ('锁状态自检失败: ' + $_.Exception.Message) 'WinUpdateLock - 锁状态自检' 'Error'
        return
    } finally {
        $script:Form.UseWaitCursor = $false
    }
    if (-not $r) { return }
    $lines = @()
    $lines += ('当前状态: ' + $r.State)
    if ($r.Healthy) {
        $lines += '自检通过：服务、更新任务、策略、服务键 ACL 和备份均正常。'
    } else {
        $lines += ('发现 ' + [int]$r.IssueCount + ' 个问题：')
        foreach ($issue in @($r.Issues)) { $lines += (' - ' + [string]$issue) }
        $lines += ''
        $lines += '如需恢复锁定，请点击主窗口的“锁定更新”。'
    }
    $icon = 'Information'
    if (-not $r.Healthy) { $icon = 'Warning' }
    Show-UiMessage ($lines -join [Environment]::NewLine) 'WinUpdateLock - 锁状态自检' $icon
}

function Invoke-ToggleReminderFromUi {
    if ($script:Busy -or $script:SelDialog) { return }
    $enabled = $false
    try { $enabled = Test-UpdateReminderEnabled } catch { }
    if ($enabled) {
        $ans = [System.Windows.Forms.MessageBox]::Show('关闭每月更新提醒？' + [Environment]::NewLine + '将删除 WinUpdateLock-Reminder 计划任务。', 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        try {
            Disable-UpdateReminder
            Show-UiMessage '已关闭每月更新提醒。下一次提醒不会再出现。' 'WinUpdateLock - 每月更新提醒' 'Information'
        } catch {
            Show-UiMessage ('关闭每月更新提醒失败: ' + $_.Exception.Message) 'WinUpdateLock - 每月更新提醒' 'Error'
        }
    } else {
        $reminderDay = 1
        $reminderTime = '10:00'
        if ($script:Settings) { $reminderDay = [int]$script:Settings.ReminderDay; $reminderTime = [string]$script:Settings.ReminderTime }
        $ans = [System.Windows.Forms.MessageBox]::Show('开启每月更新提醒？' + [Environment]::NewLine + '将创建 WinUpdateLock-Reminder 计划任务，每月 ' + $reminderDay + ' 日 ' + $reminderTime + ' 提醒你检查 Windows 更新（需要登录 Windows 时才会显示）。' + [Environment]::NewLine + '提醒中也会显示锁状态自检结果；时间可在“设置...”中修改。', 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        try {
            Enable-UpdateReminder -DayOfMonth $reminderDay -Time $reminderTime
            Show-UiMessage ('已开启每月更新提醒：每月 ' + $reminderDay + ' 日 ' + $reminderTime + '（需要登录 Windows 时才会显示）。') 'WinUpdateLock - 每月更新提醒' 'Information'
        } catch {
            Show-UiMessage ('开启每月更新提醒失败: ' + $_.Exception.Message) 'WinUpdateLock - 每月更新提醒' 'Error'
        }
    }
    Update-UiState
}

function Show-MoreMenu {
    if (-not $script:MoreLink) { return }
    if ($script:MoreMenu) {
        try { $script:MoreMenu.Dispose() } catch { }
    }
    $script:MoreMenu = New-Object System.Windows.Forms.ContextMenuStrip
    $checkItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $checkItem.Text = '检查软件更新'
    $checkItem.ShortcutKeyDisplayString = 'Ctrl+Shift+U'
    $checkItem.Add_Click({ Invoke-CheckAppUpdateFromUi })
    [void]$script:MoreMenu.Items.Add($checkItem)
    $keysItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $keysItem.Text = '快捷键'
    $keysItem.ShortcutKeyDisplayString = 'F1'
    $keysItem.Add_Click({ Show-ShortcutHelp })
    [void]$script:MoreMenu.Items.Add($keysItem)
    $settingsItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $settingsItem.Text = '设置...'
    $settingsItem.ShortcutKeyDisplayString = 'F8'
    $settingsItem.Add_Click({ Open-SettingsDialog })
    [void]$script:MoreMenu.Items.Add($settingsItem)
    $selfCheckItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $selfCheckItem.Text = '锁状态自检'
    $selfCheckItem.Add_Click({ Invoke-LockSelfCheckFromUi })
    [void]$script:MoreMenu.Items.Add($selfCheckItem)
    $reminderEnabled = $false
    try { $reminderEnabled = Test-UpdateReminderEnabled } catch { }
    $reminderItem = New-Object System.Windows.Forms.ToolStripMenuItem
    if ($reminderEnabled) { $reminderItem.Text = '每月更新提醒：已开启（点击关闭）' }
    else { $reminderItem.Text = '每月更新提醒：未开启（点击开启）' }
    $reminderItem.Add_Click({ Invoke-ToggleReminderFromUi })
    [void]$script:MoreMenu.Items.Add($reminderItem)
    [void]$script:MoreMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $uninstallItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $uninstallItem.Text = '卸载 WinUpdateLock...'
    $uninstallItem.Add_Click({ Invoke-UninstallFromUi })
    [void]$script:MoreMenu.Items.Add($uninstallItem)
    [void]$script:MoreMenu.Show($script:MoreLink, (New-Object System.Drawing.Point(0, $script:MoreLink.Height)))
}

function Send-UpdateBalloon {
    param([string]$Text)
    if ($script:Tray) {
        try {
            $script:Tray.BalloonTipTitle = 'WinUpdateLock - 软件更新'
            $script:Tray.BalloonTipText = $Text
            $script:Tray.ShowBalloonTip(4000)
        } catch { }
    }
}

function Show-AppUpdateNotice {
    param(
        [string]$TitleText,
        [string]$MessageText,
        [string]$Url,
        [switch]$OfferUpdate,
        [string]$Notes = ''
    )
    Show-MainWindow
    $script:UpdateNoticeDialog = New-Object System.Windows.Forms.Form
    $dlg = $script:UpdateNoticeDialog
    $dlg.Text = $TitleText
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = [System.Drawing.Color]::FromArgb(247, 249, 252)
    $dlg.Font = Get-UiFont 9.5
    $script:UpdateNoticeUrl = $Url
    $script:UpdateNoticeResult = 'close'
    $hasNotes = -not [string]::IsNullOrWhiteSpace($Notes)
    $clientHeight = 330
    $messageHeight = 145
    $notesCaptionY = 130
    $notesBoxY = 152
    $notesBoxHeight = 180
    $urlCaptionY = 170
    $urlBoxY = 192
    $buttonY = 274
    if ($hasNotes) {
        $clientHeight = 476
        $messageHeight = 108
        $urlCaptionY = 342
        $urlBoxY = 364
        $buttonY = 422
    }
    $dlg.ClientSize = New-Object System.Drawing.Size(580, $clientHeight)
    $messageLabel = New-Object System.Windows.Forms.Label
    $messageLabel.Text = $MessageText
    $messageLabel.Location = New-Object System.Drawing.Point(18, 16)
    $messageLabel.Size = New-Object System.Drawing.Size(544, $messageHeight)
    $messageLabel.AutoSize = $false
    $messageLabel.ForeColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
    $dlg.Controls.Add($messageLabel)
    if ($hasNotes) {
        $notesCaption = New-Object System.Windows.Forms.Label
        $notesCaption.Text = '新版本更新内容：'
        $notesCaption.Location = New-Object System.Drawing.Point(18, $notesCaptionY)
        $notesCaption.AutoSize = $true
        $notesCaption.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
        $dlg.Controls.Add($notesCaption)
        $notesBox = New-Object System.Windows.Forms.TextBox
        $notesBox.Multiline = $true
        $notesBox.ReadOnly = $true
        $notesBox.ScrollBars = 'Vertical'
        $notesBox.WordWrap = $true
        $notesBox.BackColor = [System.Drawing.Color]::White
        $notesBox.Font = Get-UiFont 9
        $notesBox.Text = $Notes
        $notesBox.Location = New-Object System.Drawing.Point(18, $notesBoxY)
        $notesBox.Size = New-Object System.Drawing.Size(544, $notesBoxHeight)
        $dlg.Controls.Add($notesBox)
    }
    $urlCaption = New-Object System.Windows.Forms.Label
    $urlCaption.Text = '手动更新地址（可以复制，也可点“打开下载地址”）：'
    $urlCaption.Location = New-Object System.Drawing.Point(18, $urlCaptionY)
    $urlCaption.AutoSize = $true
    $urlCaption.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $dlg.Controls.Add($urlCaption)
    $urlBox = New-Object System.Windows.Forms.TextBox
    $urlBox.Text = $Url
    $urlBox.ReadOnly = $true
    $urlBox.Location = New-Object System.Drawing.Point(18, $urlBoxY)
    $urlBox.Size = New-Object System.Drawing.Size(544, 26)
    $urlBox.Font = Get-UiFont 9.5
    $dlg.Controls.Add($urlBox)
    $openButton = New-Object System.Windows.Forms.Button
    $openButton.Text = '打开下载地址'
    $openButton.Location = New-Object System.Drawing.Point(18, $buttonY)
    $openButton.Size = New-Object System.Drawing.Size(120, 34)
    $openButton.FlatStyle = 'Flat'
    $openButton.Add_Click({ try { Start-Process $script:UpdateNoticeUrl } catch { } })
    $dlg.Controls.Add($openButton)
    $copyButton = New-Object System.Windows.Forms.Button
    $copyButton.Text = '复制地址'
    $copyButton.Location = New-Object System.Drawing.Point(146, $buttonY)
    $copyButton.Size = New-Object System.Drawing.Size(100, 34)
    $copyButton.FlatStyle = 'Flat'
    $copyButton.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText($script:UpdateNoticeUrl) } catch { } })
    $dlg.Controls.Add($copyButton)
    if ($OfferUpdate) {
        $updateButton = New-Object System.Windows.Forms.Button
        $updateButton.Text = '自动更新'
        $updateButton.Location = New-Object System.Drawing.Point(330, $buttonY)
        $updateButton.Size = New-Object System.Drawing.Size(110, 34)
        $updateButton.BackColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
        $updateButton.ForeColor = [System.Drawing.Color]::White
        $updateButton.FlatStyle = 'Flat'
        $updateButton.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $updateButton.Add_Click({ $script:UpdateNoticeResult = 'update'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($updateButton)
        $cancelButton = New-Object System.Windows.Forms.Button
        $cancelButton.Text = '暂不更新'
        $cancelButton.Location = New-Object System.Drawing.Point(446, $buttonY)
        $cancelButton.Size = New-Object System.Drawing.Size(116, 34)
        $cancelButton.FlatStyle = 'Flat'
        $cancelButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $cancelButton.Add_Click({ $script:UpdateNoticeResult = 'close'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($cancelButton)
        $dlg.AcceptButton = $updateButton
        $dlg.CancelButton = $cancelButton
        $dlg.ActiveControl = $updateButton
    } else {
        $closeButton = New-Object System.Windows.Forms.Button
        $closeButton.Text = '关闭'
        $closeButton.Location = New-Object System.Drawing.Point(462, $buttonY)
        $closeButton.Size = New-Object System.Drawing.Size(100, 34)
        $closeButton.FlatStyle = 'Flat'
        $closeButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $closeButton.Add_Click({ $script:UpdateNoticeResult = 'close'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($closeButton)
        $dlg.CancelButton = $closeButton
    }
    [void]$dlg.ShowDialog($script:Form)
    $result = $script:UpdateNoticeResult
    try { $dlg.Dispose() } catch { }
    $script:UpdateNoticeDialog = $null
    return $result
}

function Invoke-CheckAppUpdateFromUi {
    if ($script:Busy -or $script:SelDialog) { return }
    if (Test-UpdateModeActive) {
        Show-UiMessage '请先完成当前 Windows 更新流程，再检查软件更新。' 'WinUpdateLock' 'Warning'
        return
    }
    Set-UiBusy -Busy $true -Text '正在检查软件更新...'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $info = Get-AppUpdateInfo
    } catch {
        $errText = [string]$_.Exception.Message
        Set-UiBusy -Busy $false
        Update-UiState
        Send-UpdateBalloon ('自动检查软件更新失败。手动下载地址: ' + $script:AppRepositoryUrl)
        [void](Show-AppUpdateNotice -TitleText 'WinUpdateLock 无法检查软件更新' -MessageText ('自动检查软件更新失败：' + $errText + [Environment]::NewLine + [Environment]::NewLine + '你可以打开下面的 GitHub 地址查看并手动下载新版本；是否更新由你决定。') -Url $script:AppRepositoryUrl)
        return
    }
    if (-not $info.UpdateAvailable) {
        Set-UiBusy -Busy $false
        Update-UiState
        Show-UiMessage ('当前已是最新版本 v' + $info.CurrentVersion + '。') 'WinUpdateLock' 'Information'
        return
    }
    Set-UiBusy -Busy $false
    Update-UiState
    $msg = '发现 WinUpdateLock 新版本 v' + $info.LatestVersion + '（当前 v' + $info.CurrentVersion + '）。' + [Environment]::NewLine + [Environment]::NewLine + '你可以点“自动更新”下载并安装，也可以打开下面的 GitHub 地址手动下载；是否更新由你决定。' + [Environment]::NewLine + '自动更新会备份旧程序文件，Windows 更新锁定状态不受影响。'
    $notesText = [string]$info.Notes
    if ([string]::IsNullOrWhiteSpace($notesText)) {
        $notesText = '未能读取该版本的更新说明。'
        if (-not [string]::IsNullOrWhiteSpace([string]$info.NotesError)) { $notesText += ' ' + [string]$info.NotesError }
        $notesText += [Environment]::NewLine + '可以打开下面的下载地址查看完整更新说明。'
    }
    $choice = Show-AppUpdateNotice -TitleText ('WinUpdateLock 新版本 v' + $info.LatestVersion) -MessageText $msg -Url $info.RepositoryUrl -OfferUpdate -Notes $notesText
    if ($choice -ne 'update') { return }
    Set-UiBusy -Busy $true -Text '正在下载并安装 WinUpdateLock 软件更新...'
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $res = Invoke-AppUpdate
    } catch {
        $errText = [string]$_.Exception.Message
        Set-UiBusy -Busy $false
        Update-UiState
        Send-UpdateBalloon ('自动更新失败。手动下载地址: ' + $info.RepositoryUrl)
        [void](Show-AppUpdateNotice -TitleText 'WinUpdateLock 自动更新失败' -MessageText ('自动更新失败：' + $errText + [Environment]::NewLine + [Environment]::NewLine + '当前版本 v' + $info.CurrentVersion + '，目标版本 v' + $info.LatestVersion + '。' + [Environment]::NewLine + '你可以打开下面的地址手动更新；是否更新由你决定。') -Url $info.RepositoryUrl)
        return
    }
    Set-UiBusy -Busy $false
    Update-UiState
    if ($res.Installed) {
        Show-UiMessage ('WinUpdateLock 已更新到 v' + $res.NewVersion + '。' + [Environment]::NewLine + '请退出并重新打开程序以使用新版本。' + [Environment]::NewLine + '旧程序文件已备份到: ' + $res.BackupDir) 'WinUpdateLock' 'Information'
    } else {
        Show-UiMessage ([string]$res.Message) 'WinUpdateLock' 'Information'
    }
}

function Invoke-UninstallFromUi {
    if ($script:Busy -or $script:SelDialog) { return }
    $msg = '确定要卸载 WinUpdateLock 吗？' + [Environment]::NewLine + '将永久恢复 Windows 自动更新，并删除本程序的计划任务、快捷方式、数据和应用文件。' + [Environment]::NewLine + '此操作不可撤销。'
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $uninstaller = Join-Path $PSScriptRoot 'Uninstall.ps1'
    if (-not (Test-Path -LiteralPath $uninstaller)) {
        Show-UiMessage '未找到 Uninstall.ps1。' 'WinUpdateLock' 'Error'
        return
    }
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $uninstaller + '" -Force -WaitForPid ' + $PID
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine | Out-Null
    } catch {
        Show-UiMessage ('启动卸载程序失败: ' + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $script:ExitRequested = $true
    $script:Form.Close()
}

# ---------------- main window ----------------
$script:Form = New-Object System.Windows.Forms.Form
$script:Form.Text = 'WinUpdateLock'
$script:Form.ClientSize = New-Object System.Drawing.Size(640, 620)
$script:Form.StartPosition = 'CenterScreen'
$script:Form.FormBorderStyle = 'FixedSingle'
$script:Form.MaximizeBox = $false
$script:Form.BackColor = [System.Drawing.Color]::FromArgb(246, 248, 252)
$script:Form.Font = Get-UiFont 9.5
$script:Form.Icon = $script:AppIcon
$script:Form.KeyPreview = $true

$title = New-Object System.Windows.Forms.Label
$title.Text = 'WinUpdateLock'
$title.Location = New-Object System.Drawing.Point(28, 20)
$title.AutoSize = $true
$title.Font = Get-UiFont 20 -Bold
$title.ForeColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
$script:Form.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = 'Windows 更新只在你点击的时候发生'
$subtitle.Location = New-Object System.Drawing.Point(31, 62)
$subtitle.AutoSize = $true
$subtitle.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
$script:Form.Controls.Add($subtitle)

$settingsLink = New-Object System.Windows.Forms.LinkLabel
$settingsLink.Text = '设置...'
$settingsLink.Location = New-Object System.Drawing.Point(424, 28)
$settingsLink.AutoSize = $true
$settingsLink.LinkColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$settingsLink.Add_LinkClicked({ Open-SettingsDialog })
$script:Form.Controls.Add($settingsLink)

$script:MoreLink = New-Object System.Windows.Forms.LinkLabel
$script:MoreLink.Text = '更多...'
$script:MoreLink.Location = New-Object System.Drawing.Point(486, 28)
$script:MoreLink.AutoSize = $true
$script:MoreLink.LinkColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$script:MoreLink.Add_LinkClicked({ Show-MoreMenu })
$script:Form.Controls.Add($script:MoreLink)

$github = New-Object System.Windows.Forms.LinkLabel
$github.Text = 'GitHub'
$github.Location = New-Object System.Drawing.Point(550, 28)
$github.AutoSize = $true
$github.LinkColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$github.Add_LinkClicked({ try { Start-Process 'https://github.com/xiyan1314/win-update-lock' } catch { } })
$script:Form.Controls.Add($github)

$statusPanel = New-Object System.Windows.Forms.Panel
$statusPanel.Location = New-Object System.Drawing.Point(28, 96)
$statusPanel.Size = New-Object System.Drawing.Size(584, 180)
$statusPanel.BackColor = [System.Drawing.Color]::White
$statusPanel.BorderStyle = 'FixedSingle'
$script:Form.Controls.Add($statusPanel)

$stateCaption = New-Object System.Windows.Forms.Label
$stateCaption.Text = '当前状态'
$stateCaption.Location = New-Object System.Drawing.Point(16, 12)
$stateCaption.AutoSize = $true
$stateCaption.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
$statusPanel.Controls.Add($stateCaption)

$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Text = '正在读取...'
$script:StatusLabel.Location = New-Object System.Drawing.Point(16, 32)
$script:StatusLabel.AutoSize = $true
$script:StatusLabel.Font = Get-UiFont 15 -Bold
$statusPanel.Controls.Add($script:StatusLabel)

$script:DetailLabel = New-Object System.Windows.Forms.Label
$script:DetailLabel.Location = New-Object System.Drawing.Point(16, 68)
$script:DetailLabel.Size = New-Object System.Drawing.Size(552, 100)
$script:DetailLabel.ForeColor = [System.Drawing.Color]::FromArgb(75, 85, 99)
$script:DetailLabel.Text = ''
$statusPanel.Controls.Add($script:DetailLabel)

$script:UpdateButton = New-Object System.Windows.Forms.Button
$script:UpdateButton.Text = '我要更新...'
$script:UpdateButton.Location = New-Object System.Drawing.Point(28, 292)
$script:UpdateButton.Size = New-Object System.Drawing.Size(190, 46)
$script:UpdateButton.BackColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$script:UpdateButton.ForeColor = [System.Drawing.Color]::White
$script:UpdateButton.FlatStyle = 'Flat'
$script:UpdateButton.Font = Get-UiFont 10 -Bold
$script:UpdateButton.Add_Click({ Start-UpdateQuery })
$script:Form.Controls.Add($script:UpdateButton)

$script:LockButton = New-Object System.Windows.Forms.Button
$script:LockButton.Text = '锁定更新'
$script:LockButton.Location = New-Object System.Drawing.Point(228, 292)
$script:LockButton.Size = New-Object System.Drawing.Size(130, 46)
$script:LockButton.FlatStyle = 'Flat'
$script:LockButton.Add_Click({ Invoke-LockFromUi })
$script:Form.Controls.Add($script:LockButton)

$script:UnlockButton = New-Object System.Windows.Forms.Button
$script:UnlockButton.Text = '永久解锁'
$script:UnlockButton.Location = New-Object System.Drawing.Point(368, 292)
$script:UnlockButton.Size = New-Object System.Drawing.Size(130, 46)
$script:UnlockButton.FlatStyle = 'Flat'
$script:UnlockButton.Add_Click({ Invoke-UnlockFromUi })
$script:Form.Controls.Add($script:UnlockButton)

$script:RefreshButton = New-Object System.Windows.Forms.Button
$script:RefreshButton.Text = '刷新状态'
$script:RefreshButton.Location = New-Object System.Drawing.Point(508, 292)
$script:RefreshButton.Size = New-Object System.Drawing.Size(104, 46)
$script:RefreshButton.FlatStyle = 'Flat'
$script:RefreshButton.Add_Click({ Update-UiState })
$script:Form.Controls.Add($script:RefreshButton)

$script:BusyLabel = New-Object System.Windows.Forms.Label
$script:BusyLabel.Location = New-Object System.Drawing.Point(28, 350)
$script:BusyLabel.Size = New-Object System.Drawing.Size(584, 22)
$script:BusyLabel.ForeColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
$script:BusyLabel.Visible = $false
$script:Form.Controls.Add($script:BusyLabel)

$script:ProgressBar = New-Object System.Windows.Forms.ProgressBar
$script:ProgressBar.Location = New-Object System.Drawing.Point(28, 376)
$script:ProgressBar.Size = New-Object System.Drawing.Size(584, 10)
$script:ProgressBar.Style = 'Marquee'
$script:ProgressBar.Visible = $false
$script:Form.Controls.Add($script:ProgressBar)

$logCaption = New-Object System.Windows.Forms.Label
$logCaption.Text = '最近操作'
$logCaption.Location = New-Object System.Drawing.Point(28, 398)
$logCaption.AutoSize = $true
$logCaption.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
$script:Form.Controls.Add($logCaption)

$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(28, 420)
$script:LogBox.Size = New-Object System.Drawing.Size(584, 132)
$script:LogBox.Multiline = $true
$script:LogBox.ReadOnly = $true
$script:LogBox.ScrollBars = 'Vertical'
$script:LogBox.BackColor = [System.Drawing.Color]::White
$script:LogBox.Font = Get-UiFont 8.5
$script:Form.Controls.Add($script:LogBox)

$footer = New-Object System.Windows.Forms.Label
$footer.Text = 'v' + $script:Version + '   F1 快捷键   日志: ' + $script:LogFile
$script:FooterLabel = $footer
$footer.Location = New-Object System.Drawing.Point(28, 566)
$footer.AutoSize = $true
$footer.ForeColor = [System.Drawing.Color]::FromArgb(156, 163, 175)
$script:Form.Controls.Add($footer)

$script:ExitButton = New-Object System.Windows.Forms.Button
$script:ExitButton.Text = '退出'
$script:ExitButton.Location = New-Object System.Drawing.Point(540, 556)
$script:ExitButton.Size = New-Object System.Drawing.Size(72, 32)
$script:ExitButton.FlatStyle = 'Flat'
$script:ExitButton.Add_Click({ $script:ExitRequested = $true; $script:Form.Close() })
$script:Form.Controls.Add($script:ExitButton)

$script:Form.Add_KeyDown({
    param($sender, $e)
    if ($e.Control) {
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::L) {
            $e.Handled = $true; $e.SuppressKeyPress = $true
            Invoke-LockFromUi
            return
        }
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::E) {
            $e.Handled = $true; $e.SuppressKeyPress = $true
            Start-UpdateQuery
            return
        }
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::U) {
            $e.Handled = $true; $e.SuppressKeyPress = $true
            if ($e.Shift) { Invoke-CheckAppUpdateFromUi } else { Invoke-UnlockFromUi }
            return
        }
    } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F5) {
        $e.Handled = $true; $e.SuppressKeyPress = $true
        if (-not $script:Busy) { Update-UiState }
        return
    } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F6) {
        $e.Handled = $true; $e.SuppressKeyPress = $true
        Invoke-LockSelfCheckFromUi
        return
    } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F7) {
        $e.Handled = $true; $e.SuppressKeyPress = $true
        Invoke-ToggleReminderFromUi
        return
    } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F8) {
        $e.Handled = $true; $e.SuppressKeyPress = $true
        Open-SettingsDialog
        return
    } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::F1) {
        $e.Handled = $true; $e.SuppressKeyPress = $true
        Show-ShortcutHelp
        return
    }
})

$script:UiTimer = New-Object System.Windows.Forms.Timer
$script:UiTimer.Interval = 400
$script:UiTimer.Add_Tick({
    if ($script:ShowEvent) {
        try { if ($script:ShowEvent.WaitOne(0)) { Show-MainWindow } } catch { }
    }
    Check-UiJob
})

$script:Form.Add_Resize({
    if ($script:Form.WindowState -eq [System.Windows.Forms.FormWindowState]::Minimized -and -not $script:HidingToTray) {
        $script:HidingToTray = $true
        try {
            $script:Form.Hide()
            $script:Form.ShowInTaskbar = $false
            $script:Form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
            if ($script:Tray) {
                $script:Tray.BalloonTipTitle = 'WinUpdateLock'
                $script:Tray.BalloonTipText = '已最小化到托盘。双击托盘图标可以重新打开。'
                $script:Tray.ShowBalloonTip(1500)
            }
        } finally { $script:HidingToTray = $false }
    }
})

$script:Tray = New-Object System.Windows.Forms.NotifyIcon
$script:Tray.Icon = $script:AppIcon
$script:Tray.Text = 'WinUpdateLock'
$script:Tray.Add_DoubleClick({ Show-MainWindow })
$script:TrayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$script:TrayStatusItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayStatusItem.Text = '状态: 读取中'
$script:TrayStatusItem.Enabled = $false
[void]$script:TrayMenu.Items.Add($script:TrayStatusItem)
[void]$script:TrayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$openItem = New-Object System.Windows.Forms.ToolStripMenuItem
$openItem.Text = '打开 WinUpdateLock'
$openItem.Add_Click({ Show-MainWindow })
[void]$script:TrayMenu.Items.Add($openItem)
$script:TrayLockItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayLockItem.Text = '锁定更新'
$script:TrayLockItem.Add_Click({ Invoke-LockFromUi })
[void]$script:TrayMenu.Items.Add($script:TrayLockItem)
$script:TrayUnlockItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayUnlockItem.Text = '永久解锁'
$script:TrayUnlockItem.Add_Click({ Invoke-UnlockFromUi })
[void]$script:TrayMenu.Items.Add($script:TrayUnlockItem)
[void]$script:TrayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$trayCheckItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayCheckItem.Text = '检查软件更新'
$trayCheckItem.Add_Click({ Invoke-CheckAppUpdateFromUi })
[void]$script:TrayMenu.Items.Add($trayCheckItem)
$trayUninstallItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayUninstallItem.Text = '卸载 WinUpdateLock...'
$trayUninstallItem.Add_Click({ Invoke-UninstallFromUi })
[void]$script:TrayMenu.Items.Add($trayUninstallItem)
[void]$script:TrayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$exitItem = New-Object System.Windows.Forms.ToolStripMenuItem
$exitItem.Text = '退出'
$exitItem.Add_Click({ $script:ExitRequested = $true; $script:Form.Close() })
[void]$script:TrayMenu.Items.Add($exitItem)
$script:TrayMenu.Add_Opening({
    if ($script:TrayStatusItem) {
        $st = Get-OverallState
        if ($st -eq 'Locked') { $script:TrayStatusItem.Text = '状态: 已锁定' }
        elseif ($st -eq 'Unlocked') { $script:TrayStatusItem.Text = '状态: 未锁定' }
        else { $script:TrayStatusItem.Text = '状态: 混合' }
        if ($script:TrayLockItem) { $script:TrayLockItem.Enabled = ((-not $script:Busy) -and (-not $script:SelDialog) -and ($st -ne 'Locked')) }
        if ($script:TrayUnlockItem) { $script:TrayUnlockItem.Enabled = ((-not $script:Busy) -and (-not $script:SelDialog) -and ($st -ne 'Unlocked')) }
    }
})
$script:Tray.ContextMenuStrip = $script:TrayMenu
$script:Tray.Visible = $true

$script:Form.Add_Shown({ Update-UiState; if ($script:UiTimer) { $script:UiTimer.Start() } })

$script:Form.Add_FormClosing({
    param($sender, $e)
    if ($script:Busy) {
        $e.Cancel = $true
        Show-UiMessage '操作进行中，请等待完成后再关闭。' 'WinUpdateLock' 'Warning'
        return
    }
    if ($script:Settings -and $script:Settings.CloseToTray -and (-not $script:ExitRequested) -and ($e.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing)) {
        $e.Cancel = $true
        $script:Form.Hide()
        $script:Form.ShowInTaskbar = $false
        if ($script:Tray) {
            $script:Tray.BalloonTipTitle = 'WinUpdateLock'
            $script:Tray.BalloonTipText = '程序仍在托盘运行。双击托盘图标可以重新打开，右键菜单可退出。'
            $script:Tray.ShowBalloonTip(1500)
        }
        return
    }
    if ($script:Tray) {
        try { $script:Tray.Visible = $false } catch { }
        try { $script:Tray.Dispose() } catch { }
        $script:Tray = $null
    }
    if ($script:UiTimer) {
        try { $script:UiTimer.Stop(); $script:UiTimer.Dispose() } catch { }
    }
    if ($script:InstanceMutex) {
        try { $script:InstanceMutex.ReleaseMutex() } catch { }
        try { $script:InstanceMutex.Dispose() } catch { }
        $script:InstanceMutex = $null
    }
    if ($script:ShowEvent) {
        try { $script:ShowEvent.Dispose() } catch { }
        $script:ShowEvent = $null
    }
})

if ($SmokeTest) {
    $smokeTimer = New-Object System.Windows.Forms.Timer
    $smokeTimer.Interval = 800
    $smokeTimer.Add_Tick({
        $smokeTimer.Stop()
        $script:ExitRequested = $true
        $script:Form.Close()
    })
    $script:Form.Add_Shown({ $smokeTimer.Start() })
}

if ($Hidden -and -not $SmokeTest) {
    $script:Form.ShowInTaskbar = $false
    if ($script:UiTimer) { $script:UiTimer.Start() }
    $script:HiddenContext = New-Object System.Windows.Forms.ApplicationContext
    $script:Form.Add_Closed({
        if ($script:HiddenContext) {
            try { $script:HiddenContext.ExitThread() } catch { }
        }
    })
    [System.Windows.Forms.Application]::Run($script:HiddenContext)
} else {
    [System.Windows.Forms.Application]::Run($script:Form)
}

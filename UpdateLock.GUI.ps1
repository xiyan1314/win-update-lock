#Requires -Version 5.1
<#
    WinUpdateLock GUI (v0.12.3)
    Requires: UpdateLock.Core.ps1, SystemTaskAction.ps1, and optionally assets\win-updatelock.ico
    in the same folder. Handles long operations (lock/unlock/update queries/install)
    in background jobs and re-locks automatically after an update run.
#>

[CmdletBinding()]
param(
    [switch]$SmokeTest,
    [switch]$Hidden,
    [switch]$FirstRun
)

$ErrorActionPreference = 'Continue'
# Enable Per-Monitor V2 DPI awareness before Windows Forms starts.
try {
    if (-not ('WulDpi.Awareness' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace WulDpi {
    public static class Awareness {
        [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
        [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr handle);
    }
}
'@
    }
    [void][WulDpi.Awareness]::SetProcessDpiAwarenessContext([IntPtr](-4))
} catch { }
try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
} catch { }

. (Join-Path $PSScriptRoot 'UpdateLock.Core.ps1')

if (-not (Test-IsAdministrator)) {
    $argList = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $PSCommandPath + '"'))
    if ($SmokeTest) { $argList += '-SmokeTest' }
    if ($Hidden) { $argList += '-Hidden' }
    if ($FirstRun) { $argList += '-FirstRun' }
    try {
        Start-Process -FilePath $script:PowerShellExePath -ArgumentList $argList -Verb RunAs | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show((T '需要管理员权限。'), 'WinUpdateLock') | Out-Null
    }
    exit
}

# A green package or an old clone must not keep running as the long-lived application.
# Deploy/upgrade the protected runtime, migrate old tasks/shortcuts, then start from the runtime.
$startupWasRuntime = Test-UpdateAppRootIsRuntime
# Capture pre-existing install state before deployment. First-run onboarding is only
# for a genuinely new installation (no prior runtime and no prior data directory);
# upgrades from v0.12.1 (even unconfigured), old v0.11.x data, and skipped installs
# must never re-open onboarding with default lock/startup actions.
$runtimeExistedBefore = $true
try { $runtimeExistedBefore = Test-Path -LiteralPath (Join-Path (Get-UpdateRuntimeRoot) 'UpdateLock.Core.ps1') } catch { $runtimeExistedBefore = $true }
$dataDirExistedBefore = $true
try {
    $dataDirExistedBefore = (Test-Path -LiteralPath $script:DataDir -PathType Container) -or (Test-Path -LiteralPath $script:DataDirPointerFile -PathType Leaf)
} catch { $dataDirExistedBefore = $true }
$prep = $null
try { $prep = Invoke-UpdateRuntimeEntryPreparation -EntryKind 'GUI' } catch {
    try {
        [System.Windows.Forms.MessageBox]::Show(((T '无法部署受保护运行文件: ') + $_.Exception.Message), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    } catch { }
    exit 1
}
if ($prep) {
    $notices = @(Get-UpdateRuntimeDeploymentNotices -Result $prep)
    if ($prep.Errors -and @($prep.Errors).Count -gt 0) {
        $errorText = ($notices -join [Environment]::NewLine)
        if (-not $errorText) { $errorText = (T '旧计划任务或快捷方式迁移失败: ') + (@($prep.Errors) -join '; ') }
        try {
            [System.Windows.Forms.MessageBox]::Show($errorText, 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch { }
        exit 1
    }
    $freshFirstRun = $false
    if ($prep.Deployed -and -not $startupWasRuntime -and -not $Hidden -and -not $SmokeTest -and
        -not $runtimeExistedBefore -and -not $dataDirExistedBefore -and
        [int]$prep.MigratedTasks -eq 0 -and [int]$prep.MigratedShortcuts -eq 0 -and
        @($prep.Errors).Count -eq 0 -and @($prep.Warnings).Count -eq 0) {
        $hasFirstRunBackup = Test-Path -LiteralPath (Join-Path $script:DataDir 'backup.json')
        $hasFirstRunSettings = Test-Path -LiteralPath (Join-Path $script:DataDir 'settings.json')
        $hasFirstRunStartup = $false
        try { $hasFirstRunStartup = [bool](Test-ScheduledTaskExists -TaskName $script:StartupTaskName) } catch { }
        $hasFirstRunLauncher = $false
        foreach ($firstRunDesktop in @([Environment]::GetFolderPath('DesktopDirectory'), [Environment]::GetFolderPath('CommonDesktopDirectory'))) {
            if (-not $firstRunDesktop) { continue }
            foreach ($firstRunLnk in @('WinUpdateLock.lnk', 'Windows更新开关.lnk')) {
                if (Test-Path -LiteralPath (Join-Path $firstRunDesktop $firstRunLnk)) { $hasFirstRunLauncher = $true }
            }
        }
        if (-not $hasFirstRunBackup -and -not $hasFirstRunSettings -and -not $hasFirstRunStartup -and -not $hasFirstRunLauncher) {
            $freshFirstRun = $true
        }
    }
    if ($notices.Count -gt 0 -and -not $Hidden -and -not $SmokeTest -and -not $freshFirstRun) {
        [System.Windows.Forms.MessageBox]::Show(($notices -join [Environment]::NewLine), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    }
    if (-not $startupWasRuntime) {
        $runtimeGui = Join-Path $prep.RuntimeRoot 'UpdateLock.GUI.ps1'
        if (-not (Test-Path -LiteralPath $runtimeGui -PathType Leaf)) {
            try { [System.Windows.Forms.MessageBox]::Show((T '找不到 UpdateLock.GUI.ps1。'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null } catch { }
            exit 1
        }
        $runtimeArgs = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $runtimeGui + '"'))
        if ($SmokeTest) { $runtimeArgs += '-SmokeTest' }
        if ($Hidden) { $runtimeArgs += '-Hidden' }
        if ($freshFirstRun) { $runtimeArgs += '-FirstRun' }
        Start-Process -FilePath $script:PowerShellExePath -ArgumentList $runtimeArgs -WorkingDirectory $prep.RuntimeRoot -ErrorAction Stop | Out-Null
        exit
    }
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

if (-not ('WulUi.CardPanel' -as [type])) {
    Add-Type -ReferencedAssemblies 'System.Drawing','System.Windows.Forms' -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace WulUi
{
    public static class Native
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, string lParam);
        [DllImport("user32.dll")]
        private static extern bool DestroyIcon(IntPtr hIcon);
        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        private static extern int SetWindowTheme(IntPtr hwnd, string pszSubAppName, string pszSubIdList);

        public static void SetCueBanner(TextBox box, string text)
        {
            try { if (box != null) SendMessage(box.Handle, 0x1501, (IntPtr)1, text); } catch { }
        }

        public static void SetDarkTitleBar(Form form, bool dark)
        {
            try { if (form != null) { int on = dark ? 1 : 0; DwmSetWindowAttribute(form.Handle, 20, ref on, 4); } } catch { }
        }

        public static void UseDarkTitleBar(Form form) { SetDarkTitleBar(form, true); }

        public static void ApplyExplorerTheme(Control control, bool dark)
        {
            try { if (control != null && control.Handle != IntPtr.Zero) { SetWindowTheme(control.Handle, dark ? "DarkMode_Explorer" : "Explorer", null); } } catch { }
        }

        public static void EnableDoubleBuffering(Control control)
        {
            try
            {
                if (control == null) return;
                PropertyInfo property = typeof(Control).GetProperty("DoubleBuffered", BindingFlags.Instance | BindingFlags.NonPublic);
                if (property != null) property.SetValue(control, true, null);
            }
            catch { }
        }

        public static void DestroyIconHandle(IntPtr handle)
        {
            try { if (handle != IntPtr.Zero) DestroyIcon(handle); } catch { }
        }
    }

    public class CardPanel : Panel
    {
        private int _cornerRadius = 14;
        private Color _cardColor = Color.White;
        private Color _borderColor = Color.FromArgb(226, 232, 240);
        private int _borderThickness = 1;
        private Color _accentColor = Color.Empty;
        private int _accentWidth = 0;
        private string _title = "";
        private Font _titleFont = null;
        private Color _titleColor = Color.FromArgb(15, 23, 42);
        private Point _titleLocation = new Point(18, 10);

        public int CornerRadius { get { return _cornerRadius; } set { _cornerRadius = value; Invalidate(); } }
        public Color CardColor { get { return _cardColor; } set { _cardColor = value; Invalidate(); } }
        public Color BorderColor { get { return _borderColor; } set { _borderColor = value; Invalidate(); } }
        public int BorderThickness { get { return _borderThickness; } set { _borderThickness = value; Invalidate(); } }
        public Color AccentColor { get { return _accentColor; } set { _accentColor = value; Invalidate(); } }
        public int AccentWidth { get { return _accentWidth; } set { _accentWidth = value; Invalidate(); } }
        public string Title { get { return _title; } set { _title = value ?? ""; Invalidate(); } }
        public Font TitleFont { get { return _titleFont; } set { _titleFont = value; Invalidate(); } }
        public Color TitleColor { get { return _titleColor; } set { _titleColor = value; Invalidate(); } }
        public Point TitleLocation { get { return _titleLocation; } set { _titleLocation = value; Invalidate(); } }

        public CardPanel()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = Color.FromArgb(243, 246, 251);
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        public static GraphicsPath RoundedRect(RectangleF bounds, float radius)
        {
            GraphicsPath path = new GraphicsPath();
            float r = radius;
            float maximum = Math.Min(bounds.Width, bounds.Height) / 2f;
            if (r > maximum) r = maximum;
            if (r <= 0.1f) { path.AddRectangle(bounds); return path; }
            float d = r * 2f;
            path.AddArc(bounds.X, bounds.Y, d, d, 180f, 90f);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270f, 90f);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0f, 90f);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90f, 90f);
            path.CloseFigure();
            return path;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (SolidBrush background = new SolidBrush(BackColor)) g.FillRectangle(background, ClientRectangle);
            RectangleF rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
            using (GraphicsPath path = RoundedRect(rect, CornerRadius))
            {
                using (SolidBrush fill = new SolidBrush(CardColor)) g.FillPath(fill, path);
                if (AccentWidth > 0 && AccentColor.A > 0)
                {
                    GraphicsState state = g.Save();
                    g.SetClip(path);
                    using (SolidBrush accent = new SolidBrush(AccentColor)) g.FillRectangle(accent, 0, 0, AccentWidth, Height);
                    g.Restore(state);
                }
                if (BorderThickness > 0 && BorderColor.A > 0)
                {
                    using (Pen pen = new Pen(BorderColor, BorderThickness)) g.DrawPath(pen, path);
                }
                if (!string.IsNullOrEmpty(Title))
                {
                    Font font = TitleFont != null ? TitleFont : Font;
                    using (SolidBrush titleBrush = new SolidBrush(TitleColor)) g.DrawString(Title, font, titleBrush, TitleLocation.X, TitleLocation.Y);
                }
            }
        }
    }

    public class FlatButton : Button
    {
        private bool _hover;
        private bool _down;
        private int _cornerRadius = 10;
        private int _borderThickness = 1;
        private Color _fillColor = Color.White;
        private Color _hoverColor = Color.FromArgb(241, 245, 249);
        private Color _pressedColor = Color.FromArgb(226, 232, 240);
        private Color _borderColor = Color.FromArgb(203, 213, 225);
        private Color _textColor = Color.FromArgb(15, 23, 42);
        private Color _disabledFillColor = Color.FromArgb(241, 245, 249);
        private Color _disabledTextColor = Color.FromArgb(148, 163, 184);
        private Color _disabledBorderColor = Color.FromArgb(226, 232, 240);
        private Color _focusColor = Color.FromArgb(59, 130, 246);

        public int CornerRadius { get { return _cornerRadius; } set { _cornerRadius = value; Invalidate(); } }
        public int BorderThickness { get { return _borderThickness; } set { _borderThickness = value; Invalidate(); } }
        public Color FillColor { get { return _fillColor; } set { _fillColor = value; Invalidate(); } }
        public Color HoverColor { get { return _hoverColor; } set { _hoverColor = value; Invalidate(); } }
        public Color PressedColor { get { return _pressedColor; } set { _pressedColor = value; Invalidate(); } }
        public Color ButtonBorderColor { get { return _borderColor; } set { _borderColor = value; Invalidate(); } }
        public Color ButtonTextColor { get { return _textColor; } set { _textColor = value; Invalidate(); } }
        public Color DisabledFillColor { get { return _disabledFillColor; } set { _disabledFillColor = value; Invalidate(); } }
        public Color DisabledTextColor { get { return _disabledTextColor; } set { _disabledTextColor = value; Invalidate(); } }
        public Color DisabledBorderColor { get { return _disabledBorderColor; } set { _disabledBorderColor = value; Invalidate(); } }
        public Color FocusColor { get { return _focusColor; } set { _focusColor = value; Invalidate(); } }

        public FlatButton()
        {
            SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            FlatStyle = FlatStyle.Flat;
            UseVisualStyleBackColor = false;
            UseMnemonic = false;
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }

        protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { _hover = false; _down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) _down = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { _down = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnMouseCaptureChanged(EventArgs e) { if (!Capture) _down = false; Invalidate(); base.OnMouseCaptureChanged(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (SolidBrush background = new SolidBrush(BackColor)) g.FillRectangle(background, ClientRectangle);

            Color fill = Enabled ? (_down ? PressedColor : (_hover ? HoverColor : FillColor)) : DisabledFillColor;
            Color border = Enabled ? ButtonBorderColor : DisabledBorderColor;
            Color text = Enabled ? ButtonTextColor : DisabledTextColor;

            RectangleF rect = new RectangleF(0.5f, 0.5f, Width - 1f, Height - 1f);
            using (GraphicsPath path = CardPanel.RoundedRect(rect, CornerRadius))
            {
                if (fill.A > 0)
                {
                    using (SolidBrush brush = new SolidBrush(fill)) g.FillPath(brush, path);
                }
                if (BorderThickness > 0 && border.A > 0)
                {
                    using (Pen pen = new Pen(border, BorderThickness)) g.DrawPath(pen, path);
                }
            }

            TextFormatFlags flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
            Rectangle textRect = new Rectangle(8, 0, Width - 16, Height);
            TextRenderer.DrawText(g, Text, Font, textRect, text, flags);

            if (Focused && ShowFocusCues && Enabled)
            {
                RectangleF focusRect = new RectangleF(3f, 3f, Width - 6f, Height - 6f);
                using (GraphicsPath focusPath = CardPanel.RoundedRect(focusRect, Math.Max(2f, CornerRadius - 2f)))
                using (Pen focusPen = new Pen(FocusColor, 1.5f)) g.DrawPath(focusPen, focusPath);
            }
        }
    }
}
'@
}

$script:Settings = Get-DefaultAppSettings
try { $script:Settings = Read-AppSettings } catch { }
if ($script:Settings -and $script:Settings.PSObject.Properties['Language']) { try { [void](Set-AppUiLanguageSetting -Setting ([string]$script:Settings.Language)) } catch { } }
$script:LanguageRestartPending = $false
$script:SettingsThemeChangeBusy = $false
$script:SettingsLanguageChangeBusy = $false
$script:SettingsDialogBaseline = $null
$script:SettingsDialogInitial = $null
$script:SettingsDialog = $null
$script:ExitRequested = $false
$script:HiddenContext = $null
$script:CorePath = Join-Path $PSScriptRoot 'UpdateLock.Core.ps1'
function Update-GuiRuntimeFilePaths {
    $script:GuiRuntimeDir = Get-UpdateSessionRuntimeDir -DataDir $script:DataDir
    try { New-Item -ItemType Directory -Force -Path $script:GuiRuntimeDir | Out-Null } catch { }
    $script:JobStatusFile = Join-Path $script:GuiRuntimeDir 'gui-job-status.json'
    $script:QueryFile = Join-Path $script:GuiRuntimeDir 'gui-query.json'
    $script:InstallFile = Join-Path $script:GuiRuntimeDir 'gui-install.json'
    $script:SelectionFile = Join-Path $script:GuiRuntimeDir 'gui-selection.json'
    $script:AppUpdateCheckFile = Join-Path $script:GuiRuntimeDir 'gui-app-update-check.json'
    $script:AppUpdateInstallFile = Join-Path $script:GuiRuntimeDir 'gui-app-update-install.json'
    $script:RepairFile = Join-Path $script:GuiRuntimeDir 'gui-repair.json'
}
Update-GuiRuntimeFilePaths
$script:Busy = $false
$script:Job = $null
$script:JobKind = ''
$script:JobStartedAt = $null
$script:JobTimeoutSeconds = 0
$script:JobCancelRequested = $false
$script:JobCancelReason = ''
$script:JobStopRequestedAt = $null
$script:JobStopPowerShell = $null
$script:JobStopAsync = $null
$script:JobForceStopAttempted = $false
$script:JobBusyText = ''
$script:JobRecoveryNotice = ''
$script:CancelButton = $null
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
$script:DiagnosticsDialog = $null
$script:DiagnosticsUiControls = $null
$script:DiagnosticsResult = 'close'
$script:DiagnosticsLast = $null
$script:PendingDiagnosticsOpen = $false
$script:UpdateNoticeUrl = ''
$script:HidingToTray = $false
$script:TrayIcons = @{}
$script:StatusCard = $null
$script:ServiceStatusLabels = @()
$script:OverviewSummaryLabel = $null
$script:LogSearchBox = $null
$script:UiToolTip = $null
$script:UiPalette = $null
$script:EffectiveUiTheme = 'light'
$script:UiFontCache = @{}

function Get-UiFont {
    param([single]$Size = 9.5, [switch]$Bold)
    $key = [string]$Size + '|' + [string]$Bold
    if ($script:UiFontCache.ContainsKey($key)) { return $script:UiFontCache[$key] }
    $style = [System.Drawing.FontStyle]::Regular
    if ($Bold) { $style = [System.Drawing.FontStyle]::Bold }
    $font = New-Object System.Drawing.Font('Microsoft YaHei UI', $Size, $style)
    $script:UiFontCache[$key] = $font
    return $font
}

$script:UiDpiStates = @{}

function Get-UiWindowDpi {
    param([IntPtr]$Handle)
    if ($Handle -eq [IntPtr]::Zero) { return 96 }
    try {
        $dpi = [int][WulDpi.Awareness]::GetDpiForWindow($Handle)
        if ($dpi -gt 0) { return $dpi }
    } catch { }
    return 96
}

function Get-UiFormDpiScale {
    param($Form)
    if (-not $Form) { return 1.0 }
    try {
        $handle = $Form.Handle
        if ($handle -eq [IntPtr]::Zero) { return 1.0 }
        $key = $handle.ToInt64().ToString()
        $state = $script:UiDpiStates[$key]
        if ($state -and $state.Dpi -gt 0) { return ([double]$state.Dpi / 96.0) }
    } catch { }
    return 1.0
}

function Scale-UiControlCustomProperties {
    param($Control, [double]$Factor)
    if (-not $Control) { return }
    try {
        if ($Control -is [WulUi.CardPanel]) {
            $point = $Control.TitleLocation
            $Control.TitleLocation = New-Object System.Drawing.Point([int][Math]::Round($point.X * $Factor), [int][Math]::Round($point.Y * $Factor))
            $Control.CornerRadius = [int][Math]::Max(1, [Math]::Round($Control.CornerRadius * $Factor))
            $Control.BorderThickness = [int][Math]::Max(0, [Math]::Round($Control.BorderThickness * $Factor))
            $Control.AccentWidth = [int][Math]::Max(0, [Math]::Round($Control.AccentWidth * $Factor))
        } elseif ($Control -is [WulUi.FlatButton]) {
            $Control.CornerRadius = [int][Math]::Max(1, [Math]::Round($Control.CornerRadius * $Factor))
            $Control.BorderThickness = [int][Math]::Max(0, [Math]::Round($Control.BorderThickness * $Factor))
        }
    } catch { }
    if ($Control.HasChildren) {
        foreach ($child in @($Control.Controls)) { Scale-UiControlCustomProperties -Control $child -Factor $Factor }
    }
}

function Scale-UiFormForDpi {
    param($Form, [double]$Factor)
    if (-not $Form -or $Factor -le 0) { return }
    $size = New-Object System.Drawing.SizeF([single]$Factor, [single]$Factor)
    try { $Form.SuspendLayout() } catch { }
    try { $Form.Scale($size) } catch { } finally { try { $Form.ResumeLayout($true) } catch { } }
    Scale-UiControlCustomProperties -Control $Form -Factor $Factor
}

function Initialize-UiDpiScale {
    param($Form)
    if (-not $Form) { return }
    try {
        $Form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
        $handle = $Form.Handle
        if ($handle -eq [IntPtr]::Zero) { return }
        $key = $handle.ToInt64().ToString()
        $existing = $script:UiDpiStates[$key]
        if ($existing -and $existing.Form -and [object]::ReferenceEquals($existing.Form, $Form)) { return }
        $dpi = Get-UiWindowDpi -Handle $handle
        if ($dpi -le 0) { $dpi = 96 }
        $script:UiDpiStates[$key] = @{ Dpi = $dpi; Form = $Form }
        if ($dpi -ne 96) { Scale-UiFormForDpi -Form $Form -Factor ([double]$dpi / 96.0) }
    } catch { }
}

function Update-UiFormDpi {
    param($Form, [int]$NewDpi = 0)
    if (-not $Form -or $Form.IsDisposed) { return }
    try {
        $handle = $Form.Handle
        if ($handle -eq [IntPtr]::Zero) { return }
        $key = $handle.ToInt64().ToString()
        $state = $script:UiDpiStates[$key]
        if (-not $state) { return }
        if ($NewDpi -le 0) { $NewDpi = Get-UiWindowDpi -Handle $handle }
        if ($NewDpi -le 0 -or $NewDpi -eq $state.Dpi) { return }
        Scale-UiFormForDpi -Form $Form -Factor ([double]$NewDpi / [double]$state.Dpi)
        $state.Dpi = $NewDpi
        try { $Form.PerformLayout() } catch { }
        try { $Form.Invalidate($true) } catch { }
    } catch { }
}

function Update-UiOpenFormDpi {
    try {
        $openKeys = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($form in @([System.Windows.Forms.Application]::OpenForms)) {
            if (-not $form -or $form.IsDisposed) { continue }
            try {
                $handle = $form.Handle
                if ($handle -eq [IntPtr]::Zero) { continue }
                $key = $handle.ToInt64().ToString()
                [void]$openKeys.Add($key)
                if (-not $script:UiDpiStates.ContainsKey($key)) { continue }
                $dpi = Get-UiWindowDpi -Handle $handle
                $state = $script:UiDpiStates[$key]
                if ($dpi -gt 0 -and $dpi -ne $state.Dpi) { Update-UiFormDpi -Form $form -NewDpi $dpi }
            } catch { }
        }
        foreach ($staleKey in @($script:UiDpiStates.Keys)) {
            if ($openKeys.Contains([string]$staleKey)) { continue }
            $staleState = $script:UiDpiStates[$staleKey]
            if (-not $staleState -or -not $staleState.Form -or $staleState.Form.IsDisposed) {
                try { $script:UiDpiStates.Remove($staleKey) } catch { }
            }
        }
    } catch { }
}

function Test-UiModalActive {
    return [bool]($script:SelDialog -or $script:SettingsDialog -or $script:DataHistoryDialog -or $script:UpdateNoticeDialog -or $script:DiagnosticsDialog)
}

function Get-UiSystemThemeMode {
    try {
        $pers = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'AppsUseLightTheme' -ErrorAction Stop
        if ($null -ne $pers -and $null -ne $pers.AppsUseLightTheme -and [int]$pers.AppsUseLightTheme -eq 0) { return 'dark' }
    } catch { }
    return 'light'
}

function Resolve-UiEffectiveTheme {
    param([string]$Preference = 'system')
    $pref = ([string]$Preference).ToLowerInvariant()
    if ($pref -eq 'light') { return 'light' }
    if ($pref -eq 'dark') { return 'dark' }
    return (Get-UiSystemThemeMode)
}

function Get-UiThemePalette {
    param([string]$EffectiveTheme = 'light')
    $p = @{}
    if ($EffectiveTheme -eq 'dark') {
        $p.Background = [System.Drawing.Color]::FromArgb(11, 18, 32)
        $p.Surface = [System.Drawing.Color]::FromArgb(18, 27, 43)
        $p.SurfaceMuted = [System.Drawing.Color]::FromArgb(23, 34, 53)
        $p.Border = [System.Drawing.Color]::FromArgb(36, 50, 72)
        $p.BorderStrong = [System.Drawing.Color]::FromArgb(55, 72, 98)
        $p.Text = [System.Drawing.Color]::FromArgb(226, 232, 240)
        $p.Muted = [System.Drawing.Color]::FromArgb(148, 163, 184)
        $p.Faint = [System.Drawing.Color]::FromArgb(100, 116, 139)
        $p.Accent = [System.Drawing.Color]::FromArgb(59, 130, 246)
        $p.AccentHover = [System.Drawing.Color]::FromArgb(96, 165, 250)
        $p.AccentPressed = [System.Drawing.Color]::FromArgb(37, 99, 235)
        $p.Header = [System.Drawing.Color]::FromArgb(10, 22, 40)
        $p.HeaderHover = [System.Drawing.Color]::FromArgb(26, 43, 68)
        $p.HeaderPressed = [System.Drawing.Color]::FromArgb(38, 60, 92)
        $p.HeaderText = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $p.HeaderMuted = [System.Drawing.Color]::FromArgb(165, 188, 219)
        $p.Success = [System.Drawing.Color]::FromArgb(74, 222, 128)
        $p.Warning = [System.Drawing.Color]::FromArgb(251, 191, 36)
        $p.Danger = [System.Drawing.Color]::FromArgb(248, 113, 113)
        $p.SecondaryText = [System.Drawing.Color]::FromArgb(148, 163, 184)
        $p.PathText = [System.Drawing.Color]::FromArgb(226, 232, 240)
        $p.DisabledFill = [System.Drawing.Color]::FromArgb(30, 41, 59)
        $p.DisabledText = [System.Drawing.Color]::FromArgb(100, 116, 139)
        $p.DangerSurface = [System.Drawing.Color]::FromArgb(52, 24, 28)
        $p.DangerHover = [System.Drawing.Color]::FromArgb(72, 31, 36)
        $p.DangerPressed = [System.Drawing.Color]::FromArgb(92, 38, 45)
        $p.DangerBorder = [System.Drawing.Color]::FromArgb(122, 42, 46)
        $p.LogWarning = [System.Drawing.Color]::FromArgb(196, 181, 253)
    } else {
        $p.Background = [System.Drawing.Color]::FromArgb(244, 247, 251)
        $p.Surface = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $p.SurfaceMuted = [System.Drawing.Color]::FromArgb(248, 250, 252)
        $p.Border = [System.Drawing.Color]::FromArgb(226, 232, 240)
        $p.BorderStrong = [System.Drawing.Color]::FromArgb(203, 213, 225)
        $p.Text = [System.Drawing.Color]::FromArgb(15, 23, 42)
        $p.Muted = [System.Drawing.Color]::FromArgb(100, 116, 139)
        $p.Faint = [System.Drawing.Color]::FromArgb(148, 163, 184)
        $p.Accent = [System.Drawing.Color]::FromArgb(37, 99, 235)
        $p.AccentHover = [System.Drawing.Color]::FromArgb(29, 78, 216)
        $p.AccentPressed = [System.Drawing.Color]::FromArgb(30, 64, 175)
        $p.Header = [System.Drawing.Color]::FromArgb(10, 22, 40)
        $p.HeaderHover = [System.Drawing.Color]::FromArgb(26, 43, 68)
        $p.HeaderPressed = [System.Drawing.Color]::FromArgb(38, 60, 92)
        $p.HeaderText = [System.Drawing.Color]::FromArgb(255, 255, 255)
        $p.HeaderMuted = [System.Drawing.Color]::FromArgb(165, 188, 219)
        $p.Success = [System.Drawing.Color]::FromArgb(21, 128, 61)
        $p.Warning = [System.Drawing.Color]::FromArgb(180, 83, 9)
        $p.Danger = [System.Drawing.Color]::FromArgb(185, 28, 28)
        $p.SecondaryText = [System.Drawing.Color]::FromArgb(107, 114, 128)
        $p.PathText = [System.Drawing.Color]::FromArgb(31, 41, 55)
        $p.DisabledFill = [System.Drawing.Color]::FromArgb(241, 245, 249)
        $p.DisabledText = [System.Drawing.Color]::FromArgb(148, 163, 184)
        $p.DangerSurface = [System.Drawing.Color]::FromArgb(254, 242, 242)
        $p.DangerHover = [System.Drawing.Color]::FromArgb(254, 226, 226)
        $p.DangerPressed = [System.Drawing.Color]::FromArgb(252, 213, 213)
        $p.DangerBorder = [System.Drawing.Color]::FromArgb(252, 165, 165)
        $p.LogWarning = [System.Drawing.Color]::FromArgb(124, 58, 237)
    }
    return $p
}

function Get-UiColorKey {
    param($Color)
    if ($null -eq $Color) { return '' }
    try {
        if ($Color.A -ne 255) { return '' }
        return ([string]$Color.R + ',' + [string]$Color.G + ',' + [string]$Color.B)
    } catch { return '' }
}

function New-UiColorMap {
    param(
        [hashtable]$OldPalette,
        [hashtable]$NewPalette,
        [string[]]$Roles
    )
    $map = New-Object 'System.Collections.Generic.Dictionary[string,System.Drawing.Color]'
    foreach ($role in $Roles) {
        if (-not $OldPalette.ContainsKey($role) -or -not $NewPalette.ContainsKey($role)) { continue }
        $key = Get-UiColorKey -Color $OldPalette[$role]
        if (-not $key) { continue }
        if (-not $map.ContainsKey($key)) { $map[$key] = $NewPalette[$role] }
    }
    return ,$map
}

function Set-UiMappedColorProperty {
    param(
        $Object,
        [string]$Property,
        $Map
    )
    if (-not $Object -or -not $Map) { return }
    try {
        $color = $Object.$Property
        $key = Get-UiColorKey -Color $color
        if ($key -and $Map.ContainsKey($key)) { $Object.$Property = $Map[$key] }
    } catch { }
}

function Update-UiControlColors {
    param(
        $Control,
        $BackgroundMap,
        $ForegroundMap
    )
    if (-not $Control) { return }
    try {
        Set-UiMappedColorProperty -Object $Control -Property 'BackColor' -Map $BackgroundMap
        Set-UiMappedColorProperty -Object $Control -Property 'ForeColor' -Map $ForegroundMap
    } catch { }
    try {
        if ($Control -is [WulUi.CardPanel]) {
            Set-UiMappedColorProperty -Object $Control -Property 'CardColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'BorderColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'TitleColor' -Map $ForegroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'AccentColor' -Map $BackgroundMap
        } elseif ($Control -is [WulUi.FlatButton]) {
            Set-UiMappedColorProperty -Object $Control -Property 'FillColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'HoverColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'PressedColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'ButtonBorderColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'DisabledFillColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'DisabledBorderColor' -Map $BackgroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'ButtonTextColor' -Map $ForegroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'DisabledTextColor' -Map $ForegroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'FocusColor' -Map $ForegroundMap
        }
    } catch { }
    try {
        if ($Control -is [System.Windows.Forms.LinkLabel]) {
            Set-UiMappedColorProperty -Object $Control -Property 'LinkColor' -Map $ForegroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'ActiveLinkColor' -Map $ForegroundMap
            Set-UiMappedColorProperty -Object $Control -Property 'VisitedLinkColor' -Map $ForegroundMap
        }
    } catch { }
    try {
        if ($Control.HasChildren) {
            foreach ($child in @($Control.Controls)) {
                Update-UiControlColors -Control $child -BackgroundMap $BackgroundMap -ForegroundMap $ForegroundMap
            }
        }
    } catch { }
    try { $Control.Invalidate() } catch { }
}

function Update-UiControlWindowThemes {
    param($Control, [bool]$Dark)
    if (-not $Control) { return }
    try {
        if ($Control -is [System.Windows.Forms.TextBox] -or
            $Control -is [System.Windows.Forms.RichTextBox] -or
            $Control -is [System.Windows.Forms.ListBox] -or
            $Control -is [System.Windows.Forms.CheckedListBox] -or
            $Control -is [System.Windows.Forms.ListView] -or
            $Control -is [System.Windows.Forms.TreeView] -or
            $Control -is [System.Windows.Forms.ComboBox] -or
            $Control -is [System.Windows.Forms.NumericUpDown] -or
            $Control -is [System.Windows.Forms.DateTimePicker]) {
            $null = $Control.Handle
            [WulUi.Native]::ApplyExplorerTheme($Control, $Dark)
        }
    } catch { }
    try {
        if ($Control.HasChildren) {
            foreach ($child in @($Control.Controls)) { Update-UiControlWindowThemes -Control $child -Dark $Dark }
        }
    } catch { }
}

function Reset-UiTrayIcons {
    if (-not $script:UiPalette) { return }
    if (-not $script:TrayIcons) { $script:TrayIcons = @{} }
    try { $script:TrayIcons['Locked'] = New-UiStateIcon -Color $script:UiPalette.Success } catch { }
    try { $script:TrayIcons['Unlocked'] = New-UiStateIcon -Color $script:UiPalette.Warning } catch { }
    try { $script:TrayIcons['Mixed'] = New-UiStateIcon -Color $script:UiPalette.Danger } catch { }
}

function Set-UiDialogChrome {
    param([System.Windows.Forms.Form]$Form)
    if (-not $Form) { return }
    try { $Form.ForeColor = $script:UiPalette.Text } catch { }
    try { $null = $Form.Handle } catch { }
    try { [WulUi.Native]::SetDarkTitleBar($Form, ($script:EffectiveUiTheme -eq 'dark')) } catch { }
    try {
        $Form.Add_Shown({
            param($sender, $e)
            try { [WulUi.Native]::SetDarkTitleBar($sender, ($script:EffectiveUiTheme -eq 'dark')) } catch { }
            try { Update-UiControlWindowThemes -Control $sender -Dark ($script:EffectiveUiTheme -eq 'dark') } catch { }
        })
    } catch { }
}

function Update-UiTheme {
    param([switch]$Force)
    $preference = 'system'
    try {
        if ($script:Settings -and $script:Settings.PSObject.Properties['Theme'] -and $script:Settings.Theme) { $preference = [string]$script:Settings.Theme }
    } catch { }
    $effective = Resolve-UiEffectiveTheme -Preference $preference
    if (-not $Force -and $script:UiPalette -and $script:EffectiveUiTheme -eq $effective) { return $false }
    $newPalette = Get-UiThemePalette -EffectiveTheme $effective
    $oldPalette = $script:UiPalette
    if ($oldPalette) {
        $bgRoles = @('Background', 'Surface', 'SurfaceMuted', 'Border', 'BorderStrong', 'Header', 'HeaderHover', 'HeaderPressed', 'DisabledFill', 'DangerSurface', 'DangerHover', 'DangerPressed', 'DangerBorder', 'Accent', 'AccentHover', 'AccentPressed', 'Success', 'Warning', 'Danger')
        $fgRoles = @('Text', 'Muted', 'Faint', 'SecondaryText', 'PathText', 'HeaderText', 'HeaderMuted', 'DisabledText', 'Accent', 'AccentHover', 'AccentPressed', 'Success', 'Warning', 'Danger', 'LogWarning')
        $bgMap = New-UiColorMap -OldPalette $oldPalette -NewPalette $newPalette -Roles $bgRoles
        $fgMap = New-UiColorMap -OldPalette $oldPalette -NewPalette $newPalette -Roles $fgRoles
        $forms = @()
        try { $forms = @([System.Windows.Forms.Application]::OpenForms) } catch { }
        foreach ($form in $forms) {
            if (-not $form -or $form.IsDisposed) { continue }
            try { Update-UiControlColors -Control $form -BackgroundMap $bgMap -ForegroundMap $fgMap } catch { }
            try {
                $isMain = $false
                if ($script:Form -and ($form -eq $script:Form)) { $isMain = $true }
                if ($isMain) { [WulUi.Native]::UseDarkTitleBar($form) }
                else { [WulUi.Native]::SetDarkTitleBar($form, ($effective -eq 'dark')) }
            } catch { }
            try { Update-UiControlWindowThemes -Control $form -Dark ($effective -eq 'dark') } catch { }
            try { $form.Invalidate($true) } catch { }
        }
    }
    $script:EffectiveUiTheme = $effective
    $script:UiPalette = $newPalette
    try { Reset-UiTrayIcons } catch { }
    if ($script:Form -and -not $script:Form.IsDisposed) {
        try { Update-UiState } catch { }
    }
    return $true
}

function Set-SettingsThemeChoice {
    param([string]$Theme)
    if ($script:SettingsThemeChangeBusy) { return }
    $choice = ([string]$Theme).ToLowerInvariant()
    if (@('system', 'light', 'dark') -notcontains $choice) { return }
    if (-not $script:Settings) { return }
    $oldChoice = 'system'
    try {
        if ($script:Settings.PSObject.Properties['Theme'] -and $script:Settings.Theme) { $oldChoice = ([string]$script:Settings.Theme).ToLowerInvariant() }
    } catch { }
    if ($oldChoice -eq $choice) { return }
    $script:SettingsThemeChangeBusy = $true
    try {
        $saved = $null
        $saveError = ''
        try { $saved = Save-AppSettingsPatch -Patch ([pscustomobject]@{ Theme = $choice }) } catch { $saveError = [string]$_.Exception.Message }
        if ($saveError) {
            $c = $script:SettingsUiControls
            if ($c) {
                try {
                    if ($oldChoice -eq 'light') { $c.ThemeLight.Checked = $true }
                    elseif ($oldChoice -eq 'dark') { $c.ThemeDark.Checked = $true }
                    else { $c.ThemeSystem.Checked = $true }
                } catch { }
            }
            Show-UiMessage ((T '保存设置文件失败: ') + $saveError) (T 'WinUpdateLock - 设置') 'Error'
            return
        }
        if ($saved) { $script:Settings = $saved }
        try { [void](Update-UiTheme) } catch { }
    } finally {
        $script:SettingsThemeChangeBusy = $false
    }
}

function Get-SettingsLanguageOptionFromIndex {
    param([int]$Index)
    if ($Index -eq 1) { return 'zh-CN' }
    if ($Index -eq 2) { return 'en-US' }
    return 'system'
}

function Set-SettingsLanguageComboChoice {
    param([string]$Choice)
    $c = $script:SettingsUiControls
    if (-not $c -or -not $c.LanguageCombo) { return }
    $index = 0
    if ($Choice -eq 'zh-CN') { $index = 1 } elseif ($Choice -eq 'en-US') { $index = 2 }
    try { $c.LanguageCombo.SelectedIndex = $index } catch { }
}

function Test-SettingsDialogOtherChanges {
    $c = $script:SettingsUiControls
    $b = $script:SettingsDialogBaseline
    if (-not $c -or -not $b) { return $true }
    try {
        if ([bool]$c.CloseTrayCheck.Checked -ne [bool]$b.CloseToTray) { return $true }
        if ([bool]$c.StartupCheck.Checked -ne [bool]$b.Startup) { return $true }
        if ([bool]$c.ReminderCheck.Checked -ne [bool]$b.ReminderCheck) { return $true }
        if ([int]$c.ReminderDay.Value -ne [int]$b.ReminderDay) { return $true }
        if ([int]$c.ReminderHour.Value -ne [int]$b.ReminderHour) { return $true }
        if ([int]$c.ReminderMinute.Value -ne [int]$b.ReminderMinute) { return $true }
        $launcher = 'none'
        if ($c.LauncherCurrent.Checked) { $launcher = 'currentUser' }
        elseif ($c.LauncherPublic.Checked) { $launcher = 'public' }
        if ($launcher -ne [string]$b.Launcher) { return $true }
        return $false
    } catch { return $true }
}

function Set-SettingsLanguageChoice {
    param([string]$Language)
    if ($script:SettingsLanguageChangeBusy) { return }
    $newOption = Resolve-AppLanguageOption -Value ([string]$Language)
    if (-not $newOption) { return }
    if (-not $script:Settings) { return }
    $oldOption = 'system'
    try {
        if ($script:Settings.PSObject.Properties['Language'] -and $script:Settings.Language) { $oldOption = Resolve-AppLanguageOption -Value ([string]$script:Settings.Language) }
    } catch { }
    if (-not $oldOption) { $oldOption = 'system' }
    if ($oldOption -eq $newOption) { return }
    $restartRequired = ((Resolve-AppLanguage -Setting $oldOption) -ne (Resolve-AppLanguage -Setting $newOption))
    $script:SettingsLanguageChangeBusy = $true
    try {
        if ($restartRequired) {
            $hasOtherChanges = $true
            try { $hasOtherChanges = Test-SettingsDialogOtherChanges } catch { $hasOtherChanges = $true }
            if ($hasOtherChanges) {
                $message = (T '切换界面语言会自动保存并重启程序；其他尚未保存的更改将不会保留。') + [Environment]::NewLine + [Environment]::NewLine + (T '继续？')
                $answer = [System.Windows.Forms.MessageBox]::Show($message, (T 'WinUpdateLock - 设置'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
                if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
                    Set-SettingsLanguageComboChoice -Choice $oldOption
                    return
                }
            }
        }
        $saved = $null
        $saveError = ''
        try { $saved = Save-AppSettingsPatch -Patch ([pscustomobject]@{ Language = $newOption }) } catch { $saveError = [string]$_.Exception.Message }
        if ($saveError) {
            Set-SettingsLanguageComboChoice -Choice $oldOption
            Show-UiMessage ((T '保存设置文件失败: ') + $saveError) (T 'WinUpdateLock - 设置') 'Error'
            return
        }
        if ($saved) { $script:Settings = $saved }
        if ($restartRequired) {
            $script:LanguageRestartPending = $true
            if ($script:SettingsDialog) {
                $script:SettingsDialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
                $script:SettingsDialog.Close()
            }
        }
    } finally {
        $script:SettingsLanguageChangeBusy = $false
    }
}

function Get-SettingsPathTooltipText {
    return ((T '设置保存在 ') + $script:SettingsFile + (T '；保存后立即生效。') + ' ' + (T '主题切换会立即生效并保存。') + ' ' + (T '界面和日志语言；选择后会自动保存；实际语言改变时程序会自动重启。'))
}

function Set-UiButtonStyle {
    param(
        [Parameter(Mandatory = $true)]$Button,
        [string]$Style = 'Secondary',
        $ParentColor = $null
    )
    if (-not $Button) { return }
    if ($null -eq $ParentColor) { $ParentColor = $script:UiPalette.Background }
    $Button.BackColor = $ParentColor
    $Button.CornerRadius = 10
    $Button.DisabledFillColor = $script:UiPalette.DisabledFill
    $Button.DisabledTextColor = $script:UiPalette.DisabledText
    $Button.DisabledBorderColor = $script:UiPalette.Border
    switch ($Style) {
        'Primary' {
            $Button.BorderThickness = 0
            $Button.FillColor = $script:UiPalette.Accent
            $Button.HoverColor = $script:UiPalette.AccentHover
            $Button.PressedColor = $script:UiPalette.AccentPressed
            $Button.ButtonTextColor = [System.Drawing.Color]::White
            $Button.ButtonBorderColor = [System.Drawing.Color]::Transparent
            $Button.FocusColor = [System.Drawing.Color]::White
        }
        'HeaderGhost' {
            $Button.BorderThickness = 0
            $Button.FillColor = [System.Drawing.Color]::Transparent
            $Button.HoverColor = $script:UiPalette.HeaderHover
            $Button.PressedColor = $script:UiPalette.HeaderPressed
            $Button.ButtonTextColor = $script:UiPalette.HeaderText
            $Button.ButtonBorderColor = [System.Drawing.Color]::Transparent
            $Button.FocusColor = [System.Drawing.Color]::White
        }
        'Ghost' {
            $Button.BorderThickness = 0
            $Button.FillColor = [System.Drawing.Color]::Transparent
            $Button.HoverColor = $script:UiPalette.DisabledFill
            $Button.PressedColor = $script:UiPalette.Border
            $Button.ButtonTextColor = $script:UiPalette.Text
            $Button.ButtonBorderColor = [System.Drawing.Color]::Transparent
            $Button.FocusColor = $script:UiPalette.Accent
        }
        'Danger' {
            $Button.BorderThickness = 1
            $Button.FillColor = $script:UiPalette.DangerSurface
            $Button.HoverColor = $script:UiPalette.DangerHover
            $Button.PressedColor = $script:UiPalette.DangerPressed
            $Button.ButtonTextColor = $script:UiPalette.Danger
            $Button.ButtonBorderColor = $script:UiPalette.DangerBorder
            $Button.FocusColor = $script:UiPalette.Danger
        }
        default {
            $Button.BorderThickness = 1
            $Button.FillColor = $script:UiPalette.Surface
            $Button.HoverColor = $script:UiPalette.DisabledFill
            $Button.PressedColor = $script:UiPalette.Border
            $Button.ButtonTextColor = $script:UiPalette.Text
            $Button.ButtonBorderColor = $script:UiPalette.BorderStrong
            $Button.FocusColor = $script:UiPalette.Accent
        }
    }
}

function Set-UiChildBackground {
    param(
        [Parameter(Mandatory = $true)]$Container,
        [Parameter(Mandatory = $true)][System.Drawing.Color]$Color
    )
    if (-not $Container) { return }
    foreach ($child in @($Container.Controls)) {
        if ($child -is [System.Windows.Forms.Label] -or
            $child -is [System.Windows.Forms.LinkLabel] -or
            $child -is [System.Windows.Forms.CheckBox] -or
            $child -is [System.Windows.Forms.RadioButton] -or
            $child -is [System.Windows.Forms.NumericUpDown] -or
            $child -is [System.Windows.Forms.DateTimePicker]) {
            try { $child.BackColor = $Color } catch { }
        }
        if ($child -is [System.Windows.Forms.CheckBox] -or
            $child -is [System.Windows.Forms.RadioButton] -or
            $child -is [System.Windows.Forms.NumericUpDown] -or
            $child -is [System.Windows.Forms.DateTimePicker]) {
            try { $child.ForeColor = $script:UiPalette.Text } catch { }
        }
        if ($child.HasChildren) { Set-UiChildBackground -Container $child -Color $Color }
    }
}

function New-UiStateIcon {
    param([System.Drawing.Color]$Color)
    $size = 32
    $bitmap = $null
    $graphics = $null
    $icon = $null
    $handle = [System.IntPtr]::Zero
    try {
        $base = $script:AppIcon.ToBitmap()
        $bitmap = New-Object System.Drawing.Bitmap($size, $size)
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.Clear([System.Drawing.Color]::Transparent)
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.DrawImage($base, 0, 0, $size, $size)
        $base.Dispose()
        $dot = 11
        $x = $size - $dot - 1
        $y = $size - $dot - 1
        $graphics.FillEllipse([System.Drawing.Brushes]::White, [single]($x - 1), [single]($y - 1), [single]($dot + 2), [single]($dot + 2))
        $brush = New-Object System.Drawing.SolidBrush($Color)
        $graphics.FillEllipse($brush, $x, $y, $dot, $dot)
        $brush.Dispose()
        $graphics.Dispose()
        $graphics = $null
        $handle = $bitmap.GetHicon()
        $temp = [System.Drawing.Icon]::FromHandle($handle)
        $icon = New-Object System.Drawing.Icon($temp, (New-Object System.Drawing.Size($size, $size)))
        $temp.Dispose()
    } catch {
        $icon = $null
    } finally {
        if ($graphics) { try { $graphics.Dispose() } catch { } }
        if ($bitmap) { try { $bitmap.Dispose() } catch { } }
        if ($handle -ne [System.IntPtr]::Zero) { try { [WulUi.Native]::DestroyIconHandle($handle) } catch { } }
    }
    return $icon
}

function Update-LogView {
    if (-not $script:LogBox) { return }
    $query = ''
    if ($script:LogSearchBox) { $query = [string]$script:LogSearchBox.Text }
    $query = $query.Trim()
    try {
        if ($query) {
            $pattern = [regex]::Escape($query)
            $lines = @(Get-Content -LiteralPath $script:LogFile -Tail 500 -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match $pattern })
            if ($lines.Count -gt 200) { $lines = @($lines | Select-Object -Last 200) }
            if ($lines.Count -gt 0) { $text = ($lines -join [Environment]::NewLine) }
            else { $text = (T '（没有匹配的日志）') }
        } else {
            $lines = @(Get-Content -LiteralPath $script:LogFile -Tail 25 -Encoding UTF8 -ErrorAction SilentlyContinue)
            if ($lines.Count -gt 0) { $text = ($lines -join [Environment]::NewLine) }
            else { $text = (T '（暂无日志）') }
        }
    } catch {
        $text = (T '（读取日志失败）')
    }
    if ($script:LogBox.Text -ne $text) {
        $script:LogBox.Text = $text
        $script:LogBox.SelectionStart = $script:LogBox.Text.Length
        $script:LogBox.ScrollToCaret()
    }
}

function Format-UpdateItem {
    param($Item)
    $kind = (T '软件')
    if ($Item.PSObject.Properties['IsFeature'] -and [bool]$Item.IsFeature) { $kind = (T '功能更新') }
    if ([int]$Item.Type -eq 2) {
        $kind = (T '驱动')
        if ($Item.DriverClass) { $kind = $kind + '/' + $Item.DriverClass }
    }
    $securityText = ''
    if ($Item.PSObject.Properties['IsSecurity'] -and [bool]$Item.IsSecurity) { $securityText = (T '[安全] ') }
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
    if ($script:CancelButton) {
        $script:CancelButton.Visible = $Busy
        $script:CancelButton.Enabled = ($Busy -and (-not $script:JobCancelRequested))
    }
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
    $palette = $script:UiPalette
    $state = Get-OverallState
    $stateText = (T '混合状态（建议重新锁定）')
    $stateColor = $palette.Danger
    $stateKey = 'Mixed'
    if ($state -eq 'Locked') {
        $stateText = (T '已锁定（Windows 更新已停用）')
        $stateColor = $palette.Success
        $stateKey = 'Locked'
    } elseif ($state -eq 'Unlocked') {
        $stateText = (T '未锁定（Windows 更新正常运转）')
        $stateColor = $palette.Warning
        $stateKey = 'Unlocked'
    }
    $shortState = (T '混合')
    if ($state -eq 'Locked') { $shortState = (T '已锁定') }
    elseif ($state -eq 'Unlocked') { $shortState = (T '未锁定') }
    if ($script:Tray) {
        try {
            $script:Tray.Text = 'WinUpdateLock - ' + $shortState
            if ($script:TrayIcons.ContainsKey($stateKey) -and $script:TrayIcons[$stateKey]) {
                $script:Tray.Icon = $script:TrayIcons[$stateKey]
            }
        } catch { }
    }
    if ($script:TrayStatusItem) { $script:TrayStatusItem.Text = (T '状态: ') + $shortState }
    if ($script:StatusLabel) {
        $script:StatusLabel.Text = $stateText
        $script:StatusLabel.ForeColor = $stateColor
    }
    if ($script:StatusCard) { $script:StatusCard.AccentColor = $stateColor }
    $detail = @()
    $serviceRows = @()
    foreach ($n in $script:ServiceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        $reg = Get-ServiceStartNumber -Name $n
        $status = (T '未找到')
        $startType = 'Unknown'
        if ($svc) {
            $status = [string]$svc.Status
            $startType = [string]$svc.StartType
        }
        $serviceRows += [ordered]@{ Name = $n; Status = $status; StartType = $startType; RegStart = $reg }
        $detail += ($n + ': ' + $status + ' / ' + $startType + ' (Start=' + $reg + ')')
    }
    for ($i = 0; $i -lt $script:ServiceStatusLabels.Count; $i++) {
        $label = $script:ServiceStatusLabels[$i]
        if (-not $label) { continue }
        if ($i -lt $serviceRows.Count) {
            $row = $serviceRows[$i]
            $label.Text = ('● ' + $row.Name + '  ' + $row.Status + ' / ' + $row.StartType)
            $healthy = ($row.Status -eq 'Stopped' -and $row.StartType -eq 'Disabled' -and [int]$row.RegStart -eq 4)
            if ($healthy) { $label.ForeColor = $palette.Success } else { $label.ForeColor = $palette.Warning }
        } else {
            $label.Text = ''
        }
    }
    $tasks = Get-TaskSnapshot
    $enabled = @($tasks | Where-Object { $_.State -ne 'Disabled' }).Count
    $disabled = @($tasks | Where-Object { $_.State -eq 'Disabled' }).Count
    $detail += ((T '更新任务: 可用/就绪=') + $enabled + (T '，禁用=') + $disabled)
    $policyOn = 0
    $policyTotal = 0
    foreach ($policyName in @($script:PolicyRootNames)) {
        $policyTotal++
        if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name $policyName) -eq 1) { $policyOn++ }
    }
    foreach ($policyName in @($script:PolicyAuNames)) {
        $policyTotal++
        if ((Get-PropertyOrNull -Path $script:PolicyAu -Name $policyName) -eq 1) { $policyOn++ }
    }
    $backupSummary = (T '不存在')
    if (Test-Path -LiteralPath $script:BackupFile) {
        $b = Read-Backup
        if ($b) {
            $backupSummary = (T '存在')
            try {
                $created = [datetime]$b.CreatedAt
                $backupSummary += ' (' + $created.ToString('yyyy-MM-dd HH:mm') + ')'
            } catch { }
        } else { $backupSummary = (T '读取失败') }
    }
    $detail += ((T '备份: ') + $backupSummary)
    if ($script:OverviewSummaryLabel) {
        $script:OverviewSummaryLabel.Text = (T '更新任务 ') + $enabled + (T ' 可用 / ') + $disabled + (T ' 禁用    ·    策略 ') + $policyOn + '/' + $policyTotal + (T '    ·    备份 ') + $backupSummary
    }
    if ($script:UiToolTip -and $script:StatusCard) {
        try { $script:UiToolTip.SetToolTip($script:StatusCard, ($detail -join [Environment]::NewLine)) } catch { }
    }
    if (-not $script:Busy) {
        if ($script:UpdateButton) { $script:UpdateButton.Enabled = $true }
        if ($script:LockButton) { $script:LockButton.Enabled = ($state -ne 'Locked') }
        if ($script:UnlockButton) { $script:UnlockButton.Enabled = ($state -ne 'Unlocked') }
        if ($script:RefreshButton) { $script:RefreshButton.Enabled = $true }
        if ($script:ExitButton) { $script:ExitButton.Enabled = $true }
    }
    Update-LogView
}

function Start-UiJob {
    param(
        [string]$Kind,
        [scriptblock]$JobScript,
        [object[]]$Arguments,
        [string]$BusyText,
        [switch]$Internal
    )
    if ($script:Busy -and (-not $Internal)) { return }
    Initialize-AppData
    Remove-Item -LiteralPath $script:JobStatusFile -Force -ErrorAction SilentlyContinue
    Clear-UiJobStopRequest
    $script:JobCancelRequested = $false
    $script:JobCancelReason = ''
    $script:JobStopRequestedAt = $null
    $script:JobForceStopAttempted = $false
    $script:JobBusyText = $BusyText
    $script:JobTimeoutSeconds = Get-UiJobTimeoutSeconds -Kind $Kind
    $script:JobStartedAt = $null
    Set-UiBusy -Busy $true -Text $BusyText
    $script:JobKind = $Kind
    $busyMessage = (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。')
    $lockErrorPrefix = (T '无法访问全机操作锁: ')
    $jobPayload = @{ Args = @($Arguments) } | ConvertTo-Json -Depth 5 -Compress
    $jobWrapper = {
        param($jobText, $jobPayload, $lockName, $waitMs, $statusFile, $busyMessage, $lockErrorPrefix)
        $acquired = $false
        $mutex = $null
        $innerArgs = @()
        try {
            try {
                $parsed = $jobPayload | ConvertFrom-Json
                if ($parsed -and $parsed.PSObject.Properties['Args']) { $innerArgs = @($parsed.Args) }
            } catch { }
            try {
                $mutex = New-Object System.Threading.Mutex($false, $lockName)
                try {
                    $acquired = $mutex.WaitOne([Math]::Max(0, [int]$waitMs))
                } catch [System.Threading.AbandonedMutexException] {
                    $acquired = $true
                }
            } catch {
                [ordered]@{ Ok = $false; Error = ($lockErrorPrefix + [string]$_.Exception.Message) } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
                return
            }
            if (-not $acquired) {
                [ordered]@{ Ok = $false; Error = $busyMessage } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
                return
            }
            $inner = [scriptblock]::Create([string]$jobText)
            & $inner @innerArgs
        } finally {
            if ($acquired -and $mutex) { try { $mutex.ReleaseMutex() } catch { } }
            if ($mutex) { try { $mutex.Dispose() } catch { } }
        }
    }
    try {
        $script:Job = Start-Job -ScriptBlock $jobWrapper -ArgumentList ([string]$JobScript), $jobPayload, $script:OperationLockName, $script:OperationLockWaitMs, $script:JobStatusFile, $busyMessage, $lockErrorPrefix
    } catch {
        $script:Job = $null
        $script:JobKind = ''
        $script:JobStartedAt = $null
        $script:JobTimeoutSeconds = 0
        $script:JobCancelRequested = $false
        $script:JobCancelReason = ''
        $script:JobStopRequestedAt = $null
        $script:JobForceStopAttempted = $false
        $script:JobBusyText = ''
        Clear-UiJobStopRequest
        Set-UiBusy -Busy $false
        try { Update-UiState } catch { }
        Show-UiMessage ((T '无法启动后台任务: ') + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $script:JobStartedAt = Get-Date
    if ($script:UiTimer) {
        $script:UiTimer.Interval = 250
        $script:UiTimer.Start()
    }
}

function Get-UiJobTimeoutSeconds {
    param([string]$Kind)
    $raw = [Environment]::GetEnvironmentVariable('WUL_TEST_JOB_TIMEOUT_SECONDS')
    if ($raw) {
        $value = 0
        if ([int]::TryParse($raw, [ref]$value) -and $value -gt 0) { return $value }
    }
    switch ($Kind) {
        'lock' { return 600 }
        'unlock' { return 600 }
        'relock' { return 600 }
        'query' { return 2400 }
        'install' { return 9000 }
        'repair' { return 1800 }
        'appcheck' { return 600 }
        'appinstall' { return 1800 }
        'recovery' { return 600 }
        'firstrun' { return 600 }
        default { return 1800 }
    }
}

function Get-UiJobStopGraceSeconds {
    param([string]$Kind)
    $raw = [Environment]::GetEnvironmentVariable('WUL_TEST_JOB_STOP_GRACE_SECONDS')
    if ($raw) {
        $value = 0
        if ([int]::TryParse($raw, [ref]$value) -and $value -gt 0) { return $value }
    }
    return 20
}

function Clear-UiJobStopRequest {
    if ($script:JobStopPowerShell) {
        try {
            if ($script:JobStopAsync -and $script:JobStopAsync.IsCompleted) {
                try { [void]$script:JobStopPowerShell.EndInvoke($script:JobStopAsync) } catch { }
                try { $script:JobStopPowerShell.Dispose() } catch { }
            }
        } catch { }
    }
    $script:JobStopPowerShell = $null
    $script:JobStopAsync = $null
}

function Request-UiJobCancel {
    param([string]$Reason = 'cancel')
    if (-not $script:Job -or $script:JobCancelRequested) { return }
    $state = [string]$script:Job.State
    if (@('Completed', 'Failed', 'Stopped') -contains $state) { return }
    $script:JobCancelRequested = $true
    $script:JobCancelReason = $Reason
    $script:JobStopRequestedAt = Get-Date
    if ($script:CancelButton) { $script:CancelButton.Enabled = $false }
    if ($script:BusyLabel) {
        if ($Reason -eq 'timeout') { $script:BusyLabel.Text = (T '后台任务超时，正在停止...') }
        else { $script:BusyLabel.Text = (T '正在停止后台任务...') }
        $script:BusyLabel.Visible = $true
    }
    try {
        $ps = [System.Management.Automation.PowerShell]::Create()
        [void]$ps.AddScript('param($targetJob) Stop-Job -Job $targetJob -ErrorAction SilentlyContinue')
        [void]$ps.AddArgument($script:Job)
        $script:JobStopPowerShell = $ps
        $script:JobStopAsync = $ps.BeginInvoke()
    } catch {
        $script:JobStopPowerShell = $null
        $script:JobStopAsync = $null
    }
}

function Stop-UiJobHostProcess {
    if (-not $script:Job) { return }
    try {
        $children = @(Get-CimInstance -ClassName Win32_Process -Filter ('ParentProcessId=' + $PID) -ErrorAction Stop)
        foreach ($child in $children) {
            if ($child.Name -ine 'powershell.exe') { continue }
            $cmd = [string]$child.CommandLine
            if ($cmd -match '(^|\s)-s(\s|$)') {
                try { Stop-Process -Id ([int]$child.ProcessId) -Force -ErrorAction SilentlyContinue } catch { }
            }
        }
    } catch { }
}

function Start-UiRecoveryJob {
    param([string]$OriginalKind, [string]$Reason)
    if ($Reason -eq 'timeout') { $notice = (T '后台任务已超时，已自动恢复 Windows 更新锁定状态。') }
    else { $notice = (T '后台任务已取消，已自动恢复 Windows 更新锁定状态。') }
    if ($OriginalKind -eq 'install') { $notice += (T ' Windows 更新安装可能尚未完成，请稍后重新查询更新状态。') }
    elseif ($OriginalKind -eq 'query') { $notice += (T ' 更新查询未完成。') }
    elseif ($OriginalKind -eq 'unlock') { $notice += (T ' 系统已重新锁定，永久解锁未完成。') }
    elseif ($OriginalKind -eq 'repair') { $notice += (T ' 修复未完成，请打开诊断与修复检查。') }
    $script:JobRecoveryNotice = $notice
    Start-UiJob -Kind 'recovery' -Internal -BusyText (T '正在恢复 Windows 更新锁定状态...') -Arguments @($script:CorePath, $script:JobStatusFile) -JobScript {
        param($corePath, $statusFile)
        $err = ''
        try {
            . $corePath
            if ((Get-OverallState) -ne 'Locked') { Invoke-Lock }
        } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Show-UiMessage {
    param([string]$Text, [string]$Title = 'WinUpdateLock', [string]$Icon = 'Information')
    $iconValue = [System.Windows.Forms.MessageBoxIcon]::Information
    if ($Icon -eq 'Error') { $iconValue = [System.Windows.Forms.MessageBoxIcon]::Error }
    if ($Icon -eq 'Warning') { $iconValue = [System.Windows.Forms.MessageBoxIcon]::Warning }
    [System.Windows.Forms.MessageBox]::Show($Text, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, $iconValue) | Out-Null
}

function Show-FirstRunSetupDialog {
    $palette = $script:UiPalette
    if ($palette) {
        $bg = $palette.Background
        $surface = $palette.Surface
        $fg = $palette.Text
        $muted = $palette.Muted
        $border = $palette.Border
    } else {
        $bg = [System.Drawing.Color]::White
        $surface = [System.Drawing.Color]::White
        $fg = [System.Drawing.Color]::FromArgb(30, 30, 30)
        $muted = [System.Drawing.Color]::FromArgb(90, 90, 90)
        $border = [System.Drawing.Color]::FromArgb(210, 210, 210)
    }
    $titleFont = Get-UiFont 15 -Bold
    $bodyFont = Get-UiFont 9
    $smallFont = Get-UiFont 8.5
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = (T 'WinUpdateLock 首次设置')
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.AutoScaleDimensions = New-Object System.Drawing.SizeF(96, 96)
    $dlg.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $dlg.ClientSize = New-Object System.Drawing.Size(640, 418)
    $dlg.BackColor = $bg
    $dlg.ForeColor = $fg
    $dlg.Font = $bodyFont
    $dlg.Add_Shown({ try { if ($script:EffectiveUiTheme -eq 'dark') { [WulUi.Native]::UseDarkTitleBar($dlg) } } catch { } })
    $title = New-Object System.Windows.Forms.Label
    $title.Location = New-Object System.Drawing.Point(24, 20)
    $title.Size = New-Object System.Drawing.Size(592, 32)
    $title.Font = $titleFont
    $title.ForeColor = $fg
    $title.BackColor = $bg
    $title.Text = (T '欢迎使用 WinUpdateLock')
    $dlg.Controls.Add($title)
    $deploy = New-Object System.Windows.Forms.Label
    $deploy.Location = New-Object System.Drawing.Point(24, 60)
    $deploy.Size = New-Object System.Drawing.Size(592, 22)
    $deploy.Font = $smallFont
    $deploy.ForeColor = $muted
    $deploy.BackColor = $bg
    $deploy.AutoEllipsis = $true
    $deploy.Text = ((T '受保护运行文件已部署到：') + [string]$script:AppRoot)
    $dlg.Controls.Add($deploy)
    $intro = New-Object System.Windows.Forms.Label
    $intro.Location = New-Object System.Drawing.Point(24, 98)
    $intro.Size = New-Object System.Drawing.Size(592, 22)
    $intro.Font = $bodyFont
    $intro.ForeColor = $fg
    $intro.BackColor = $bg
    $intro.Text = (T '请选择首次启动要完成的操作（之后都可以在“设置...”中修改）：')
    $dlg.Controls.Add($intro)
    $chkLock = New-Object System.Windows.Forms.CheckBox
    $chkLock.Location = New-Object System.Drawing.Point(24, 132)
    $chkLock.Size = New-Object System.Drawing.Size(580, 24)
    $chkLock.Font = $bodyFont
    $chkLock.ForeColor = $fg
    $chkLock.BackColor = $bg
    $chkLock.Text = (T '立即锁定 Windows 更新（推荐）')
    $chkLock.Checked = $true
    $chkLock.TabIndex = 0
    $dlg.Controls.Add($chkLock)
    $lockDesc = New-Object System.Windows.Forms.Label
    $lockDesc.Location = New-Object System.Drawing.Point(46, 158)
    $lockDesc.Size = New-Object System.Drawing.Size(560, 34)
    $lockDesc.Font = $smallFont
    $lockDesc.ForeColor = $muted
    $lockDesc.BackColor = $bg
    $lockDesc.Text = (T '首次锁定会备份当前 Windows 更新设置并停用更新；以后点“我要更新...”即可临时解锁，更新完成后自动重新锁定。')
    $dlg.Controls.Add($lockDesc)
    $chkDesktop = New-Object System.Windows.Forms.CheckBox
    $chkDesktop.Location = New-Object System.Drawing.Point(24, 202)
    $chkDesktop.Size = New-Object System.Drawing.Size(580, 24)
    $chkDesktop.Font = $bodyFont
    $chkDesktop.ForeColor = $fg
    $chkDesktop.BackColor = $bg
    $chkDesktop.Text = (T '在当前用户桌面创建快捷方式')
    $chkDesktop.Checked = $true
    $chkDesktop.TabIndex = 1
    $dlg.Controls.Add($chkDesktop)
    $desktopDesc = New-Object System.Windows.Forms.Label
    $desktopDesc.Location = New-Object System.Drawing.Point(46, 228)
    $desktopDesc.Size = New-Object System.Drawing.Size(560, 34)
    $desktopDesc.Font = $smallFont
    $desktopDesc.ForeColor = $muted
    $desktopDesc.BackColor = $bg
    $desktopDesc.Text = (T '之后可从桌面图标打开 WinUpdateLock；也可稍后在设置中改为公共桌面。')
    $dlg.Controls.Add($desktopDesc)
    $chkStartup = New-Object System.Windows.Forms.CheckBox
    $chkStartup.Location = New-Object System.Drawing.Point(24, 272)
    $chkStartup.Size = New-Object System.Drawing.Size(580, 24)
    $chkStartup.Font = $bodyFont
    $chkStartup.ForeColor = $fg
    $chkStartup.BackColor = $bg
    $chkStartup.Text = (T '登录 Windows 时自动启动到托盘')
    $chkStartup.Checked = $true
    $chkStartup.TabIndex = 2
    $dlg.Controls.Add($chkStartup)
    $startupDesc = New-Object System.Windows.Forms.Label
    $startupDesc.Location = New-Object System.Drawing.Point(46, 298)
    $startupDesc.Size = New-Object System.Drawing.Size(560, 34)
    $startupDesc.Font = $smallFont
    $startupDesc.ForeColor = $muted
    $startupDesc.BackColor = $bg
    $startupDesc.Text = (T '登录后在后台运行并显示托盘状态；可随时在设置中关闭，不影响已经生效的锁定。')
    $dlg.Controls.Add($startupDesc)
    $btnStart = New-Object WulUi.FlatButton
    $btnStart.Text = (T '开始使用')
    $btnStart.Location = New-Object System.Drawing.Point(412, 360)
    $btnStart.Size = New-Object System.Drawing.Size(100, 34)
    $btnStart.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btnStart.TabIndex = 3
    Set-UiButtonStyle -Button $btnStart -Style 'Primary' -ParentColor $bg
    $dlg.Controls.Add($btnStart)
    $btnSkip = New-Object WulUi.FlatButton
    $btnSkip.Text = (T '跳过设置')
    $btnSkip.Location = New-Object System.Drawing.Point(520, 360)
    $btnSkip.Size = New-Object System.Drawing.Size(96, 34)
    $btnSkip.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $btnSkip.TabIndex = 4
    Set-UiButtonStyle -Button $btnSkip -Style 'Secondary' -ParentColor $bg
    $dlg.Controls.Add($btnSkip)
    $dlg.AcceptButton = $btnStart
    $dlg.CancelButton = $btnSkip
    $dlg.ActiveControl = $btnStart
    $dlg.TopMost = $true
    $showResult = $dlg.ShowDialog($script:Form)
    $choices = $null
    if ($showResult -eq [System.Windows.Forms.DialogResult]::OK) {
        $choices = [pscustomobject]@{
            LockUpdate = [bool]$chkLock.Checked
            CreateDesktopShortcut = [bool]$chkDesktop.Checked
            EnableStartup = [bool]$chkStartup.Checked
        }
    }
    try { $dlg.Dispose() } catch { }
    return $choices
}

function Show-FirstRunSummary {
    param($Result, [string]$FatalError = '')
    if ($FatalError -or -not $Result) {
        $msg = (T '首次设置未完成：')
        if ($FatalError) { $msg += [Environment]::NewLine + $FatalError }
        Show-UiMessage $msg (T 'WinUpdateLock 首次设置') 'Warning'
        return
    }
    $lines = New-Object System.Collections.Generic.List[string]
    $problems = $false
    if ($Result.LockRequested) {
        if ($Result.Locked) { $lines.Add((T 'Windows 更新：已锁定')) }
        elseif ($Result.LockError) { $lines.Add(((T 'Windows 更新：锁定失败：') + [string]$Result.LockError)); $problems = $true }
        else { $lines.Add((T 'Windows 更新：未确认锁定，请打开诊断与修复检查。')); $problems = $true }
    } else {
        $lines.Add((T 'Windows 更新：未选择锁定（保持当前状态）'))
    }
    if ($Result.DesktopRequested) {
        if ($Result.DesktopCreated) { $lines.Add((T '桌面快捷方式：已创建')) }
        elseif ($Result.DesktopError) { $lines.Add(((T '桌面快捷方式：未创建：') + [string]$Result.DesktopError)); $problems = $true }
        else { $lines.Add((T '桌面快捷方式：未创建')); $problems = $true }
    } else {
        $lines.Add((T '桌面快捷方式：未选择'))
    }
    if ($Result.StartupRequested) {
        if ($Result.StartupEnabled) { $lines.Add((T '登录启动：已开启')) }
        elseif ($Result.StartupError) { $lines.Add(((T '登录启动：未开启：') + [string]$Result.StartupError)); $problems = $true }
        else { $lines.Add((T '登录启动：未开启')); $problems = $true }
    } else {
        $lines.Add((T '登录启动：未选择'))
    }
    $lines.Add('')
    $lines.Add((T '这些选项之后都可以在“设置...”中修改。'))
    if ($problems) {
        $lines.Insert(0, (T '首次设置部分完成，请查看下面的问题：'))
        $lines.Insert(1, '')
        Show-UiMessage ($lines -join [Environment]::NewLine) (T 'WinUpdateLock 首次设置') 'Warning'
    } else {
        Show-UiMessage ($lines -join [Environment]::NewLine) (T 'WinUpdateLock 首次设置完成') 'Information'
    }
}

function Start-FirstRunSetup {
    $choices = Show-FirstRunSetupDialog
    if (-not $choices -or (-not $choices.LockUpdate -and -not $choices.CreateDesktopShortcut -and -not $choices.EnableStartup)) {
        Show-UiMessage (T '已跳过首次设置。可点击主界面的“锁定更新”；桌面快捷方式和登录启动可在“设置...”中开启。') (T 'WinUpdateLock 首次设置') 'Information'
        return
    }
    Start-UiJob -Kind 'firstrun' -BusyText (T '正在完成首次设置，请稍候...') -Arguments @($script:CorePath, $script:JobStatusFile, [bool]$choices.LockUpdate, [bool]$choices.CreateDesktopShortcut, [bool]$choices.EnableStartup) -JobScript {
        param($corePath, $statusFile, $lockUpdate, $createDesktop, $enableStartup)
        $payload = $null
        try {
            . $corePath
            $res = Invoke-UpdateFirstRunActions -LockUpdate ([bool]$lockUpdate) -CreateDesktopShortcut ([bool]$createDesktop) -EnableStartup ([bool]$enableStartup)
            $payload = [ordered]@{ Ok = $true; Error = ''; Result = $res }
        } catch {
            $payload = [ordered]@{ Ok = $false; Error = [string]$_.Exception.Message; Result = $null }
        }
        $payload | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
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
    $script:SelDialog.Text = (T '选择要安装的更新')
    $script:SelDialog.ClientSize = New-Object System.Drawing.Size(620, 430)
    $script:SelDialog.StartPosition = 'CenterParent'
    $script:SelDialog.FormBorderStyle = 'FixedDialog'
    $script:SelDialog.MaximizeBox = $false
    $script:SelDialog.MinimizeBox = $false
    $script:SelDialog.BackColor = $script:UiPalette.Background
    $script:SelDialog.Font = Get-UiFont 9.5

    $note = (T '请勾选要安装的更新。Windows 更新已临时开放，但自动更新任务保持关闭；取消会立即重新上锁。')
    if ($FeatureCount -gt 0) {
        $note += [Environment]::NewLine + ((T '有 ') + $FeatureCount + (T ' 个功能更新/大版本升级，默认隐藏；勾选“显示功能更新”后可选择。'))
    }
    $note += [Environment]::NewLine + ((T '如果 ') + $script:UpdateWatchdogMinutes + (T ' 分钟内不操作，将自动重新上锁。'))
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
    $lbl.BackColor = $script:UiPalette.Background
    $lbl.ForeColor = $script:UiPalette.Text
    $script:SelDialog.Controls.Add($lbl)

    $script:SelFeatureCheck = New-Object System.Windows.Forms.CheckBox
    $script:SelFeatureCheck.Text = (T '显示功能更新（大版本升级，可能耗时更长并需要重启）')
    $script:SelFeatureCheck.Location = New-Object System.Drawing.Point(16, ($listY - 26))
    $script:SelFeatureCheck.AutoSize = $true
    $script:SelFeatureCheck.BackColor = $script:UiPalette.Background
    $script:SelFeatureCheck.Visible = ($FeatureCount -gt 0)
    $script:SelFeatureCheck.Add_CheckedChanged({ Update-UpdateSelectionList })
    $script:SelDialog.Controls.Add($script:SelFeatureCheck)

    $script:SelList = New-Object System.Windows.Forms.CheckedListBox
    $script:SelList.Location = New-Object System.Drawing.Point(16, $listY)
    $script:SelList.Size = New-Object System.Drawing.Size(588, $listHeight)
    $script:SelList.CheckOnClick = $true
    $script:SelList.BackColor = $script:UiPalette.Surface
    $script:SelList.ForeColor = $script:UiPalette.Text
    $script:SelList.HorizontalScrollbar = $true
    $script:SelList.IntegralHeight = $false
    $script:SelDialog.Controls.Add($script:SelList)
    Update-UpdateSelectionList

    $script:SelAutoRestartCheck = New-Object System.Windows.Forms.CheckBox
    $script:SelAutoRestartCheck.Text = (T '更新完成后如需重启，60 秒后自动重启（可用 shutdown /a 取消）')
    $script:SelAutoRestartCheck.Location = New-Object System.Drawing.Point(16, 336)
    $script:SelAutoRestartCheck.AutoSize = $true
    $script:SelAutoRestartCheck.BackColor = $script:UiPalette.Background
    $script:SelDialog.Controls.Add($script:SelAutoRestartCheck)

    $btnAll = New-Object WulUi.FlatButton
    $btnAll.Text = (T '全选')
    $btnAll.Location = New-Object System.Drawing.Point(16, 374)
    $btnAll.Size = New-Object System.Drawing.Size(76, 34)
    Set-UiButtonStyle -Button $btnAll -Style 'Secondary'
    $btnAll.Add_Click({
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) { $script:SelList.SetItemChecked($i, $true) }
    })
    $script:SelDialog.Controls.Add($btnAll)

    $btnNone = New-Object WulUi.FlatButton
    $btnNone.Text = (T '清空')
    $btnNone.Location = New-Object System.Drawing.Point(100, 374)
    $btnNone.Size = New-Object System.Drawing.Size(76, 34)
    Set-UiButtonStyle -Button $btnNone -Style 'Secondary'
    $btnNone.Add_Click({
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) { $script:SelList.SetItemChecked($i, $false) }
    })
    $script:SelDialog.Controls.Add($btnNone)

    $btnSecurity = New-Object WulUi.FlatButton
    $btnSecurity.Text = (T '只选安全更新')
    $btnSecurity.Location = New-Object System.Drawing.Point(188, 374)
    $btnSecurity.Size = New-Object System.Drawing.Size(120, 34)
    Set-UiButtonStyle -Button $btnSecurity -Style 'Secondary'
    $btnSecurity.Add_Click({
        $visibleSecurity = 0
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) {
            $orig = [int]$script:SelShownIndices[$i]
            $it = $script:SelItems[$orig]
            if ($it.PSObject.Properties['IsSecurity'] -and [bool]$it.IsSecurity) { $visibleSecurity++ }
        }
        if ($visibleSecurity -eq 0) {
            Show-UiMessage (T '当前显示的项目中没有安全更新。') 'WinUpdateLock' 'Information'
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

    $btnInstall = New-Object WulUi.FlatButton
    $btnInstall.Text = (T '安装选中项')
    $btnInstall.Location = New-Object System.Drawing.Point(368, 374)
    $btnInstall.Size = New-Object System.Drawing.Size(112, 34)
    Set-UiButtonStyle -Button $btnInstall -Style 'Primary'
    $btnInstall.Add_Click({
        $sel = @()
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) {
            if ($script:SelList.GetItemChecked($i)) { $sel += [int]$script:SelShownIndices[$i] }
        }
        if ($sel.Count -eq 0) {
            Show-UiMessage (T '请至少选择一个更新。') 'WinUpdateLock' 'Warning'
            return
        }
        $script:SelResult = @($sel)
        $script:SelDialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $script:SelDialog.Close()
    })
    $script:SelDialog.Controls.Add($btnInstall)
    $script:SelDialog.AcceptButton = $btnInstall

    $btnCancel = New-Object WulUi.FlatButton
    $btnCancel.Text = (T '取消并上锁')
    $btnCancel.Location = New-Object System.Drawing.Point(488, 374)
    $btnCancel.Size = New-Object System.Drawing.Size(116, 34)
    Set-UiButtonStyle -Button $btnCancel -Style 'Secondary'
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

    Initialize-UiDpiScale -Form $script:SelDialog
    Set-UiDialogChrome -Form $script:SelDialog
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
        Show-UiMessage (T '查询结果文件不存在。') 'WinUpdateLock' 'Error'
        return
    }
    $data = $null
    try {
        $data = Get-Content -LiteralPath $script:QueryFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Show-UiMessage ((T '读取查询结果失败: ') + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $items = @($data.Items)
    if ($items.Count -eq 0) {
        Show-UiMessage (T '当前没有可用的 Windows 更新。') 'WinUpdateLock' 'Information'
        return
    }
    $featureCount = @($items | Where-Object { $_.PSObject.Properties['IsFeature'] -and [bool]$_.IsFeature }).Count
    $indices = Show-UpdateSelection -Items $items -FeatureCount $featureCount
    if ($script:SelTimedOut) {
        Update-UiState
        Show-UiMessage (T '等待超时，Windows 更新已自动重新上锁，本次更新选择已取消。') 'WinUpdateLock' 'Information'
    }
    if ($null -eq $indices) { $indices = @() }
    $indices = @($indices)
    $script:PendingAutoRestart = $false
    if ($indices.Count -gt 0) { $script:PendingAutoRestart = [bool]$script:SelAutoRestart }
    if ($indices.Count -eq 0) {
        Start-UiJob -Kind 'relock' -BusyText (T '正在重新上锁...') -Arguments @($script:CorePath, $script:JobStatusFile, 'relock') -JobScript {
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
    Start-UiJob -Kind 'install' -BusyText (T '正在下载并安装更新，完成后会自动重新上锁...') -Arguments @($script:CorePath, $script:JobStatusFile, $script:SelectionFile, $script:InstallFile) -JobScript {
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
            $relockState = 'Unknown'
            try { $relockState = [string](Get-OverallState) } catch { $relockState = 'Unknown' }
            if ($relockState -ne 'Locked') {
                try { Invoke-Lock } catch {
                    if (-not $err) { $err = [string]$_.Exception.Message }
                }
                try { $relockState = [string](Get-OverallState) } catch { $relockState = 'Unknown' }
            }
            if ($relockState -eq 'Locked') {
                try { Remove-UpdateWatchdog } catch { }
            } else {
                $ok = $false
                $relockError = (T '重新上锁失败（当前状态: ') + $relockState + (T '）。')
                if ($err) { $err += [Environment]::NewLine + $relockError } else { $err = $relockError }
            }
        }
        [ordered]@{ Ok = $ok; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Show-InstallResult {
    $pendingAutoRestart = [bool]$script:PendingAutoRestart
    $script:PendingAutoRestart = $false
    if (-not (Test-Path -LiteralPath $script:InstallFile)) {
        Show-UiMessage (T '安装结果文件不存在。') 'WinUpdateLock' 'Error'
        return
    }
    try {
        $r = Get-Content -LiteralPath $script:InstallFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Show-UiMessage ((T '读取安装结果失败: ') + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $lines = @()
    if ($r.Error) { $lines += ((T '错误: ') + [string]$r.Error) }
    $lines += ((T '下载: ') + [string]$r.DownloadText + (T '；安装: ') + [string]$r.InstallText)
    if ($r.RebootRequired) { $lines += (T '系统需要重启才能完成安装（本工具已经重新上锁）。') }
    else { $lines += (T '不需要重启。') }
    if ($r.Missing) {
        $missing = @($r.Missing)
        if ($missing.Count -gt 0) { $lines += ((T '未找到的更新: ') + ($missing -join '; ')) }
    }
    foreach ($d in @($r.Details)) {
        if ($d) { $lines += ([string]$d.Title + ' -> ' + [string]$d.Text) }
    }
    if ($pendingAutoRestart) {
        $lockState = ''
        try { $lockState = Get-OverallState } catch { }
        if (Test-UpdateAutoRestartNeeded -InstallResult $r -Requested $true -LockState $lockState) {
            try {
                $shutdownPath = [IO.Path]::Combine([Environment]::SystemDirectory, 'shutdown.exe')
                $shutdownProc = Start-Process -FilePath $shutdownPath -ArgumentList (Get-UpdateAutoRestartArguments) -WindowStyle Hidden -PassThru -Wait -ErrorAction Stop
                if ($shutdownProc.ExitCode -ne 0) { throw ((T 'shutdown.exe 退出码: ') + $shutdownProc.ExitCode) }
                $lines += (T '已计划在 60 秒后自动重启（需要取消时，请在命令行运行 shutdown /a）。')
                Write-AppLog (T '已安排 60 秒后自动重启。')
            } catch {
                $lines += ((T '自动重启安排失败: ') + $_.Exception.Message)
                Write-AppLog ((T '自动重启安排失败: ') + $_.Exception.Message) 'ERROR'
            }
        } elseif ($r.RebootRequired) {
            $lines += (T '已勾选自动重启，但本次未自动重启（需要安装完全成功且系统已重新上锁）。')
        }
    }
    Show-UiMessage ($lines -join [Environment]::NewLine) (T '更新结果')
}

function Check-UiJob {
    if (-not $script:Job) { return }
    $state = [string]$script:Job.State
    $terminal = @('Completed', 'Failed', 'Stopped') -contains $state
    if (-not $terminal) {
        if ($script:JobCancelRequested) {
            if (-not $script:JobForceStopAttempted -and $script:JobStopRequestedAt) {
                $grace = Get-UiJobStopGraceSeconds -Kind $script:JobKind
                if (((Get-Date) - $script:JobStopRequestedAt).TotalSeconds -ge $grace) {
                    $script:JobForceStopAttempted = $true
                    Stop-UiJobHostProcess
                }
            }
            return
        }
        if ($script:JobStartedAt -and $script:JobTimeoutSeconds -gt 0) {
            if (((Get-Date) - $script:JobStartedAt).TotalSeconds -ge $script:JobTimeoutSeconds) {
                Request-UiJobCancel -Reason 'timeout'
            }
        }
        return
    }
    $job = $script:Job
    $kind = $script:JobKind
    $cancelRequested = [bool]$script:JobCancelRequested
    $cancelReason = [string]$script:JobCancelReason
    $script:Job = $null
    $script:JobKind = ''
    $script:JobStartedAt = $null
    $script:JobTimeoutSeconds = 0
    $script:JobCancelRequested = $false
    $script:JobCancelReason = ''
    $script:JobStopRequestedAt = $null
    $script:JobForceStopAttempted = $false
    $script:JobBusyText = ''
    Clear-UiJobStopRequest
    if ($script:UiTimer) { $script:UiTimer.Interval = 1000 }
    $jobErrors = @()
    try { Receive-Job -Job $job -ErrorAction SilentlyContinue -ErrorVariable jobErrors | Out-Null } catch { }
    try { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue } catch { }
    $status = $null
    if (Test-Path -LiteralPath $script:JobStatusFile) {
        try { $status = Get-Content -LiteralPath $script:JobStatusFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    }
    $canceled = $cancelRequested -and (($state -eq 'Stopped') -or (-not $status) -or (-not $status.Ok))
    if ($canceled) {
        $isTimeout = ($cancelReason -eq 'timeout')
        $recoveryKinds = @('lock', 'unlock', 'relock', 'query', 'install', 'repair')
        if ($recoveryKinds -contains $kind) {
            Start-UiRecoveryJob -OriginalKind $kind -Reason $cancelReason
            return
        }
        Set-UiBusy -Busy $false
        Update-UiState
        if ($kind -eq 'appinstall') {
            if ($isTimeout) { $msg = (T '软件更新已超时，程序文件可能未完整更新。请重新打开程序并检查版本；如无法启动，请重新下载完整包。') }
            else { $msg = (T '软件更新已取消，程序文件可能未完整更新。请重新打开程序并检查版本；如无法启动，请重新下载完整包。') }
        } elseif ($kind -eq 'recovery') {
            if ($isTimeout) { $msg = (T '恢复 Windows 更新锁定状态的任务已超时。请打开诊断与修复检查当前状态。') }
            else { $msg = (T '恢复 Windows 更新锁定状态的任务已取消。请打开诊断与修复检查当前状态。') }
        } elseif ($kind -eq 'appcheck') {
            if ($isTimeout) { $msg = (T '软件更新检查已超时。') }
            else { $msg = (T '软件更新检查已取消。') }
        } elseif ($kind -eq 'firstrun') {
            $msg = (T '首次设置已取消；已选择的操作可能已部分生效，请检查当前状态。')
        } else {
            if ($isTimeout) { $msg = (T '后台任务已超时。') }
            else { $msg = (T '后台任务已取消。') }
        }
        $script:JobRecoveryNotice = ''
        $icon = 'Information'
        if ($isTimeout -or $kind -eq 'appinstall' -or $kind -eq 'recovery') { $icon = 'Warning' }
        Show-UiMessage $msg 'WinUpdateLock' $icon
        return
    }
    Set-UiBusy -Busy $false
    Update-UiState
    if (-not $status -or -not $status.Ok) {
        $msg = (T '后台任务失败。')
        if ($status -and $status.Error) { $msg = [string]$status.Error }
        elseif ($jobErrors.Count -gt 0) { $msg = [string]$jobErrors[0] }
        if ($kind -eq 'recovery' -and $script:JobRecoveryNotice) {
            $msg = $script:JobRecoveryNotice + [Environment]::NewLine + $msg
            $script:JobRecoveryNotice = ''
        }
        $script:PendingAutoRestart = $false
        if ($kind -eq 'firstrun') {
            Show-FirstRunSummary -Result $null -FatalError $msg
            return
        }
        Show-UiMessage $msg 'WinUpdateLock' 'Error'
        return
    }
    switch ($kind) {
        'firstrun' { Show-FirstRunSummary -Result $status.Result; return }
        'query' { Invoke-UpdateQueryResult }
        'install' { Show-InstallResult }
        'appcheck' { Show-AppUpdateCheckResult }
        'appinstall' { Show-AppUpdateInstallResult }
        'repair' { Show-UpdateRepairResult }
        'recovery' {
            $notice = [string]$script:JobRecoveryNotice
            $script:JobRecoveryNotice = ''
            if (-not $notice) { $notice = (T '已恢复 Windows 更新锁定状态。') }
            Show-UiMessage $notice 'WinUpdateLock' 'Information'
        }
        default {
            if (-not $script:Form.Visible -and $script:Tray) {
                $st = Get-OverallState
                $tip = (T '操作完成。')
                if ($st -eq 'Locked') { $tip = (T 'Windows 更新已锁定。') }
                elseif ($st -eq 'Unlocked') { $tip = (T 'Windows 更新已解锁（永久）。') }
                $script:Tray.BalloonTipTitle = 'WinUpdateLock'
                $script:Tray.BalloonTipText = $tip
                $script:Tray.ShowBalloonTip(1500)
            }
        }
    }
}

function Start-UpdateQuery {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $script:PendingAutoRestart = $false
    Remove-Item -LiteralPath $script:QueryFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'query' -BusyText (T '正在解锁并查询 Windows 更新，请稍候...') -Arguments @($script:CorePath, $script:JobStatusFile, $script:QueryFile) -JobScript {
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
    Start-UiJob -Kind 'relock' -BusyText (T '正在重新上锁...') -Arguments @($script:CorePath, $script:JobStatusFile) -JobScript {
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
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show((T '锁定 Windows 更新？') + [Environment]::NewLine + (T '会备份当前状态并立即停止更新功能。'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Start-UiJob -Kind 'lock' -BusyText (T '正在锁定 Windows 更新...') -Arguments @($script:CorePath, $script:JobStatusFile, 'lock') -JobScript {
        param($corePath, $statusFile, $action)
        $err = ''
        try { . $corePath; Invoke-Lock } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Invoke-UnlockFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show((T '永久解锁？') + [Environment]::NewLine + (T '系统会恢复自动更新；以后需要手动再点“锁定更新”。'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Start-UiJob -Kind 'unlock' -BusyText (T '正在解锁 Windows 更新...') -Arguments @($script:CorePath, $script:JobStatusFile, 'unlock') -JobScript {
        param($corePath, $statusFile, $action)
        $err = ''
        try { . $corePath; Invoke-Unlock } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = ($err -eq ''); Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Invoke-CancelUiJobFromUi {
    if (-not $script:Busy -or -not $script:Job) { return }
    if ($script:JobCancelRequested) { return }
    $state = [string]$script:Job.State
    if (@('Completed', 'Failed', 'Stopped') -contains $state) { return }
    if ($script:JobKind -eq 'install') {
        $ans = [System.Windows.Forms.MessageBox]::Show((T '取消正在进行的 Windows 更新安装，可能导致安装未完成。确定要停止等待并恢复锁定吗？'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    } elseif ($script:JobKind -eq 'appinstall') {
        $ans = [System.Windows.Forms.MessageBox]::Show((T '取消软件更新可能导致程序文件不完整。确定要取消吗？'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }
    Request-UiJobCancel -Reason 'cancel'
}

function Show-ShortcutHelp {
    $lines = @(
        (T 'WinUpdateLock 快捷键'),
        '',
        (T 'F1            显示此帮助'),
        (T 'F5            刷新状态'),
        (T 'F6            诊断与修复（含自动查找）'),
        (T 'F7            开启/关闭每月更新提醒'),
        (T 'F8            设置...'),
        (T 'Ctrl+F        筛选最近操作日志'),
        (T 'Ctrl+E        我要更新...'),
        (T 'Ctrl+L        锁定更新'),
        (T 'Ctrl+U        永久解锁'),
        (T 'Ctrl+Shift+U  检查软件更新'),
        '',
        (T '“更多...”菜单中还有：检查软件更新、快捷键、设置、诊断与修复、每月更新提醒、卸载 WinUpdateLock。')
    )
    Show-UiMessage ($lines -join [Environment]::NewLine) (T 'WinUpdateLock - 快捷键') 'Information'
}

function Open-SettingsDialog {
    if ($script:Busy -or (Test-UiModalActive) -or $script:SettingsDialog) { return }
    Show-SettingsDialog
}

function Update-SettingsPathUi {
    $c = $script:SettingsUiControls
    if (-not $c -or -not $c.SettingsPathInfo) { return }
    $c.SettingsPathInfo.Text = (T '设置保存在 ') + $script:SettingsFile + (T '。')
    try { $c.SettingsTip.SetToolTip($c.SettingsPathInfo, (Get-SettingsPathTooltipText)) } catch { }
}

function Update-SettingsLauncherHint {
    $c = $script:SettingsUiControls
    if (-not $c) { return }
    if ($c.LauncherNone.Checked) {
        $c.LauncherPathLabel.Text = (T '保存后不会在桌面创建启动器；本程序创建的桌面启动器会被移除。')
        return
    }
    $location = 'currentUser'
    if ($c.LauncherPublic.Checked) { $location = 'public' }
    try {
        $path = Get-UpdateDesktopLauncherPath -Location $location
        $c.LauncherPathLabel.Text = (T '保存后创建/更新: ') + $path
    } catch {
        $c.LauncherPathLabel.Text = ((T '无法确定桌面路径: ') + $_.Exception.Message)
    }
}

function Restart-WinUpdateLockGui {
    if (-not $script:Form) { return }
    if ($script:Busy) { Show-UiMessage (T '操作进行中，无法立即重启。请完成后关闭并重新打开程序。') 'WinUpdateLock' 'Warning'; return }
    $mutex = $script:InstanceMutex
    $script:InstanceMutex = $null
    if ($mutex) {
        try { $mutex.ReleaseMutex() } catch { }
        try { $mutex.Dispose() } catch { }
    }
    $argList = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $PSCommandPath + '"'))
    if ($Hidden) { $argList += '-Hidden' }
    $script:ExitRequested = $true
    $restartError = ''
    try {
        $newProc = Start-Process -FilePath $script:PowerShellExePath -ArgumentList $argList -WorkingDirectory $PSScriptRoot -PassThru -ErrorAction Stop
        $newProcessAlive = $false
        try {
            if ($newProc.WaitForInputIdle(2000)) {
                $newProcessAlive = $true
            } else {
                $newProcessAlive = -not $newProc.HasExited
            }
        } catch {
            $newProcessAlive = -not $newProc.HasExited
        }
        if (-not $newProcessAlive) {
            $restartError = (T '新进程启动后立即退出。')
        }
    } catch {
        $restartError = [string]$_.Exception.Message
    }
    if ($restartError) {
        $script:ExitRequested = $false
        try {
            $createdNew = $false
            $reacquired = [System.Threading.Mutex]::new($true, 'WinUpdateLock-GUI', [ref]$createdNew)
            if ($createdNew) { $script:InstanceMutex = $reacquired }
            else { try { $reacquired.Dispose() } catch { } }
        } catch { }
        Show-UiMessage ((T '自动重启失败，请手动关闭并重新打开 WinUpdateLock: ') + $restartError) 'WinUpdateLock' 'Error'
        return
    }
    try { $script:Form.Close() } catch { }
}

function Show-SettingsDialog {
    $script:PendingDiagnosticsOpen = $false
    $settings = $script:Settings
    if (-not $settings) { try { $settings = Read-AppSettings } catch { $settings = Get-DefaultAppSettings } }
    $script:SettingsDialogInitial = [pscustomobject]@{
        CloseToTray = [bool]$settings.CloseToTray
        ReminderDay = [int]$settings.ReminderDay
        ReminderTime = [string]$settings.ReminderTime
        LogDir = [string]$settings.LogDir
        Theme = [string]$settings.Theme
        Language = [string]$settings.Language
    }
    $script:SettingsDialog = New-Object System.Windows.Forms.Form
    $dlg = $script:SettingsDialog
    $dlg.Text = (T 'WinUpdateLock 设置')
    $dlg.ClientSize = New-Object System.Drawing.Size(640, 620)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = $script:UiPalette.Background
    $dlg.Font = Get-UiFont 9.5
    $dlg.Icon = $script:AppIcon
    $controls = @{}
    $script:SettingsUiControls = $controls

    $info = New-Object System.Windows.Forms.Label
    $info.Text = (T '设置保存在 ') + $script:SettingsFile + (T '。')
    $info.Location = New-Object System.Drawing.Point(20, 14)
    $info.AutoSize = $false
    $info.Size = New-Object System.Drawing.Size(180, 20)
    $info.AutoEllipsis = $true
    $info.ForeColor = $script:UiPalette.SecondaryText
    $dlg.Controls.Add($info)
    $settingsTip = New-Object System.Windows.Forms.ToolTip
    $settingsTip.SetToolTip($info, (Get-SettingsPathTooltipText))
    $controls.SettingsPathInfo = $info
    $controls.SettingsTip = $settingsTip

    $languageLabel = New-Object System.Windows.Forms.Label
    $languageLabel.Text = (T '语言')
    $languageLabel.Location = New-Object System.Drawing.Point(210, 14)
    $languageLabel.AutoSize = $true
    $languageLabel.ForeColor = $script:UiPalette.SecondaryText
    $dlg.Controls.Add($languageLabel)
    $controls.LanguageLabel = $languageLabel

    $languageCombo = New-Object System.Windows.Forms.ComboBox
    $languageCombo.Name = 'LanguageCombo'
    $languageCombo.DropDownStyle = 'DropDownList'
    $languageCombo.Location = New-Object System.Drawing.Point(274, 9)
    $languageCombo.Size = New-Object System.Drawing.Size(100, 25)
    $languageCombo.BackColor = $script:UiPalette.Background
    $languageCombo.ForeColor = $script:UiPalette.Text
    [void]$languageCombo.Items.Add((T '跟随系统'))
    [void]$languageCombo.Items.Add((T '简体中文'))
    [void]$languageCombo.Items.Add('English')
    $languageChoice = 'system'
    if ($settings.PSObject.Properties['Language'] -and $settings.Language) { $languageChoice = Resolve-AppLanguageOption -Value ([string]$settings.Language) }
    if (-not $languageChoice) { $languageChoice = 'system' }
    $languageIndex = 0
    if ($languageChoice -eq 'zh-CN') { $languageIndex = 1 }
    elseif ($languageChoice -eq 'en-US') { $languageIndex = 2 }
    $languageCombo.SelectedIndex = $languageIndex
    $dlg.Controls.Add($languageCombo)
    $controls.LanguageCombo = $languageCombo
    $languageTipText = (T '界面和日志语言；选择后会自动保存；实际语言改变时程序会自动重启。')
    $settingsTip.SetToolTip($languageLabel, $languageTipText)
    $settingsTip.SetToolTip($languageCombo, $languageTipText)
    $languageChangeTimer = New-Object System.Windows.Forms.Timer
    $languageChangeTimer.Interval = 250
    $controls.SettingsLanguageChangeTimer = $languageChangeTimer
    $languageChangeTimer.Add_Tick({
        $c = $script:SettingsUiControls
        if (-not $c -or -not $c.LanguageCombo -or -not $c.SettingsLanguageChangeTimer) { return }
        try { $c.SettingsLanguageChangeTimer.Stop() } catch { }
        try { Set-SettingsLanguageChoice -Language (Get-SettingsLanguageOptionFromIndex -Index $c.LanguageCombo.SelectedIndex) } catch { }
    })
    $languageCombo.Add_SelectedIndexChanged({
        $c = $script:SettingsUiControls
        if (-not $c -or -not $c.LanguageCombo -or -not $c.SettingsLanguageChangeTimer) { return }
        try { $c.SettingsLanguageChangeTimer.Stop() } catch { }
        try { $c.SettingsLanguageChangeTimer.Start() } catch { }
    })

    $themeLabel = New-Object System.Windows.Forms.Label
    $themeLabel.Text = (T '主题')
    $themeLabel.Location = New-Object System.Drawing.Point(382, 14)
    $themeLabel.AutoSize = $true
    $themeLabel.ForeColor = $script:UiPalette.SecondaryText
    $dlg.Controls.Add($themeLabel)

    $themeSystem = New-Object System.Windows.Forms.RadioButton
    $themeSystem.Name = 'ThemeSystem'
    $themeSystem.Text = (T '跟随系统')
    $themeSystem.Location = New-Object System.Drawing.Point(424, 11)
    $themeSystem.AutoSize = $true
    $themeSystem.BackColor = $script:UiPalette.Background
    $themeSystem.ForeColor = $script:UiPalette.Text
    $dlg.Controls.Add($themeSystem)
    $controls.ThemeSystem = $themeSystem

    $themeLight = New-Object System.Windows.Forms.RadioButton
    $themeLight.Name = 'ThemeLight'
    $themeLight.Text = (T '浅色')
    $themeLight.Location = New-Object System.Drawing.Point(516, 11)
    $themeLight.AutoSize = $true
    $themeLight.BackColor = $script:UiPalette.Background
    $themeLight.ForeColor = $script:UiPalette.Text
    $dlg.Controls.Add($themeLight)
    $controls.ThemeLight = $themeLight

    $themeDark = New-Object System.Windows.Forms.RadioButton
    $themeDark.Name = 'ThemeDark'
    $themeDark.Text = (T '深色')
    $themeDark.Location = New-Object System.Drawing.Point(572, 11)
    $themeDark.AutoSize = $true
    $themeDark.BackColor = $script:UiPalette.Background
    $themeDark.ForeColor = $script:UiPalette.Text
    $dlg.Controls.Add($themeDark)
    $controls.ThemeDark = $themeDark

    $themeChoice = 'system'
    if ($settings.PSObject.Properties['Theme'] -and $settings.Theme) { $themeChoice = ([string]$settings.Theme).ToLowerInvariant() }
    if ($themeChoice -eq 'light') { $themeLight.Checked = $true }
    elseif ($themeChoice -eq 'dark') { $themeDark.Checked = $true }
    else { $themeSystem.Checked = $true }
    $themeTipText = (T '主题切换会立即生效并保存。')
    $settingsTip.SetToolTip($themeLabel, $themeTipText)
    $settingsTip.SetToolTip($themeSystem, $themeTipText)
    $settingsTip.SetToolTip($themeLight, $themeTipText)
    $settingsTip.SetToolTip($themeDark, $themeTipText)
    $themeSystem.Add_CheckedChanged({
        $c = $script:SettingsUiControls
        if ($c -and $c.ThemeSystem.Checked) { Set-SettingsThemeChoice -Theme 'system' }
    })
    $themeLight.Add_CheckedChanged({
        $c = $script:SettingsUiControls
        if ($c -and $c.ThemeLight.Checked) { Set-SettingsThemeChoice -Theme 'light' }
    })
    $themeDark.Add_CheckedChanged({
        $c = $script:SettingsUiControls
        if ($c -and $c.ThemeDark.Checked) { Set-SettingsThemeChoice -Theme 'dark' }
    })

    $startupGroup = New-Object WulUi.CardPanel
    $startupGroup.Title = (T '启动与后台')
    $startupGroup.Location = New-Object System.Drawing.Point(16, 42)
    $startupGroup.Size = New-Object System.Drawing.Size(608, 156)
    $startupGroup.BackColor = $script:UiPalette.Background
    $startupGroup.CardColor = $script:UiPalette.Surface
    $startupGroup.BorderColor = $script:UiPalette.Border
    $startupGroup.CornerRadius = 14
    $startupGroup.TitleColor = $script:UiPalette.Text
    $startupGroup.TitleFont = Get-UiFont 9.5 -Bold
    $startupGroup.TitleLocation = New-Object System.Drawing.Point(18, 4)
    $dlg.Controls.Add($startupGroup)

    $startupCheck = New-Object System.Windows.Forms.CheckBox
    $startupCheck.Name = 'StartupCheck'
    $startupCheck.Text = (T '登录 Windows 时启动到托盘')
    $startupCheck.Location = New-Object System.Drawing.Point(16, 26)
    $startupCheck.AutoSize = $true
    try { $startupCheck.Checked = [bool](Test-UpdateStartupEnabled) } catch { }
    $startupGroup.Controls.Add($startupCheck)
    $controls.StartupCheck = $startupCheck

    $startupDesc = New-Object System.Windows.Forms.Label
    $startupDesc.Text = (T '创建登录计划任务 WinUpdateLock-Startup，以管理员权限在托盘中启动（不弹出主窗口）。下次登录生效。')
    $startupDesc.Location = New-Object System.Drawing.Point(34, 50)
    $startupDesc.AutoSize = $true
    $startupDesc.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $startupDesc.ForeColor = $script:UiPalette.SecondaryText
    $startupGroup.Controls.Add($startupDesc)

    $closeTrayCheck = New-Object System.Windows.Forms.CheckBox
    $closeTrayCheck.Name = 'CloseTrayCheck'
    $closeTrayCheck.Text = (T '关闭主窗口时最小化到托盘（而不是退出）')
    $closeTrayCheck.Location = New-Object System.Drawing.Point(16, 84)
    $closeTrayCheck.AutoSize = $true
    try { $closeTrayCheck.Checked = [bool]$settings.CloseToTray } catch { }
    $startupGroup.Controls.Add($closeTrayCheck)
    $controls.CloseTrayCheck = $closeTrayCheck

    $closeTrayDesc = New-Object System.Windows.Forms.Label
    $closeTrayDesc.Text = (T '托盘菜单中的“退出”仍会完全退出程序；更新锁定状态在后台保持不变。')
    $closeTrayDesc.Location = New-Object System.Drawing.Point(34, 108)
    $closeTrayDesc.AutoSize = $true
    $closeTrayDesc.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $closeTrayDesc.ForeColor = $script:UiPalette.SecondaryText
    $startupGroup.Controls.Add($closeTrayDesc)

    $launcherGroup = New-Object WulUi.CardPanel
    $launcherGroup.Title = (T '桌面启动器')
    $launcherGroup.Location = New-Object System.Drawing.Point(16, 208)
    $launcherGroup.Size = New-Object System.Drawing.Size(608, 190)
    $launcherGroup.BackColor = $script:UiPalette.Background
    $launcherGroup.CardColor = $script:UiPalette.Surface
    $launcherGroup.BorderColor = $script:UiPalette.Border
    $launcherGroup.CornerRadius = 14
    $launcherGroup.TitleColor = $script:UiPalette.Text
    $launcherGroup.TitleFont = Get-UiFont 9.5 -Bold
    $launcherGroup.TitleLocation = New-Object System.Drawing.Point(18, 4)
    $dlg.Controls.Add($launcherGroup)

    $launcherDesc = New-Object System.Windows.Forms.Label
    $launcherDesc.Text = (T '桌面启动器指向本程序的图形界面并使用程序图标。切换位置时，会删除另一位置由本程序创建的启动器。')
    $launcherDesc.Location = New-Object System.Drawing.Point(16, 22)
    $launcherDesc.AutoSize = $true
    $launcherDesc.MaximumSize = New-Object System.Drawing.Size(560, 0)
    $launcherDesc.ForeColor = $script:UiPalette.SecondaryText
    $launcherGroup.Controls.Add($launcherDesc)

    $launcherNone = New-Object System.Windows.Forms.RadioButton
    $launcherNone.Name = 'LauncherNone'
    $launcherNone.Text = (T '不创建')
    $launcherNone.Location = New-Object System.Drawing.Point(16, 56)
    $launcherNone.AutoSize = $true
    $launcherGroup.Controls.Add($launcherNone)
    $controls.LauncherNone = $launcherNone

    $launcherCurrent = New-Object System.Windows.Forms.RadioButton
    $launcherCurrent.Name = 'LauncherCurrent'
    $launcherCurrent.Text = (T '当前用户桌面')
    $launcherCurrent.Location = New-Object System.Drawing.Point(16, 84)
    $launcherCurrent.AutoSize = $true
    $launcherGroup.Controls.Add($launcherCurrent)
    $controls.LauncherCurrent = $launcherCurrent

    $launcherPublic = New-Object System.Windows.Forms.RadioButton
    $launcherPublic.Name = 'LauncherPublic'
    $launcherPublic.Text = (T '公共桌面（所有用户）')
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
    $launcherPathLabel.ForeColor = $script:UiPalette.SecondaryText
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

    $reminderGroup = New-Object WulUi.CardPanel
    $reminderGroup.Title = (T '每月更新提醒')
    $reminderGroup.Location = New-Object System.Drawing.Point(16, 408)
    $reminderGroup.Size = New-Object System.Drawing.Size(608, 152)
    $reminderGroup.BackColor = $script:UiPalette.Background
    $reminderGroup.CardColor = $script:UiPalette.Surface
    $reminderGroup.BorderColor = $script:UiPalette.Border
    $reminderGroup.CornerRadius = 14
    $reminderGroup.TitleColor = $script:UiPalette.Text
    $reminderGroup.TitleFont = Get-UiFont 9.5 -Bold
    $reminderGroup.TitleLocation = New-Object System.Drawing.Point(18, 4)
    $dlg.Controls.Add($reminderGroup)

    $reminderCheck = New-Object System.Windows.Forms.CheckBox
    $reminderCheck.Name = 'ReminderCheck'
    $reminderCheck.Text = (T '启用每月更新提醒')
    $reminderCheck.Location = New-Object System.Drawing.Point(16, 26)
    $reminderCheck.AutoSize = $true
    try { $reminderCheck.Checked = [bool](Test-UpdateReminderEnabled) } catch { }
    $reminderGroup.Controls.Add($reminderCheck)
    $controls.ReminderCheck = $reminderCheck

    $dayLabel = New-Object System.Windows.Forms.Label
    $dayLabel.Text = (T '每月')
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
    $daySuffix.Text = (T '日')
    $daySuffix.Location = New-Object System.Drawing.Point(140, 64)
    $daySuffix.AutoSize = $true
    $reminderGroup.Controls.Add($daySuffix)

    $timeLabel = New-Object System.Windows.Forms.Label
    $timeLabel.Text = (T '时间')
    $timeLabel.Location = New-Object System.Drawing.Point(182, 64)
    $timeLabel.AutoSize = $true
    $reminderGroup.Controls.Add($timeLabel)

    $timeValue = '10:00'
    try { $timeValue = ConvertTo-UpdateReminderTime -Time ([string]$settings.ReminderTime) } catch { }
    $timeParts = $timeValue.Split(':')
    $reminderHour = New-Object System.Windows.Forms.NumericUpDown
    $reminderHour.Name = 'ReminderHour'
    $reminderHour.Minimum = 0
    $reminderHour.Maximum = 23
    $reminderHour.Value = [decimal][int]$timeParts[0]
    $reminderHour.Location = New-Object System.Drawing.Point(222, 58)
    $reminderHour.Size = New-Object System.Drawing.Size(48, 25)
    $reminderGroup.Controls.Add($reminderHour)
    $controls.ReminderHour = $reminderHour

    $timeColon = New-Object System.Windows.Forms.Label
    $timeColon.Text = ':'
    $timeColon.Location = New-Object System.Drawing.Point(274, 62)
    $timeColon.AutoSize = $true
    $reminderGroup.Controls.Add($timeColon)

    $reminderMinute = New-Object System.Windows.Forms.NumericUpDown
    $reminderMinute.Name = 'ReminderMinute'
    $reminderMinute.Minimum = 0
    $reminderMinute.Maximum = 59
    $reminderMinute.Value = [decimal][int]$timeParts[1]
    $reminderMinute.Location = New-Object System.Drawing.Point(284, 58)
    $reminderMinute.Size = New-Object System.Drawing.Size(48, 25)
    $reminderGroup.Controls.Add($reminderMinute)
    $controls.ReminderMinute = $reminderMinute

    $reminderDesc = New-Object System.Windows.Forms.Label
    $reminderDesc.Text = (T '提醒由计划任务 WinUpdateLock-Reminder 运行；窗口会显示锁状态自检结果，不会自动安装更新或改变锁定状态。')
    $reminderDesc.Location = New-Object System.Drawing.Point(34, 100)
    $reminderDesc.AutoSize = $true
    $reminderDesc.MaximumSize = New-Object System.Drawing.Size(550, 0)
    $reminderDesc.ForeColor = $script:UiPalette.SecondaryText
    $reminderGroup.Controls.Add($reminderDesc)

    Set-UiChildBackground -Container $startupGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $launcherGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $reminderGroup -Color $script:UiPalette.Surface

    $dataBtn = New-Object WulUi.FlatButton
    $dataBtn.Name = 'SettingsDataHistory'
    $dataBtn.Text = (T '数据与历史...')
    $dataBtn.Location = New-Object System.Drawing.Point(20, 570)
    $dataBtn.Size = New-Object System.Drawing.Size(148, 32)
    $dataBtn.Add_Click({ Show-DataHistoryDialog })
    Set-UiButtonStyle -Button $dataBtn -Style 'Secondary'
    $dlg.Controls.Add($dataBtn)

    $diagnosticsBtn = New-Object WulUi.FlatButton
    $diagnosticsBtn.Name = 'SettingsDiagnostics'
    $diagnosticsBtn.Text = (T '诊断与修复...')
    $diagnosticsBtn.Location = New-Object System.Drawing.Point(176, 570)
    $diagnosticsBtn.Size = New-Object System.Drawing.Size(180, 32)
    $diagnosticsBtn.Add_Click({
        # If a saved language change is already waiting for its restart, clicking diagnostics
        # closes Settings and lets that restart happen instead of showing a diagnostics prompt
        # that would be discarded afterwards.
        if ($script:LanguageRestartPending) {
            if ($script:SettingsDialog) {
                $script:SettingsDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
                $script:SettingsDialog.Close()
            }
            return
        }
        # A debounced language choice is normally committed when Settings closes. Process it
        # before honoring diagnostics; if it requires a restart, that takes precedence and the
        # diagnostics window must be opened again after the restart.
        $c = $script:SettingsUiControls
        $languageTimer = $null
        if ($c) { $languageTimer = $c.SettingsLanguageChangeTimer }
        if ($c -and $languageTimer -and $languageTimer.Enabled) {
            try { $languageTimer.Stop() } catch { }
            if ($c.LanguageCombo) {
                try { Set-SettingsLanguageChoice -Language (Get-SettingsLanguageOptionFromIndex -Index $c.LanguageCombo.SelectedIndex) } catch { }
                if ($script:LanguageRestartPending -or -not $script:SettingsDialog -or $script:SettingsDialog.DialogResult -ne [System.Windows.Forms.DialogResult]::None) { return }
            }
        }
        $ans = [System.Windows.Forms.MessageBox]::Show((T '将关闭设置并打开诊断与修复窗口。尚未保存的设置更改不会保留。是否继续？'), (T 'WinUpdateLock - 设置'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $script:PendingDiagnosticsOpen = $true
        if ($script:SettingsDialog) {
            $script:SettingsDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $script:SettingsDialog.Close()
        }
    })
    Set-UiButtonStyle -Button $diagnosticsBtn -Style 'Secondary'
    $dlg.Controls.Add($diagnosticsBtn)

    $saveBtn = New-Object WulUi.FlatButton
    $saveBtn.Name = 'SettingsSave'
    $saveBtn.Text = (T '确定')
    $saveBtn.Location = New-Object System.Drawing.Point(446, 570)
    $saveBtn.Size = New-Object System.Drawing.Size(84, 32)
    Set-UiButtonStyle -Button $saveBtn -Style 'Primary'

    $cancelBtn = New-Object WulUi.FlatButton
    $cancelBtn.Name = 'SettingsCancel'
    $cancelBtn.Text = (T '取消')
    $cancelBtn.Location = New-Object System.Drawing.Point(538, 570)
    $cancelBtn.Size = New-Object System.Drawing.Size(84, 32)
    Set-UiButtonStyle -Button $cancelBtn -Style 'Secondary'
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
        $oldEffectiveLanguage = ''
        try { $oldEffectiveLanguage = [string](Get-AppUiLanguage) } catch { }
        if (-not $oldEffectiveLanguage) { try { $oldEffectiveLanguage = Resolve-AppLanguage -Setting ([string]$script:Settings.Language) } catch { } }
        $languageChoice = 'system'
        if ($c.LanguageCombo) {
            if ($c.LanguageCombo.SelectedIndex -eq 1) { $languageChoice = 'zh-CN' }
            elseif ($c.LanguageCombo.SelectedIndex -eq 2) { $languageChoice = 'en-US' }
        }
        $timeText = '10:00'
        try { $timeText = ('{0:D2}:{1:D2}' -f [int]$c.ReminderHour.Value, [int]$c.ReminderMinute.Value) } catch { $errors.Add((T '读取提醒时间失败: ') + $_.Exception.Message) }
        $dayNumber = [int]$c.ReminderDay.Value
        $themeChoice = 'system'
        if ($c.ThemeLight.Checked) { $themeChoice = 'light' }
        elseif ($c.ThemeDark.Checked) { $themeChoice = 'dark' }
        $location = 'none'
        if ($c.LauncherCurrent.Checked) { $location = 'currentUser' }
        elseif ($c.LauncherPublic.Checked) { $location = 'public' }
        $desired = [pscustomobject]@{
            CloseToTray = [bool]$c.CloseTrayCheck.Checked
            ReminderDay = $dayNumber
            ReminderTime = $timeText
            LogDir = [string]$script:LogDir
            Theme = $themeChoice
            Language = $languageChoice
        }
        # Compare against the latest in-memory settings, not only the dialog-open snapshot.
        # Theme/Language are auto-saved while the dialog is open, and a pending debounced
        # language choice must be compared with the last persisted value.
        $patchBaseline = $script:Settings
        if (-not $patchBaseline) { $patchBaseline = $script:SettingsDialogInitial }
        $patch = [ordered]@{}
        if ($patchBaseline) {
            if ([bool]$desired.CloseToTray -ne [bool]$patchBaseline.CloseToTray) { $patch['CloseToTray'] = [bool]$desired.CloseToTray }
            if ([int]$desired.ReminderDay -ne [int]$patchBaseline.ReminderDay) { $patch['ReminderDay'] = [int]$desired.ReminderDay }
            if (([string]$desired.ReminderTime) -ne ([string]$patchBaseline.ReminderTime)) { $patch['ReminderTime'] = [string]$desired.ReminderTime }
            if (([string]$desired.LogDir) -ne ([string]$patchBaseline.LogDir)) { $patch['LogDir'] = [string]$desired.LogDir }
            if (([string]$desired.Theme) -ne ([string]$patchBaseline.Theme)) { $patch['Theme'] = [string]$desired.Theme }
            if (([string]$desired.Language) -ne ([string]$patchBaseline.Language)) { $patch['Language'] = [string]$desired.Language }
        } else {
            $patch['CloseToTray'] = [bool]$desired.CloseToTray
            $patch['ReminderDay'] = [int]$desired.ReminderDay
            $patch['ReminderTime'] = [string]$desired.ReminderTime
            $patch['LogDir'] = [string]$desired.LogDir
            $patch['Theme'] = [string]$desired.Theme
            $patch['Language'] = [string]$desired.Language
        }
        # System-side effects are not covered by the settings-file merge: only replay them
        # when the corresponding control changed. A no-change save must have no side effects.
        $uiBaseline = $script:SettingsDialogBaseline
        $launcherChanged = $true
        $startupChanged = $true
        $reminderCheckChanged = $true
        $reminderScheduleChanged = $true
        if ($uiBaseline) {
            $launcherChanged = ($location -ne [string]$uiBaseline.Launcher)
            $startupChanged = ([bool]$c.StartupCheck.Checked -ne [bool]$uiBaseline.Startup)
            $reminderCheckChanged = ([bool]$c.ReminderCheck.Checked -ne [bool]$uiBaseline.ReminderCheck)
            $reminderScheduleChanged = ([int]$c.ReminderDay.Value -ne [int]$uiBaseline.ReminderDay) -or ([int]$c.ReminderHour.Value -ne [int]$uiBaseline.ReminderHour) -or ([int]$c.ReminderMinute.Value -ne [int]$uiBaseline.ReminderMinute)
        }
        $reminderChanged = ($reminderCheckChanged -or $reminderScheduleChanged)
        $hasFileChanges = ($patch.Count -gt 0)
        $hasSystemChanges = ($launcherChanged -or $startupChanged -or $reminderChanged)
        if ((-not $hasFileChanges) -and (-not $hasSystemChanges) -and ($errors.Count -eq 0)) {
            # No settings file was changed, but another session may have saved settings while this
            # dialog was open. Refresh in-memory state so later menu/settings actions do not keep
            # using stale values; this is still a read-only no-op save.
            try {
                $latest = Read-AppSettings
                if ($latest) {
                    $script:Settings = $latest
                    if ($latest.LogDir) {
                        $script:LogDir = [string]$latest.LogDir
                        $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
                    }
                    Update-LogPathUi
                }
            } catch { }
            if ($script:SettingsDialog) {
                $script:SettingsDialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
                $script:SettingsDialog.Close()
            }
            return
        }
        $saved = $null
        $savedOk = $false
        $languageRestart = $false
        try {
            $saved = Save-AppSettingsPatch -Patch ([pscustomobject]$patch)
            $savedOk = $true
            try {
                $newEffectiveLanguage = Resolve-AppLanguage -Setting ([string]$saved.Language)
                if ($newEffectiveLanguage -ne $oldEffectiveLanguage) { $languageRestart = $true }
            } catch { }
        } catch { $errors.Add((T '保存设置文件失败: ') + $_.Exception.Message) }
        if ($savedOk) {
            # Persisted language changes need a restart even if a later system side effect
            # fails; keep the pending state so closing the dialog still applies the language.
            $script:LanguageRestartPending = [bool]$languageRestart
            if ($launcherChanged) {
                try { Set-UpdateDesktopLauncher -Location $location }
                catch { $errors.Add((T '桌面启动器: ') + $_.Exception.Message) }
            }

            if ($startupChanged) {
                $startupDesired = [bool]$c.StartupCheck.Checked
                try {
                    $startupCurrent = [bool](Test-UpdateStartupEnabled)
                    if ($startupDesired -and -not $startupCurrent) { Enable-UpdateStartup }
                    elseif (-not $startupDesired -and $startupCurrent) { Disable-UpdateStartup }
                } catch { $errors.Add((T '登录启动: ') + $_.Exception.Message) }
            }

            if ($reminderChanged) {
                $reminderDesired = [bool]$c.ReminderCheck.Checked
                $reminderSavedDay = $dayNumber
                $reminderSavedTime = $timeText
                if ($saved) {
                    try { if ($saved.PSObject.Properties['ReminderDay']) { $reminderSavedDay = [int]$saved.ReminderDay } } catch { }
                    try { if ($saved.PSObject.Properties['ReminderTime'] -and $saved.ReminderTime) { $reminderSavedTime = [string]$saved.ReminderTime } } catch { }
                }
                # Only touch the reminder task when the enabled checkbox changed, or when an
                # enabled reminder's schedule changed. Use the merged saved values so external
                # date/time changes are preserved and file and task stay consistent.
                if ($reminderCheckChanged -or ($reminderDesired -and $reminderScheduleChanged)) {
                    try {
                        if ($reminderDesired) { Enable-UpdateReminder -DayOfMonth $reminderSavedDay -Time $reminderSavedTime }
                        else { Disable-UpdateReminder }
                    } catch { $errors.Add((T '每月提醒: ') + $_.Exception.Message) }
                }
            }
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
            if ($savedOk) {
                $message += [Environment]::NewLine + [Environment]::NewLine + (T '注意：设置文件已经保存；以上失败项目会在重新保存时重试。取消不会回滚已保存的设置。')
                if ($languageRestart) { $message += [Environment]::NewLine + (T '语言更改已保存；关闭设置后将自动重启以应用新语言。') }
            }
            Show-UiMessage $message (T 'WinUpdateLock - 设置') 'Error'
            return
        }
        Write-AppLog (T '设置已保存。')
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
    Initialize-UiDpiScale -Form $dlg
    try {
        $layoutScale = Get-UiFormDpiScale -Form $dlg
        if ($layoutScale -le 0) { $layoutScale = 1.0 }
        $smallGap = [int][Math]::Round(8 * $layoutScale)
        $mediumGap = [int][Math]::Round(20 * $layoutScale)
        $tinyGap = [int][Math]::Round(4 * $layoutScale)
        $reminderDay.Left = $dayLabel.Right + $smallGap
        $daySuffix.Left = $reminderDay.Right + $smallGap
        $timeLabel.Left = $daySuffix.Right + $mediumGap
        $reminderHour.Left = $timeLabel.Right + $smallGap
        $timeColon.Left = $reminderHour.Right + $tinyGap
        $reminderMinute.Left = $timeColon.Right + $tinyGap
    } catch { }
    try {
        $baselineLauncher = 'none'
        if ($launcherCurrent.Checked) { $baselineLauncher = 'currentUser' }
        elseif ($launcherPublic.Checked) { $baselineLauncher = 'public' }
        $script:SettingsDialogBaseline = @{
            CloseToTray = [bool]$closeTrayCheck.Checked
            Startup = [bool]$startupCheck.Checked
            ReminderCheck = [bool]$reminderCheck.Checked
            ReminderDay = [int]$reminderDay.Value
            ReminderHour = [int]$reminderHour.Value
            ReminderMinute = [int]$reminderMinute.Value
            Launcher = $baselineLauncher
        }
    } catch { $script:SettingsDialogBaseline = $null }
    Set-UiDialogChrome -Form $dlg
    try { $dlg.ActiveControl = $saveBtn } catch { }
    [void]$dlg.ShowDialog($script:Form)
    # The language combo is debounced. If the dialog is closed within that window (Cancel,
    # Esc, X, Save, diagnostics), commit the final selection here so it behaves like the
    # previous auto-save semantics instead of silently dropping it.
    $pendingLanguageChoice = ''
    try {
        $pendingTimer = $null
        if ($script:SettingsUiControls) { $pendingTimer = $script:SettingsUiControls.SettingsLanguageChangeTimer }
        if ($pendingTimer -and $pendingTimer.Enabled -and $script:SettingsUiControls -and $script:SettingsUiControls.LanguageCombo) {
            $pendingTimer.Stop()
            $pendingLanguageChoice = Get-SettingsLanguageOptionFromIndex -Index $script:SettingsUiControls.LanguageCombo.SelectedIndex
        }
    } catch { }
    if ($pendingLanguageChoice) {
        try { Set-SettingsLanguageChoice -Language $pendingLanguageChoice } catch { }
    }
    try {
        if ($script:SettingsUiControls -and $script:SettingsUiControls.SettingsLanguageChangeTimer) {
            $script:SettingsUiControls.SettingsLanguageChangeTimer.Stop()
            $script:SettingsUiControls.SettingsLanguageChangeTimer.Dispose()
        }
    } catch { }
    try { $dlg.Dispose() } catch { }
    $script:SettingsDialog = $null
    $script:SettingsUiControls = $null
    $script:SettingsDialogBaseline = $null
    $script:SettingsDialogInitial = $null
    $pendingDiagnostics = [bool]$script:PendingDiagnosticsOpen
    $script:PendingDiagnosticsOpen = $false
    $restartForLanguage = [bool]$script:LanguageRestartPending
    $script:LanguageRestartPending = $false
    try { [void](Update-UiTheme) } catch { }
    if ($restartForLanguage) { Restart-WinUpdateLockGui; return }
    if ($pendingDiagnostics) { Invoke-DiagnosticsFromUi }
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
        $script:FooterLabel.Text = 'v' + $script:Version + (T '   F1 快捷键   日志: ') + $script:LogFile
    }
}

function Update-DataHistoryUi {
    $c = $script:DataHistoryUiControls
    if (-not $c) { return }
    $dpiScale = Get-UiFormDpiScale -Form $script:DataHistoryDialog
    if ($dpiScale -le 0) { $dpiScale = 1.0 }
    try { $c.DataPathLabel.Text = [string]$script:DataDir } catch { }
    try { $c.DataDefaultLabel.Text = (T '默认：') + [string]$script:DefaultDataDir } catch { }
    try { $c.DataResetButton.Enabled = [bool]$script:DataDirIsCustom } catch { }
    try { $c.ResetButton.Enabled = -not ([string]$script:LogDir).Equals([string]$script:DataDir, [System.StringComparison]::OrdinalIgnoreCase) } catch { }
    $summary = $null
    try { $summary = Get-UpdateLogSummary -Path $script:LogFile } catch { $summary = $null }
    $c.PathLabel.Text = [string]$script:LogDir
    if (-not $summary -or -not $summary.Exists) {
        $c.SummaryLabel.Text = (T '暂无已保存的历史。')
        $infoBytes = [long]0; $warnBytes = [long]0; $errorBytes = [long]0
        $c.ClearButton.Enabled = $false
    } else {
        $summaryText = (T '占用 ') + (Format-UpdateLogSize -Bytes $summary.TotalBytes)
        if ($summary.Earliest) { $summaryText += (T '，最早记录于 ') + $summary.Earliest.ToString('yyyy-MM-dd HH:mm') }
        $summaryText += (T '。')
        if ($summary.Error) { $summaryText += (T ' 读取警告: ') + $summary.Error }
        $c.SummaryLabel.Text = $summaryText
        $infoBytes = [long]$summary.InfoBytes
        $warnBytes = [long]$summary.WarnBytes
        $errorBytes = [long]$summary.ErrorBytes
        $c.ClearButton.Enabled = [bool]($summary.TotalBytes -gt 0)
    }
    $c.InfoLegend.Text = (T '■ 信息 ') + (Format-UpdateLogSize -Bytes $infoBytes)
    $c.WarnLegend.Text = (T '■ 警告 ') + (Format-UpdateLogSize -Bytes $warnBytes)
    $c.ErrorLegend.Text = (T '■ 错误 ') + (Format-UpdateLogSize -Bytes $errorBytes)
    $barWidth = [int][Math]::Round(560 * $dpiScale)
    $barX = [int][Math]::Round(16 * $dpiScale)
    $barY = [int][Math]::Round(64 * $dpiScale)
    $barHeight = [int][Math]::Max(1, [Math]::Round(10 * $dpiScale))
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
    $x = $barX
    $c.BarInfo.Location = New-Object System.Drawing.Point($x, $barY)
    $c.BarInfo.Size = New-Object System.Drawing.Size($infoWidth, $barHeight)
    $c.BarInfo.Visible = [bool]($infoWidth -gt 0)
    $x += $infoWidth
    $c.BarWarn.Location = New-Object System.Drawing.Point($x, $barY)
    $c.BarWarn.Size = New-Object System.Drawing.Size($warnWidth, $barHeight)
    $c.BarWarn.Visible = [bool]($warnWidth -gt 0)
    $x += $warnWidth
    $c.BarError.Location = New-Object System.Drawing.Point($x, $barY)
    $c.BarError.Size = New-Object System.Drawing.Size($errorWidth, $barHeight)
    $c.BarError.Visible = [bool]($errorWidth -gt 0)
}

function Update-UiAfterDataDirectoryChange {
    param($Migration)
    Update-GuiRuntimeFilePaths
    try { $script:Settings = Read-AppSettings } catch { }
    Update-SettingsPathUi
    Update-LogPathUi
    try { Update-UiState } catch { }
    Update-DataHistoryUi
    if ($Migration -and $Migration.OldDataRetainedReason) {
        Show-UiMessage ((T '程序数据目录已切换，但旧数据目录未清理：') + [Environment]::NewLine + [string]$Migration.OldDataRetainedReason + [Environment]::NewLine + [Environment]::NewLine + (T '新目录：') + [string]$Migration.NewDataDir + [Environment]::NewLine + (T '旧数据保留在：') + [string]$Migration.OldDataDir) (T 'WinUpdateLock - 数据与历史') 'Warning'
    }
}

function Show-DataHistoryDialog {
    if ($script:Busy) { return }
    if ($script:DataHistoryDialog) { return }
    $dlg = New-Object System.Windows.Forms.Form
    $script:DataHistoryDialog = $dlg
    $dlg.Text = (T 'WinUpdateLock 数据与历史')
    $dlg.ClientSize = New-Object System.Drawing.Size(640, 550)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = $script:UiPalette.Background
    $dlg.Font = Get-UiFont 9.5
    $dlg.Icon = $script:AppIcon

    $info = New-Object System.Windows.Forms.Label
    $info.Text = (T '数据与历史 — 以下操作会立即生效。')
    $info.Location = New-Object System.Drawing.Point(20, 14)
    $info.AutoSize = $true
    $info.ForeColor = $script:UiPalette.SecondaryText
    $dlg.Controls.Add($info)

    $dataGroup = New-Object WulUi.CardPanel
    $dataGroup.Title = (T '程序数据目录')
    $dataGroup.Location = New-Object System.Drawing.Point(16, 42)
    $dataGroup.Size = New-Object System.Drawing.Size(608, 146)
    $dataGroup.BackColor = $script:UiPalette.Background
    $dataGroup.CardColor = $script:UiPalette.Surface
    $dataGroup.BorderColor = $script:UiPalette.Border
    $dataGroup.CornerRadius = 14
    $dataGroup.TitleColor = $script:UiPalette.Text
    $dataGroup.TitleFont = Get-UiFont 9.5 -Bold
    $dataGroup.TitleLocation = New-Object System.Drawing.Point(18, 4)
    $dlg.Controls.Add($dataGroup)

    $dataPathLabel = New-Object System.Windows.Forms.Label
    $dataPathLabel.Name = 'DataRootPathLabel'
    $dataPathLabel.Text = ''
    $dataPathLabel.Location = New-Object System.Drawing.Point(16, 28)
    $dataPathLabel.Size = New-Object System.Drawing.Size(318, 38)
    $dataPathLabel.AutoEllipsis = $true
    $dataPathLabel.ForeColor = $script:UiPalette.PathText
    $dataGroup.Controls.Add($dataPathLabel)

    $dataOpenBtn = New-Object WulUi.FlatButton
    $dataOpenBtn.Name = 'DataRootOpen'
    $dataOpenBtn.Text = (T '打开')
    $dataOpenBtn.Location = New-Object System.Drawing.Point(346, 22)
    $dataOpenBtn.Size = New-Object System.Drawing.Size(58, 28)
    Set-UiButtonStyle -Button $dataOpenBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $dataGroup.Controls.Add($dataOpenBtn)

    $dataChangeBtn = New-Object WulUi.FlatButton
    $dataChangeBtn.Name = 'DataRootChange'
    $dataChangeBtn.Text = (T '更改...')
    $dataChangeBtn.Location = New-Object System.Drawing.Point(410, 22)
    $dataChangeBtn.Size = New-Object System.Drawing.Size(72, 28)
    Set-UiButtonStyle -Button $dataChangeBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $dataGroup.Controls.Add($dataChangeBtn)

    $dataResetBtn = New-Object WulUi.FlatButton
    $dataResetBtn.Name = 'DataRootReset'
    $dataResetBtn.Text = (T '恢复默认')
    $dataResetBtn.Location = New-Object System.Drawing.Point(488, 22)
    $dataResetBtn.Size = New-Object System.Drawing.Size(86, 28)
    Set-UiButtonStyle -Button $dataResetBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $dataGroup.Controls.Add($dataResetBtn)

    $dataDesc = New-Object System.Windows.Forms.Label
    $dataDesc.Text = (T '备份、设置、自动查找缓存、更新备份、任务临时文件和图标；日志默认也在这里。') + [Environment]::NewLine + (T '仅支持本地固定 NTFS/ReFS 磁盘上的空文件夹；更改时整体移动并校验。')
    $dataDesc.Location = New-Object System.Drawing.Point(16, 68)
    $dataDesc.AutoSize = $true
    $dataDesc.MaximumSize = New-Object System.Drawing.Size(570, 0)
    $dataDesc.ForeColor = $script:UiPalette.SecondaryText
    $dataGroup.Controls.Add($dataDesc)

    $dataDefaultLabel = New-Object System.Windows.Forms.Label
    $dataDefaultLabel.Name = 'DataRootDefaultLabel'
    $dataDefaultLabel.Text = ''
    $dataDefaultLabel.Location = New-Object System.Drawing.Point(16, 116)
    $dataDefaultLabel.Size = New-Object System.Drawing.Size(570, 18)
    $dataDefaultLabel.AutoEllipsis = $true
    $dataDefaultLabel.ForeColor = $script:UiPalette.SecondaryText
    $dataGroup.Controls.Add($dataDefaultLabel)

    $locationGroup = New-Object WulUi.CardPanel
    $locationGroup.Title = (T '日志保存位置')
    $locationGroup.Location = New-Object System.Drawing.Point(16, 200)
    $locationGroup.Size = New-Object System.Drawing.Size(608, 120)
    $locationGroup.BackColor = $script:UiPalette.Background
    $locationGroup.CardColor = $script:UiPalette.Surface
    $locationGroup.BorderColor = $script:UiPalette.Border
    $locationGroup.CornerRadius = 14
    $locationGroup.TitleColor = $script:UiPalette.Text
    $locationGroup.TitleFont = Get-UiFont 9.5 -Bold
    $locationGroup.TitleLocation = New-Object System.Drawing.Point(18, 4)
    $dlg.Controls.Add($locationGroup)

    $pathLabel = New-Object System.Windows.Forms.Label
    $pathLabel.Name = 'HistoryPathLabel'
    $pathLabel.Text = ''
    $pathLabel.Location = New-Object System.Drawing.Point(16, 32)
    $pathLabel.Size = New-Object System.Drawing.Size(318, 38)
    $pathLabel.AutoEllipsis = $true
    $pathLabel.ForeColor = $script:UiPalette.PathText
    $locationGroup.Controls.Add($pathLabel)

    $openBtn = New-Object WulUi.FlatButton
    $openBtn.Name = 'HistoryOpen'
    $openBtn.Text = (T '打开')
    $openBtn.Location = New-Object System.Drawing.Point(346, 24)
    $openBtn.Size = New-Object System.Drawing.Size(58, 28)
    Set-UiButtonStyle -Button $openBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $locationGroup.Controls.Add($openBtn)

    $changeBtn = New-Object WulUi.FlatButton
    $changeBtn.Name = 'HistoryChange'
    $changeBtn.Text = (T '更改...')
    $changeBtn.Location = New-Object System.Drawing.Point(410, 24)
    $changeBtn.Size = New-Object System.Drawing.Size(72, 28)
    Set-UiButtonStyle -Button $changeBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $locationGroup.Controls.Add($changeBtn)

    $resetBtn = New-Object WulUi.FlatButton
    $resetBtn.Name = 'HistoryReset'
    $resetBtn.Text = (T '恢复默认')
    $resetBtn.Location = New-Object System.Drawing.Point(488, 24)
    $resetBtn.Size = New-Object System.Drawing.Size(86, 28)
    Set-UiButtonStyle -Button $resetBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $locationGroup.Controls.Add($resetBtn)

    $locationDesc = New-Object System.Windows.Forms.Label
    $locationDesc.Text = (T '操作日志 update-lock.log 可单独存放；更改或恢复默认时会把现有日志一起移动。')
    $locationDesc.Location = New-Object System.Drawing.Point(16, 82)
    $locationDesc.AutoSize = $true
    $locationDesc.MaximumSize = New-Object System.Drawing.Size(570, 0)
    $locationDesc.ForeColor = $script:UiPalette.SecondaryText
    $locationGroup.Controls.Add($locationDesc)

    $historyGroup = New-Object WulUi.CardPanel
    $historyGroup.Title = (T '已保存的历史')
    $historyGroup.Location = New-Object System.Drawing.Point(16, 332)
    $historyGroup.Size = New-Object System.Drawing.Size(608, 160)
    $historyGroup.BackColor = $script:UiPalette.Background
    $historyGroup.CardColor = $script:UiPalette.Surface
    $historyGroup.BorderColor = $script:UiPalette.Border
    $historyGroup.CornerRadius = 14
    $historyGroup.TitleColor = $script:UiPalette.Text
    $historyGroup.TitleFont = Get-UiFont 9.5 -Bold
    $historyGroup.TitleLocation = New-Object System.Drawing.Point(18, 4)
    $dlg.Controls.Add($historyGroup)

    $summaryLabel = New-Object System.Windows.Forms.Label
    $summaryLabel.Name = 'HistorySummary'
    $summaryLabel.Text = ''
    $summaryLabel.Location = New-Object System.Drawing.Point(16, 30)
    $summaryLabel.AutoSize = $true
    $summaryLabel.MaximumSize = New-Object System.Drawing.Size(470, 0)
    $historyGroup.Controls.Add($summaryLabel)

    $clearBtn = New-Object WulUi.FlatButton
    $clearBtn.Name = 'HistoryClear'
    $clearBtn.Text = (T '清除')
    $clearBtn.Location = New-Object System.Drawing.Point(518, 22)
    $clearBtn.Size = New-Object System.Drawing.Size(66, 28)
    Set-UiButtonStyle -Button $clearBtn -Style 'Danger' -ParentColor $script:UiPalette.Surface
    $historyGroup.Controls.Add($clearBtn)

    $colorInfo = $script:UiPalette.Accent
    $colorWarn = $script:UiPalette.LogWarning
    $colorError = $script:UiPalette.Warning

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
    $historyDesc.Text = (T '操作历史来自 update-lock.log；清除只删除日志文件，不会影响 Windows 更新备份、设置文件或锁定状态。')
    $historyDesc.Location = New-Object System.Drawing.Point(16, 112)
    $historyDesc.AutoSize = $true
    $historyDesc.MaximumSize = New-Object System.Drawing.Size(570, 0)
    $historyDesc.ForeColor = $script:UiPalette.SecondaryText
    $historyGroup.Controls.Add($historyDesc)

    Set-UiChildBackground -Container $dataGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $locationGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $historyGroup -Color $script:UiPalette.Surface

    $closeBtn = New-Object WulUi.FlatButton
    $closeBtn.Name = 'HistoryClose'
    $closeBtn.Text = (T '关闭')
    $closeBtn.Location = New-Object System.Drawing.Point(532, 504)
    $closeBtn.Size = New-Object System.Drawing.Size(84, 32)
    Set-UiButtonStyle -Button $closeBtn -Style 'Secondary'
    $dlg.Controls.Add($closeBtn)
    $dlg.CancelButton = $closeBtn

    $script:DataHistoryUiControls = @{
        DataPathLabel = $dataPathLabel
        DataDefaultLabel = $dataDefaultLabel
        DataOpenButton = $dataOpenBtn
        DataChangeButton = $dataChangeBtn
        DataResetButton = $dataResetBtn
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

    $dataOpenBtn.Add_Click({
        try {
            if (-not (Test-Path -LiteralPath $script:DataDir -PathType Container)) {
                Show-UiMessage ((T '程序数据目录不存在: ') + $script:DataDir) (T 'WinUpdateLock - 数据与历史') 'Error'
                return
            }
            Start-Process -FilePath ([IO.Path]::Combine([Environment]::GetFolderPath('Windows'), 'explorer.exe')) -ArgumentList ('"' + $script:DataDir + '"')
        } catch { Show-UiMessage ((T '打开程序数据目录失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error' }
    })

    $dataChangeBtn.Add_Click({
        $folderDlg = New-Object System.Windows.Forms.FolderBrowserDialog
        try {
            $folderDlg.Description = (T '选择新的 WinUpdateLock 程序数据目录（请选择一个空文件夹）')
            $folderDlg.SelectedPath = $script:DataDir
            $folderDlg.ShowNewFolderButton = $true
            if ($folderDlg.ShowDialog($script:DataHistoryDialog) -ne [System.Windows.Forms.DialogResult]::OK) { return }
            $newDir = [string]$folderDlg.SelectedPath
            if (-not $newDir -or $newDir.Equals($script:DataDir, [System.StringComparison]::OrdinalIgnoreCase)) { return }
            $confirm = [System.Windows.Forms.MessageBox]::Show(
                ((T '更改 WinUpdateLock 程序数据目录？') + [Environment]::NewLine + [Environment]::NewLine +
                 (T '从：') + $script:DataDir + [Environment]::NewLine +
                 (T '到：') + $newDir + [Environment]::NewLine + [Environment]::NewLine +
                 (T '将整体移动备份、设置、自动查找缓存、应用更新备份、日志（若日志在数据目录内）和启动器图标。') + [Environment]::NewLine +
                 (T '新目录必须为空，并仅允许 Administrators 和 SYSTEM 写入；该磁盘之后必须始终可用。') + [Environment]::NewLine + [Environment]::NewLine +
                 (T '继续？')),
                (T 'WinUpdateLock - 数据与历史'),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Warning,
                [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
            if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            $script:DataHistoryDialog.UseWaitCursor = $true
            try { [System.Windows.Forms.Application]::DoEvents() } catch { }
            try {
                $migration = Set-UpdateDataDirectory -NewDir $newDir
                Update-UiAfterDataDirectoryChange -Migration $migration
            } catch {
                Show-UiMessage ((T '更改程序数据目录失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error'
            } finally {
                $script:DataHistoryDialog.UseWaitCursor = $false
            }
        } catch {
            Show-UiMessage ((T '更改程序数据目录失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error'
        } finally { try { $folderDlg.Dispose() } catch { } }
    })

    $dataResetBtn.Add_Click({
        if (-not $script:DataDirIsCustom) { return }
        try {
            $target = [string]$script:DefaultDataDir
            $confirm = [System.Windows.Forms.MessageBox]::Show(
                ((T '恢复默认程序数据目录？') + [Environment]::NewLine + [Environment]::NewLine +
                 (T '从：') + $script:DataDir + [Environment]::NewLine +
                 (T '到：') + $target + [Environment]::NewLine + [Environment]::NewLine +
                 (T '备份、设置、自动查找缓存和图标会一起移动；日志若位于当前数据目录内也会一起移动。') + [Environment]::NewLine +
                 (T '完成后会移除自定义数据目录并恢复 ProgramData 默认位置。') + [Environment]::NewLine + [Environment]::NewLine +
                 (T '继续？')),
                (T 'WinUpdateLock - 数据与历史'),
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question,
                [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
            if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            $script:DataHistoryDialog.UseWaitCursor = $true
            try { [System.Windows.Forms.Application]::DoEvents() } catch { }
            try {
                $migration = Set-UpdateDataDirectory -NewDir $target
                Update-UiAfterDataDirectoryChange -Migration $migration
            } catch {
                Show-UiMessage ((T '恢复默认程序数据目录失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error'
            } finally {
                $script:DataHistoryDialog.UseWaitCursor = $false
            }
        } catch {
            Show-UiMessage ((T '恢复默认程序数据目录失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error'
        }
    })

    $openBtn.Add_Click({
        try {
            if (-not (Test-Path -LiteralPath $script:LogDir)) { New-Item -ItemType Directory -Force -Path $script:LogDir | Out-Null }
            Start-Process -FilePath ([IO.Path]::Combine([Environment]::GetFolderPath('Windows'), 'explorer.exe')) -ArgumentList ('"' + $script:LogDir + '"')
        } catch { Show-UiMessage ((T '打开保存位置失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error' }
    })

    $changeBtn.Add_Click({
        $folderDlg = New-Object System.Windows.Forms.FolderBrowserDialog
        try {
            $folderDlg.Description = (T '选择 WinUpdateLock 操作历史的保存位置')
            $folderDlg.SelectedPath = $script:LogDir
            $folderDlg.ShowNewFolderButton = $true
            if ($folderDlg.ShowDialog($script:DataHistoryDialog) -ne [System.Windows.Forms.DialogResult]::OK) { return }
            $newDir = [string]$folderDlg.SelectedPath
            if (-not $newDir -or $newDir.Equals($script:LogDir, [System.StringComparison]::OrdinalIgnoreCase)) { return }
            try {
                $saved = Set-UpdateLogDirectory -NewDir $newDir
                $script:Settings = $saved
                Write-AppLog ((T '已更改操作历史保存位置: ') + $saved.LogDir)
                Update-LogPathUi
                try { Update-UiState } catch { }
                Update-DataHistoryUi
            } catch { Show-UiMessage ((T '更改保存位置失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error' }
        } finally { try { $folderDlg.Dispose() } catch { } }
    })

    $resetBtn.Add_Click({
        try {
            $defaultDir = $script:DataDir
            if ([string]$script:LogDir -ne $defaultDir) {
                $saved = Set-UpdateLogDirectory -NewDir $defaultDir
                $script:Settings = $saved
                Write-AppLog ((T '已恢复默认操作历史保存位置: ') + $saved.LogDir)
                Update-LogPathUi
                try { Update-UiState } catch { }
                Update-DataHistoryUi
            }
        } catch { Show-UiMessage ((T '恢复默认保存位置失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error' }
    })

    $clearBtn.Add_Click({
        if (-not $script:LogFile -or -not (Test-Path -LiteralPath $script:LogFile -PathType Leaf)) { Update-DataHistoryUi; return }
        $answer = [System.Windows.Forms.MessageBox]::Show(
            ((T '清除已保存的操作历史？') + [Environment]::NewLine + [Environment]::NewLine + (T '将删除日志文件：') + [Environment]::NewLine + $script:LogFile + [Environment]::NewLine + [Environment]::NewLine + (T 'Windows 更新备份、设置文件和锁定状态不会受影响。此操作不可撤销。')),
            (T 'WinUpdateLock - 数据与历史'),
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning,
            [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        try {
            Clear-UpdateLogFile -Path $script:LogFile
            try { Update-UiState } catch { }
            Update-DataHistoryUi
        } catch { Show-UiMessage ((T '清除操作历史失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 数据与历史') 'Error' }
    })

    $closeBtn.Add_Click({
        if ($script:DataHistoryDialog) {
            $script:DataHistoryDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $script:DataHistoryDialog.Close()
        }
    })

    Initialize-UiDpiScale -Form $dlg
    try {
        $dlg.PerformLayout()
        $layoutScale = Get-UiFormDpiScale -Form $dlg
        if ($layoutScale -le 0) { $layoutScale = 1.0 }
        $layoutGap = [int][Math]::Round(12 * $layoutScale)
        $dataDefaultLabel.Top = $dataDesc.Bottom + [int][Math]::Round(8 * $layoutScale)
        $dataGroup.Height = $dataDefaultLabel.Bottom + [int][Math]::Round(16 * $layoutScale)
        $locationGroup.Top = $dataGroup.Bottom + $layoutGap
        $historyGroup.Top = $locationGroup.Bottom + $layoutGap
        $closeBtn.Top = $historyGroup.Bottom + $layoutGap
        $dlg.ClientSize = New-Object System.Drawing.Size($dlg.ClientSize.Width, ($closeBtn.Bottom + [int][Math]::Round(14 * $layoutScale)))
    } catch { }
    Update-DataHistoryUi
    Set-UiDialogChrome -Form $dlg
    try {
        if ($script:SettingsDialog) { [void]$dlg.ShowDialog($script:SettingsDialog) }
        else { [void]$dlg.ShowDialog($script:Form) }
    } finally {
        try { $dlg.Dispose() } catch { }
        $script:DataHistoryDialog = $null
        $script:DataHistoryUiControls = $null
    }
}

function Get-UpdateUiStateText {
    param([string]$State)
    if ($State -eq 'Locked') { return (T '已锁定（Windows 更新已停用）') }
    if ($State -eq 'Unlocked') { return (T '未锁定（Windows 更新正常运转）') }
    return (T '混合状态（部分锁定，建议修复）')
}

function Get-UpdateRepairModeText {
    param([string]$Mode)
    switch ($Mode) {
        'Reapply' { return (T '重新应用锁定并保留现有备份') }
        'Rebuild' { return (T '先永久解锁恢复 Windows 默认，再重新锁定并建立新备份') }
        'Relock' { return (T '重新锁定并建立新备份') }
        default { return (T '无需修复') }
    }
}

function Format-UpdateDiscoveryReport {
    param($Diagnostics)
    if (-not $Diagnostics) { return (T '尚未诊断。') }
    $d = $Diagnostics.Discovery
    if (-not $d) {
        $msg = (T '自动查找不可用。')
        if ($Diagnostics.DiscoveryError) { $msg += [Environment]::NewLine + [Environment]::NewLine + [string]$Diagnostics.DiscoveryError }
        return $msg
    }
    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add((T '自动查找已扫描 Windows 更新相关服务、计划任务和策略。'))
    [void]$lines.Add('')
    $services = @($d.Services)
    $extraServices = @($services | Where-Object { -not $_.IsBaseline })
    [void]$lines.Add((T '服务：共 ') + $services.Count + (T ' 个（额外 ') + $extraServices.Count + (T ' 个）'))
    foreach ($s in $extraServices) { [void]$lines.Add((T '  额外服务：') + [string]$s.Name + ' (' + [string]$s.StartType + ')') }
    $tasks = @($d.Tasks)
    $baselineTasks = @($tasks | Where-Object { $_.IsBaseline })
    $extraTasks = @($tasks | Where-Object { -not $_.IsBaseline })
    [void]$lines.Add((T '计划任务：共 ') + $tasks.Count + (T ' 个（内置 ') + $baselineTasks.Count + (T ' 个，额外 ') + $extraTasks.Count + (T ' 个）'))
    foreach ($t in $extraTasks) { [void]$lines.Add((T '  额外任务：') + [string]$t.TaskPath + [string]$t.TaskName + ' (' + [string]$t.State + ')') }
    $policies = @($d.Policies)
    $extraPolicies = @($policies | Where-Object { -not $_.IsBaseline })
    [void]$lines.Add((T '策略：共 ') + $policies.Count + (T ' 个（额外 ') + $extraPolicies.Count + (T ' 个；额外策略仅展示，不自动改写）'))
    foreach ($p in $extraPolicies) { [void]$lines.Add((T '  额外策略：') + [string]$p.Name + ' = ' + [string]$p.Value) }
    if ($extraServices.Count -eq 0 -and $extraTasks.Count -eq 0 -and $extraPolicies.Count -eq 0) { [void]$lines.Add((T '没有发现额外的更新组件。')) }
    if (-not $d.Complete) {
        [void]$lines.Add('')
        [void]$lines.Add((T '注意：本次自动查找不完整。需要管理员权限，并确保服务注册表、策略树和任务计划程序目录可访问；自动修复会被禁用，锁定/更新模式会保留上一次完整查找到的目标。'))
    } elseif (-not ($d.PSObject.Properties['Saved'] -and [bool]$d.Saved)) {
        [void]$lines.Add('')
        [void]$lines.Add((T '注意：本次自动查找结果未能保存到 discovery.json；自动修复会被禁用，后续进程可能仍使用旧目标。'))
    }
    $errors = @($d.Errors)
    if ($errors.Count -gt 0) {
        [void]$lines.Add('')
        [void]$lines.Add((T '查找提示：'))
        foreach ($e in ($errors | Select-Object -First 5)) { [void]$lines.Add('  · ' + [string]$e) }
    }
    [void]$lines.Add('')
    [void]$lines.Add((T '新发现的额外任务和服务会自动纳入发现后的锁定/修复目标；内置服务、任务和锁定策略仍按原规则处理。'))
    return ($lines -join [Environment]::NewLine)
}

function Format-UpdateDiagnosticsReport {
    param($Diagnostics)
    if (-not $Diagnostics) { return (T '尚未诊断。') }
    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add((T '当前状态：') + (Get-UpdateUiStateText -State ([string]$Diagnostics.State)))
    $adminText = (T '否')
    if ($Diagnostics.IsAdmin) { $adminText = (T '是') }
    [void]$lines.Add((T '管理员权限：') + $adminText)
    $backupText = (T '缺失、损坏或不完整')
    if ($Diagnostics.BackupValid) { $backupText = (T '完整可用') }
    [void]$lines.Add((T '备份文件：') + $backupText)
    if ($Diagnostics.UpdateMode) { [void]$lines.Add((T '更新模式：进行中（完成或取消更新后才能修复）')) }
    [void]$lines.Add('')
    $sc = $Diagnostics.SelfCheck
    if ($sc -and $sc.Healthy) {
        [void]$lines.Add((T '自检结果：通过，未发现问题。'))
    } elseif ($sc) {
        [void]$lines.Add((T '发现问题（') + [int]$sc.IssueCount + (T '）：'))
        foreach ($issue in @($sc.Issues)) { [void]$lines.Add('  · ' + [string]$issue) }
    } else {
        [void]$lines.Add((T '自检结果不可用。'))
    }
    [void]$lines.Add('')
    if ($Diagnostics.Repairable) {
        [void]$lines.Add((T '修复方式：') + (Get-UpdateRepairModeText -Mode ([string]$Diagnostics.RepairMode)) + (T '。'))
        [void]$lines.Add((T '点击“修复...”会按上述方式执行，完成后重新校验。'))
    } else {
        [void]$lines.Add((T '修复提示：') + [string]$Diagnostics.RepairBlockedReason)
    }
    try { [void]$lines.Add((T '诊断时间：') + ([datetime]$Diagnostics.CheckedAt).ToString('yyyy-MM-dd HH:mm:ss')) } catch { }
    return ($lines -join [Environment]::NewLine)
}

function Update-DiagnosticsDialogView {
    param($Diagnostics, [string]$ErrorMessage = '')
    $c = $script:DiagnosticsUiControls
    if (-not $c) { return }
    $script:DiagnosticsLast = $Diagnostics
    if (-not $Diagnostics) {
        $text = (T '诊断失败。')
        if ($ErrorMessage) { $text = (T '诊断失败：') + $ErrorMessage }
        try {
            $c.AutoFindBox.Text = $text
            $c.DiagnosticsBox.Text = $text
            $c.StatusLabel.Text = (T '诊断失败')
            $c.StatusLabel.ForeColor = $script:UiPalette.Danger
            $c.StatusCard.AccentColor = $script:UiPalette.Danger
            $c.RepairButton.Enabled = $false
            $c.ScanButton.Enabled = $true
        } catch { }
        return
    }
    try { $c.AutoFindBox.Text = (Format-UpdateDiscoveryReport -Diagnostics $Diagnostics) } catch { $c.AutoFindBox.Text = ((T '格式化自动查找结果失败: ') + $_.Exception.Message) }
    try { $c.DiagnosticsBox.Text = (Format-UpdateDiagnosticsReport -Diagnostics $Diagnostics) } catch { $c.DiagnosticsBox.Text = ((T '格式化诊断结果失败: ') + $_.Exception.Message) }
    try {
        $state = [string]$Diagnostics.State
        $stateColor = $script:UiPalette.Danger
        if ($state -eq 'Locked') { $stateColor = $script:UiPalette.Success }
        elseif ($state -eq 'Unlocked') { $stateColor = $script:UiPalette.Warning }
        $c.StatusLabel.Text = (Get-UpdateUiStateText -State $state)
        $c.StatusLabel.ForeColor = $stateColor
        $c.StatusCard.AccentColor = $stateColor
        $c.RepairButton.Enabled = [bool]$Diagnostics.Repairable
        $c.ScanButton.Enabled = $true
        try { $c.AutoFindBox.SelectionStart = 0; $c.AutoFindBox.ScrollToCaret() } catch { }
        try { $c.DiagnosticsBox.SelectionStart = 0; $c.DiagnosticsBox.ScrollToCaret() } catch { }
    } catch { }
}

function Update-DiagnosticsDialogData {
    $c = $script:DiagnosticsUiControls
    if (-not $c) { return }
    try {
        $c.ScanButton.Enabled = $false
        $c.RepairButton.Enabled = $false
        $c.StatusLabel.Text = (T '正在自动查找与诊断...')
        $c.StatusLabel.ForeColor = $script:UiPalette.Accent
        $c.StatusCard.AccentColor = $script:UiPalette.Accent
        $c.AutoFindBox.Text = (T '正在自动查找 Windows 更新相关服务、计划任务和策略...')
        $c.DiagnosticsBox.Text = (T '正在检查锁定状态、策略、ACL 和备份...')
        if ($c.Dialog) { $c.Dialog.UseWaitCursor = $true }
    } catch { }
    try {
        $result = Get-UpdateDiagnostics
        Update-DiagnosticsDialogView -Diagnostics $result
    } catch {
        Update-DiagnosticsDialogView -Diagnostics $null -ErrorMessage ([string]$_.Exception.Message)
    } finally {
        try { if ($c.Dialog) { $c.Dialog.UseWaitCursor = $false } } catch { }
        try { $c.ScanButton.Enabled = $true } catch { }
    }
}

function Show-DiagnosticsDialog {
    $script:DiagnosticsResult = 'close'
    $script:DiagnosticsLast = $null
    $dlg = New-Object System.Windows.Forms.Form
    $script:DiagnosticsDialog = $dlg
    $dlg.Text = (T 'WinUpdateLock 诊断与修复')
    $dlg.ClientSize = New-Object System.Drawing.Size(700, 600)
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = $script:UiPalette.Background
    $dlg.ForeColor = $script:UiPalette.Text
    $dlg.Font = Get-UiFont 9.5
    $dlg.Icon = $script:AppIcon
    $controls = @{}
    $controls.Dialog = $dlg
    $script:DiagnosticsUiControls = $controls

    $info = New-Object System.Windows.Forms.Label
    $info.Text = (T '自动查找 Windows 更新相关服务/任务/策略，并检查锁定状态；可自动修复漂移。')
    $info.Location = New-Object System.Drawing.Point(20, 14)
    $info.AutoSize = $true
    $info.ForeColor = $script:UiPalette.SecondaryText
    $dlg.Controls.Add($info)

    $statusCard = New-Object WulUi.CardPanel
    $statusCard.Location = New-Object System.Drawing.Point(16, 42)
    $statusCard.Size = New-Object System.Drawing.Size(668, 72)
    $statusCard.BackColor = $script:UiPalette.Background
    $statusCard.CardColor = $script:UiPalette.Surface
    $statusCard.BorderColor = $script:UiPalette.Border
    $statusCard.CornerRadius = 14
    $statusCard.AccentWidth = 4
    $statusCard.AccentColor = $script:UiPalette.Accent
    $dlg.Controls.Add($statusCard)
    $controls.StatusCard = $statusCard

    $statusCaption = New-Object System.Windows.Forms.Label
    $statusCaption.Text = (T '当前状态')
    $statusCaption.Location = New-Object System.Drawing.Point(22, 10)
    $statusCaption.AutoSize = $true
    $statusCaption.BackColor = $script:UiPalette.Surface
    $statusCaption.ForeColor = $script:UiPalette.Muted
    $statusCard.Controls.Add($statusCaption)

    $statusLabel = New-Object System.Windows.Forms.Label
    $statusLabel.Text = (T '正在扫描...')
    $statusLabel.Location = New-Object System.Drawing.Point(22, 28)
    $statusLabel.AutoSize = $true
    $statusLabel.BackColor = $script:UiPalette.Surface
    $statusLabel.ForeColor = $script:UiPalette.Accent
    $statusLabel.Font = Get-UiFont 13 -Bold
    $statusCard.Controls.Add($statusLabel)
    $controls.StatusLabel = $statusLabel

    $autoCard = New-Object WulUi.CardPanel
    $autoCard.Title = (T '自动查找')
    $autoCard.Location = New-Object System.Drawing.Point(16, 124)
    $autoCard.Size = New-Object System.Drawing.Size(668, 164)
    $autoCard.BackColor = $script:UiPalette.Background
    $autoCard.CardColor = $script:UiPalette.Surface
    $autoCard.BorderColor = $script:UiPalette.Border
    $autoCard.CornerRadius = 14
    $autoCard.TitleColor = $script:UiPalette.Text
    $autoCard.TitleFont = Get-UiFont 9.5 -Bold
    $autoCard.TitleLocation = New-Object System.Drawing.Point(18, 6)
    $dlg.Controls.Add($autoCard)

    $autoBox = New-Object System.Windows.Forms.TextBox
    $autoBox.Name = 'AutoFindBox'
    $autoBox.Location = New-Object System.Drawing.Point(18, 32)
    $autoBox.Size = New-Object System.Drawing.Size(632, 118)
    $autoBox.Multiline = $true
    $autoBox.ReadOnly = $true
    $autoBox.ScrollBars = 'Vertical'
    $autoBox.BorderStyle = 'None'
    $autoBox.BackColor = $script:UiPalette.SurfaceMuted
    $autoBox.ForeColor = $script:UiPalette.Text
    $autoBox.Font = Get-UiFont 8.5
    $autoBox.Text = (T '正在准备自动查找...')
    $autoCard.Controls.Add($autoBox)
    $controls.AutoFindBox = $autoBox

    $diagCard = New-Object WulUi.CardPanel
    $diagCard.Title = (T '诊断与修复')
    $diagCard.Location = New-Object System.Drawing.Point(16, 298)
    $diagCard.Size = New-Object System.Drawing.Size(668, 242)
    $diagCard.BackColor = $script:UiPalette.Background
    $diagCard.CardColor = $script:UiPalette.Surface
    $diagCard.BorderColor = $script:UiPalette.Border
    $diagCard.CornerRadius = 14
    $diagCard.TitleColor = $script:UiPalette.Text
    $diagCard.TitleFont = Get-UiFont 9.5 -Bold
    $diagCard.TitleLocation = New-Object System.Drawing.Point(18, 6)
    $dlg.Controls.Add($diagCard)

    $diagBox = New-Object System.Windows.Forms.TextBox
    $diagBox.Name = 'DiagnosticsBox'
    $diagBox.Location = New-Object System.Drawing.Point(18, 32)
    $diagBox.Size = New-Object System.Drawing.Size(632, 196)
    $diagBox.Multiline = $true
    $diagBox.ReadOnly = $true
    $diagBox.ScrollBars = 'Vertical'
    $diagBox.BorderStyle = 'None'
    $diagBox.BackColor = $script:UiPalette.SurfaceMuted
    $diagBox.ForeColor = $script:UiPalette.Text
    $diagBox.Font = Get-UiFont 8.5
    $diagBox.Text = (T '正在诊断...')
    $diagCard.Controls.Add($diagBox)
    $controls.DiagnosticsBox = $diagBox

    $scanBtn = New-Object WulUi.FlatButton
    $scanBtn.Name = 'DiagnosticsScan'
    $scanBtn.Text = (T '重新查找并诊断')
    $scanBtn.Location = New-Object System.Drawing.Point(16, 556)
    $scanBtn.Size = New-Object System.Drawing.Size(152, 34)
    $scanBtn.Add_Click({ Update-DiagnosticsDialogData })
    Set-UiButtonStyle -Button $scanBtn -Style 'Secondary'
    $dlg.Controls.Add($scanBtn)
    $controls.ScanButton = $scanBtn

    $repairBtn = New-Object WulUi.FlatButton
    $repairBtn.Name = 'DiagnosticsRepair'
    $repairBtn.Text = (T '修复...')
    $repairBtn.Location = New-Object System.Drawing.Point(476, 556)
    $repairBtn.Size = New-Object System.Drawing.Size(100, 34)
    $repairBtn.Enabled = $false
    $repairBtn.Add_Click({
        $last = $script:DiagnosticsLast
        if (-not $last -or -not $last.Repairable) { return }
        $modeText = Get-UpdateRepairModeText -Mode ([string]$last.RepairMode)
        $msg = (T '修复方式：') + $modeText + (T '。') + [Environment]::NewLine + [Environment]::NewLine + (T '自动发现的额外更新任务/服务也会纳入修复后的锁定。是否继续？')
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, (T 'WinUpdateLock - 修复'), [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $script:DiagnosticsResult = 'repair'
        if ($script:DiagnosticsDialog) {
            $script:DiagnosticsDialog.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $script:DiagnosticsDialog.Close()
        }
    })
    Set-UiButtonStyle -Button $repairBtn -Style 'Primary'
    $dlg.Controls.Add($repairBtn)
    $controls.RepairButton = $repairBtn

    $closeBtn = New-Object WulUi.FlatButton
    $closeBtn.Name = 'DiagnosticsClose'
    $closeBtn.Text = (T '关闭')
    $closeBtn.Location = New-Object System.Drawing.Point(584, 556)
    $closeBtn.Size = New-Object System.Drawing.Size(100, 34)
    $closeBtn.Add_Click({
        $script:DiagnosticsResult = 'close'
        if ($script:DiagnosticsDialog) {
            $script:DiagnosticsDialog.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
            $script:DiagnosticsDialog.Close()
        }
    })
    Set-UiButtonStyle -Button $closeBtn -Style 'Secondary'
    $dlg.Controls.Add($closeBtn)
    $controls.CloseButton = $closeBtn
    $dlg.CancelButton = $closeBtn

    $dlg.Add_FormClosing({
        param($sender, $e)
        if ($script:DiagnosticsDialog -and $script:DiagnosticsDialog.DialogResult -eq [System.Windows.Forms.DialogResult]::None) {
            $script:DiagnosticsResult = 'close'
        }
    })
    Initialize-UiDpiScale -Form $dlg
    Set-UiDialogChrome -Form $dlg
    $dlg.Add_Shown({ Update-DiagnosticsDialogData })
    [void]$dlg.ShowDialog($script:Form)
    $result = $script:DiagnosticsResult
    try { $dlg.Dispose() } catch { }
    $script:DiagnosticsDialog = $null
    $script:DiagnosticsUiControls = $null
    $script:DiagnosticsLast = $null
    return $result
}

function Invoke-DiagnosticsFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $action = 'close'
    try { $action = Show-DiagnosticsDialog }
    catch { Show-UiMessage ((T '打开诊断窗口失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 诊断与修复') 'Error'; return }
    try { Update-UiState } catch { }
    if ($action -eq 'repair') { Start-UpdateRepairFromUi }
}

function Start-UpdateRepairFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    Initialize-AppData
    Remove-Item -LiteralPath $script:RepairFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'repair' -BusyText (T '正在修复 Windows 更新锁定...') -Arguments @($script:CorePath, $script:JobStatusFile, $script:RepairFile) -JobScript {
        param($corePath, $statusFile, $repairFile)
        $err = ''
        $ok = $false
        try {
            . $corePath
            $result = Invoke-UpdateRepair
            $result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $repairFile -Encoding UTF8
            $ok = $true
        } catch { $err = [string]$_.Exception.Message }
        [ordered]@{ Ok = $ok; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Show-UpdateRepairResult {
    $result = $null
    if (Test-Path -LiteralPath $script:RepairFile) {
        try { $result = Get-Content -LiteralPath $script:RepairFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    }
    if (-not $result) {
        Show-UiMessage (T '修复任务已结束，但没有读取到修复结果。请打开日志查看详情。') (T 'WinUpdateLock - 修复结果') 'Warning'
        return
    }
    $lines = New-Object System.Collections.Generic.List[string]
    if ($result.Success) { [void]$lines.Add((T '修复完成。')) } else { [void]$lines.Add((T '修复未完全成功。')) }
    if ($result.Message) { [void]$lines.Add([string]$result.Message) }
    if ($result.Mode -and $result.Mode -ne 'None') { [void]$lines.Add((T '修复方式：') + (Get-UpdateRepairModeText -Mode ([string]$result.Mode)) + (T '。')) }
    if ($result.StateBefore -or $result.StateAfter) {
        $beforeText = Get-UpdateUiStateText -State ([string]$result.StateBefore)
        $afterText = Get-UpdateUiStateText -State ([string]$result.StateAfter)
        [void]$lines.Add((T '状态变化：') + $beforeText + ' → ' + $afterText)
    }
    $actions = @($result.Actions)
    if ($actions.Count -gt 0) {
        [void]$lines.Add('')
        [void]$lines.Add((T '已执行：'))
        foreach ($a in $actions) { [void]$lines.Add('  · ' + [string]$a) }
    }
    $remaining = @($result.RemainingIssues)
    if ($remaining.Count -gt 0) {
        [void]$lines.Add('')
        [void]$lines.Add((T '仍存在的问题（') + $remaining.Count + (T ' 个）：'))
        foreach ($issue in $remaining) { [void]$lines.Add('  · ' + [string]$issue) }
    }
    Remove-Item -LiteralPath $script:RepairFile -Force -ErrorAction SilentlyContinue
    $icon = 'Information'
    if (-not $result.Success -or $remaining.Count -gt 0) { $icon = 'Warning' }
    Show-UiMessage ($lines -join [Environment]::NewLine) (T 'WinUpdateLock - 修复结果') $icon
}

function Invoke-ToggleReminderFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $enabled = $false
    try { $enabled = Test-UpdateReminderEnabled } catch { }
    if ($enabled) {
        $ans = [System.Windows.Forms.MessageBox]::Show((T '关闭每月更新提醒？') + [Environment]::NewLine + (T '将删除 WinUpdateLock-Reminder 计划任务。'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        try {
            Disable-UpdateReminder
            Show-UiMessage (T '已关闭每月更新提醒。下一次提醒不会再出现。') (T 'WinUpdateLock - 每月更新提醒') 'Information'
        } catch {
            Show-UiMessage ((T '关闭每月更新提醒失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 每月更新提醒') 'Error'
        }
    } else {
        $reminderDay = 1
        $reminderTime = '10:00'
        if ($script:Settings) { $reminderDay = [int]$script:Settings.ReminderDay; $reminderTime = [string]$script:Settings.ReminderTime }
        $ans = [System.Windows.Forms.MessageBox]::Show((T '开启每月更新提醒？') + [Environment]::NewLine + (T '将创建 WinUpdateLock-Reminder 计划任务，每月 ') + $reminderDay + (T ' 日 ') + $reminderTime + (T ' 提醒你检查 Windows 更新（需要登录 Windows 时才会显示）。') + [Environment]::NewLine + (T '提醒中也会显示锁状态自检结果；时间可在“设置...”中修改。'), 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        try {
            Enable-UpdateReminder -DayOfMonth $reminderDay -Time $reminderTime
            Show-UiMessage ((T '已开启每月更新提醒：每月 ') + $reminderDay + (T ' 日 ') + $reminderTime + (T '（需要登录 Windows 时才会显示）。')) (T 'WinUpdateLock - 每月更新提醒') 'Information'
        } catch {
            Show-UiMessage ((T '开启每月更新提醒失败: ') + $_.Exception.Message) (T 'WinUpdateLock - 每月更新提醒') 'Error'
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
    $checkItem.Text = (T '检查软件更新')
    $checkItem.ShortcutKeyDisplayString = 'Ctrl+Shift+U'
    $checkItem.Add_Click({ Invoke-CheckAppUpdateFromUi })
    [void]$script:MoreMenu.Items.Add($checkItem)
    $keysItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $keysItem.Text = (T '快捷键')
    $keysItem.ShortcutKeyDisplayString = 'F1'
    $keysItem.Add_Click({ Show-ShortcutHelp })
    [void]$script:MoreMenu.Items.Add($keysItem)
    $settingsItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $settingsItem.Text = (T '设置...')
    $settingsItem.ShortcutKeyDisplayString = 'F8'
    $settingsItem.Add_Click({ Open-SettingsDialog })
    [void]$script:MoreMenu.Items.Add($settingsItem)
    $selfCheckItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $selfCheckItem.Text = (T '诊断与修复...')
    $selfCheckItem.ShortcutKeyDisplayString = 'F6'
    $selfCheckItem.Add_Click({ Invoke-DiagnosticsFromUi })
    [void]$script:MoreMenu.Items.Add($selfCheckItem)
    $reminderEnabled = $false
    try { $reminderEnabled = Test-UpdateReminderEnabled } catch { }
    $reminderItem = New-Object System.Windows.Forms.ToolStripMenuItem
    if ($reminderEnabled) { $reminderItem.Text = (T '每月更新提醒：已开启（点击关闭）') }
    else { $reminderItem.Text = (T '每月更新提醒：未开启（点击开启）') }
    $reminderItem.Add_Click({ Invoke-ToggleReminderFromUi })
    [void]$script:MoreMenu.Items.Add($reminderItem)
    [void]$script:MoreMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $uninstallItem = New-Object System.Windows.Forms.ToolStripMenuItem
    $uninstallItem.Text = (T '卸载 WinUpdateLock...')
    $uninstallItem.Add_Click({ Invoke-UninstallFromUi })
    [void]$script:MoreMenu.Items.Add($uninstallItem)
    [void]$script:MoreMenu.Show($script:MoreLink, (New-Object System.Drawing.Point(0, $script:MoreLink.Height)))
}

function Send-UpdateBalloon {
    param([string]$Text)
    if ($script:Tray) {
        try {
            $script:Tray.BalloonTipTitle = (T 'WinUpdateLock - 软件更新')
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
    if ($script:UpdateNoticeDialog) { return 'close' }
    Show-MainWindow
    $script:UpdateNoticeDialog = New-Object System.Windows.Forms.Form
    $dlg = $script:UpdateNoticeDialog
    $dlg.Text = $TitleText
    $dlg.StartPosition = 'CenterParent'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false
    $dlg.BackColor = $script:UiPalette.Background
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
    $messageLabel.BackColor = $script:UiPalette.Background
    $messageLabel.ForeColor = $script:UiPalette.Text
    $dlg.Controls.Add($messageLabel)
    if ($hasNotes) {
        $notesCaption = New-Object System.Windows.Forms.Label
        $notesCaption.Text = (T '新版本更新内容：')
        $notesCaption.Location = New-Object System.Drawing.Point(18, $notesCaptionY)
        $notesCaption.AutoSize = $true
        $notesCaption.BackColor = $script:UiPalette.Background
        $notesCaption.ForeColor = $script:UiPalette.Muted
        $dlg.Controls.Add($notesCaption)
        $notesBox = New-Object System.Windows.Forms.TextBox
        $notesBox.Multiline = $true
        $notesBox.ReadOnly = $true
        $notesBox.ScrollBars = 'Vertical'
        $notesBox.WordWrap = $true
        $notesBox.BackColor = $script:UiPalette.SurfaceMuted
        $notesBox.ForeColor = $script:UiPalette.Text
        $notesBox.Font = Get-UiFont 9
        $notesBox.Text = $Notes
        $notesBox.Location = New-Object System.Drawing.Point(18, $notesBoxY)
        $notesBox.Size = New-Object System.Drawing.Size(544, $notesBoxHeight)
        $dlg.Controls.Add($notesBox)
    }
    $urlCaption = New-Object System.Windows.Forms.Label
    $urlCaption.Text = (T '手动更新地址（可以复制，也可点“打开下载地址”）：')
    $urlCaption.Location = New-Object System.Drawing.Point(18, $urlCaptionY)
    $urlCaption.AutoSize = $true
    $urlCaption.BackColor = $script:UiPalette.Background
    $urlCaption.ForeColor = $script:UiPalette.Muted
    $dlg.Controls.Add($urlCaption)
    $urlBox = New-Object System.Windows.Forms.TextBox
    $urlBox.Text = $Url
    $urlBox.ReadOnly = $true
    $urlBox.Location = New-Object System.Drawing.Point(18, $urlBoxY)
    $urlBox.Size = New-Object System.Drawing.Size(544, 26)
    $urlBox.BackColor = $script:UiPalette.SurfaceMuted
    $urlBox.ForeColor = $script:UiPalette.Text
    $urlBox.Font = Get-UiFont 9.5
    $dlg.Controls.Add($urlBox)
    $openButton = New-Object WulUi.FlatButton
    $openButton.Text = (T '打开下载地址')
    $openButton.Location = New-Object System.Drawing.Point(18, $buttonY)
    $openButton.Size = New-Object System.Drawing.Size(150, 34)
    $openButton.Add_Click({ try { Start-Process $script:UpdateNoticeUrl } catch { } })
    Set-UiButtonStyle -Button $openButton -Style 'Secondary'
    $dlg.Controls.Add($openButton)
    $copyButton = New-Object WulUi.FlatButton
    $copyButton.Text = (T '复制地址')
    $copyButton.Location = New-Object System.Drawing.Point(176, $buttonY)
    $copyButton.Size = New-Object System.Drawing.Size(100, 34)
    $copyButton.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText($script:UpdateNoticeUrl) } catch { } })
    Set-UiButtonStyle -Button $copyButton -Style 'Secondary'
    $dlg.Controls.Add($copyButton)
    if ($OfferUpdate) {
        $updateButton = New-Object WulUi.FlatButton
        $updateButton.Text = (T '自动更新')
        $updateButton.Location = New-Object System.Drawing.Point(330, $buttonY)
        $updateButton.Size = New-Object System.Drawing.Size(110, 34)
        Set-UiButtonStyle -Button $updateButton -Style 'Primary'
        $updateButton.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $updateButton.Add_Click({ $script:UpdateNoticeResult = 'update'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($updateButton)
        $cancelButton = New-Object WulUi.FlatButton
        $cancelButton.Text = (T '暂不更新')
        $cancelButton.Location = New-Object System.Drawing.Point(446, $buttonY)
        $cancelButton.Size = New-Object System.Drawing.Size(116, 34)
        Set-UiButtonStyle -Button $cancelButton -Style 'Secondary'
        $cancelButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $cancelButton.Add_Click({ $script:UpdateNoticeResult = 'close'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($cancelButton)
        $dlg.AcceptButton = $updateButton
        $dlg.CancelButton = $cancelButton
        $dlg.ActiveControl = $updateButton
    } else {
        $closeButton = New-Object WulUi.FlatButton
        $closeButton.Text = (T '关闭')
        $closeButton.Location = New-Object System.Drawing.Point(462, $buttonY)
        $closeButton.Size = New-Object System.Drawing.Size(100, 34)
        Set-UiButtonStyle -Button $closeButton -Style 'Secondary'
        $closeButton.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $closeButton.Add_Click({ $script:UpdateNoticeResult = 'close'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($closeButton)
        $dlg.CancelButton = $closeButton
    }
    Initialize-UiDpiScale -Form $dlg
    Set-UiDialogChrome -Form $dlg
    [void]$dlg.ShowDialog($script:Form)
    $result = $script:UpdateNoticeResult
    try { $dlg.Dispose() } catch { }
    $script:UpdateNoticeDialog = $null
    return $result
}

function Read-UiJobJson {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Start-AppUpdateInstallJob {
    if ($script:Busy -or (Test-UiModalActive)) {
        Show-UiMessage (T '当前有另一个操作或对话框正在进行，请稍后再试。') 'WinUpdateLock' 'Warning'
        return
    }
    Initialize-AppData
    Remove-Item -LiteralPath $script:AppUpdateInstallFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'appinstall' -BusyText (T '正在下载并安装 WinUpdateLock 软件更新...') -Arguments @($script:CorePath, $script:JobStatusFile, $script:AppUpdateInstallFile) -JobScript {
        param($corePath, $statusFile, $resultFile)
        $err = ''
        $res = $null
        try {
            . $corePath
            $res = Invoke-AppUpdate
        } catch { $err = [string]$_.Exception.Message }
        $resultOk = $true
        try {
            [ordered]@{ Error = $err; Result = $res } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $resultFile -Encoding UTF8
        } catch {
            $resultOk = $false
            if (-not $err) { $err = (T '写入软件更新结果失败: ') + $_.Exception.Message }
        }
        [ordered]@{ Ok = $resultOk; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Show-AppUpdateCheckResult {
    $payload = Read-UiJobJson -Path $script:AppUpdateCheckFile
    $info = $null
    $errText = ''
    if ($payload) {
        if ($payload.PSObject.Properties['Info']) { $info = $payload.Info }
        if ($payload.PSObject.Properties['Error']) { $errText = [string]$payload.Error }
    }
    if (-not $info) {
        if (-not $errText) { $errText = (T '未收到软件更新检查结果。') }
        Send-UpdateBalloon ((T '自动检查软件更新失败。手动下载地址: ') + $script:AppRepositoryUrl)
        [void](Show-AppUpdateNotice -TitleText (T 'WinUpdateLock 无法检查软件更新') -MessageText ((T '自动检查软件更新失败：') + $errText + [Environment]::NewLine + [Environment]::NewLine + (T '你可以打开下面的 GitHub 地址查看并手动下载新版本；是否更新由你决定。') + [Environment]::NewLine + (T '如果错误与签名校验有关，请不要绕过校验手动安装该版本；请等待修复或核对官方说明。')) -Url $script:AppRepositoryUrl)
        return
    }
    if (-not $info.UpdateAvailable) {
        Show-UiMessage ((T '当前已是最新版本 v') + $info.CurrentVersion + (T '。')) 'WinUpdateLock' 'Information'
        return
    }
    if (($info.SignatureVerified -ne $true) -or [string]::IsNullOrWhiteSpace([string]$info.SigningKeyId)) {
        Show-UiMessage (T '更新清单签名未通过验证，已拒绝提供自动更新。') 'WinUpdateLock' 'Warning'
        return
    }
    $signatureText = [Environment]::NewLine + (T '更新清单签名校验通过（Ed25519，密钥: ') + [string]$info.SigningKeyId + (T '）。')
    $msg = (T '发现 WinUpdateLock 新版本 v') + $info.LatestVersion + (T '（当前 v') + $info.CurrentVersion + (T '）。') + [Environment]::NewLine + [Environment]::NewLine + (T '你可以点“自动更新”下载并安装，也可以打开下面的 GitHub 地址手动下载；是否更新由你决定。') + [Environment]::NewLine + (T '自动更新会先校验更新清单的 Ed25519 签名，再下载并校验安装包。') + [Environment]::NewLine + (T '自动更新会备份旧程序文件，Windows 更新锁定状态不受影响。') + $signatureText
    $notesText = [string]$info.Notes
    if ([string]::IsNullOrWhiteSpace($notesText)) {
        $notesText = (T '未能读取该版本的更新说明。')
        if (-not [string]::IsNullOrWhiteSpace([string]$info.NotesError)) { $notesText += ' ' + [string]$info.NotesError }
        $notesText += [Environment]::NewLine + (T '可以打开下面的下载地址查看完整更新说明。')
    }
    $url = [string]$info.RepositoryUrl
    if (-not $url) { $url = $script:AppRepositoryUrl }
    $choice = Show-AppUpdateNotice -TitleText ((T 'WinUpdateLock 新版本 v') + $info.LatestVersion) -MessageText $msg -Url $url -OfferUpdate -Notes $notesText
    if ($choice -ne 'update') { return }
    Start-AppUpdateInstallJob
}

function Show-AppUpdateInstallResult {
    $payload = Read-UiJobJson -Path $script:AppUpdateInstallFile
    $res = $null
    $errText = ''
    if ($payload) {
        if ($payload.PSObject.Properties['Result']) { $res = $payload.Result }
        if ($payload.PSObject.Properties['Error']) { $errText = [string]$payload.Error }
    }
    if (-not $res) {
        if (-not $errText) { $errText = (T '未收到软件更新结果。') }
        Send-UpdateBalloon ((T '自动更新失败。手动下载地址: ') + $script:AppRepositoryUrl)
        [void](Show-AppUpdateNotice -TitleText (T 'WinUpdateLock 自动更新失败') -MessageText ((T '自动更新失败：') + $errText + [Environment]::NewLine + [Environment]::NewLine + (T '你可以打开下面的地址手动更新；是否更新由你决定。') + [Environment]::NewLine + (T '如果错误与签名校验有关，请不要绕过校验手动安装该版本；请等待修复或核对官方说明。')) -Url $script:AppRepositoryUrl)
        return
    }
    if ($res.Installed) {
        Show-UiMessage ((T 'WinUpdateLock 已更新到 v') + $res.NewVersion + (T '。') + [Environment]::NewLine + (T '请退出并重新打开程序以使用新版本。') + [Environment]::NewLine + (T '旧程序文件已备份到: ') + $res.BackupDir) 'WinUpdateLock' 'Information'
    } else {
        Show-UiMessage ([string]$res.Message) 'WinUpdateLock' 'Information'
    }
}

function Invoke-CheckAppUpdateFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    if (Test-UpdateModeActive) {
        Show-UiMessage (T '请先完成当前 Windows 更新流程，再检查软件更新。') 'WinUpdateLock' 'Warning'
        return
    }
    Initialize-AppData
    Remove-Item -LiteralPath $script:AppUpdateCheckFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'appcheck' -BusyText (T '正在检查软件更新...') -Arguments @($script:CorePath, $script:JobStatusFile, $script:AppUpdateCheckFile) -JobScript {
        param($corePath, $statusFile, $resultFile)
        $err = ''
        $info = $null
        try {
            . $corePath
            $info = Get-AppUpdateInfo
        } catch { $err = [string]$_.Exception.Message }
        $resultOk = $true
        try {
            [ordered]@{ Error = $err; Info = $info } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $resultFile -Encoding UTF8
        } catch {
            $resultOk = $false
            if (-not $err) { $err = (T '写入软件更新检查结果失败: ') + $_.Exception.Message }
        }
        [ordered]@{ Ok = $resultOk; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Invoke-UninstallFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $msg = (T '确定要卸载 WinUpdateLock 吗？') + [Environment]::NewLine + (T '将永久恢复 Windows 自动更新，并删除本程序的计划任务、快捷方式、数据和应用文件。') + [Environment]::NewLine + (T '此操作不可撤销。')
    $ans = [System.Windows.Forms.MessageBox]::Show($msg, 'WinUpdateLock', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $uninstaller = Join-Path $PSScriptRoot 'Uninstall.ps1'
    if (-not (Test-Path -LiteralPath $uninstaller)) {
        Show-UiMessage (T '未找到 Uninstall.ps1。') 'WinUpdateLock' 'Error'
        return
    }
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $uninstaller + '" -Force -WaitForPid ' + $PID
    try {
        Start-Process -FilePath $script:PowerShellExePath -ArgumentList $argLine | Out-Null
    } catch {
        Show-UiMessage ((T '启动卸载程序失败: ') + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    $script:ExitRequested = $true
    $script:Form.Close()
}

# ---------------- main window ----------------
try { [void](Update-UiTheme -Force) } catch { }
if (-not $script:UiPalette) {
    $script:UiPalette = Get-UiThemePalette -EffectiveTheme 'light'
    $script:EffectiveUiTheme = 'light'
}
$script:Form = New-Object System.Windows.Forms.Form
$script:Form.Text = 'WinUpdateLock'
$script:Form.ClientSize = New-Object System.Drawing.Size(760, 632)
$script:Form.StartPosition = 'CenterScreen'
$script:Form.FormBorderStyle = 'FixedSingle'
$script:Form.MaximizeBox = $false
$script:Form.BackColor = $script:UiPalette.Background
$script:Form.ForeColor = $script:UiPalette.Text
$script:Form.Font = Get-UiFont 9.5
$script:Form.Icon = $script:AppIcon
$script:Form.KeyPreview = $true

$headerPanel = New-Object System.Windows.Forms.Panel
$headerPanel.Location = New-Object System.Drawing.Point(0, 0)
$headerPanel.Size = New-Object System.Drawing.Size(760, 92)
$headerPanel.BackColor = $script:UiPalette.Header
$script:Form.Controls.Add($headerPanel)

$headerAccent = New-Object System.Windows.Forms.Panel
$headerAccent.Location = New-Object System.Drawing.Point(0, 90)
$headerAccent.Size = New-Object System.Drawing.Size(760, 2)
$headerAccent.BackColor = $script:UiPalette.Accent
$headerPanel.Controls.Add($headerAccent)

$headerLogoImage = $null
try {
    $headerIcon = New-Object System.Drawing.Icon($script:IconPath, 256, 256)
    $headerLogoImage = $headerIcon.ToBitmap()
    $headerIcon.Dispose()
} catch {
    try { $headerLogoImage = $script:AppIcon.ToBitmap() } catch { $headerLogoImage = $null }
}
$headerLogo = New-Object System.Windows.Forms.PictureBox
$headerLogo.Location = New-Object System.Drawing.Point(24, 23)
$headerLogo.Size = New-Object System.Drawing.Size(46, 46)
$headerLogo.BackColor = $script:UiPalette.Header
$headerLogo.SizeMode = 'Zoom'
$headerLogo.TabStop = $false
if ($headerLogoImage) { $headerLogo.Image = $headerLogoImage }
$headerPanel.Controls.Add($headerLogo)

$title = New-Object System.Windows.Forms.Label
$title.Text = 'WinUpdateLock'
$title.Location = New-Object System.Drawing.Point(84, 16)
$title.AutoSize = $true
$title.BackColor = $script:UiPalette.Header
$title.Font = Get-UiFont 18 -Bold
$title.ForeColor = $script:UiPalette.HeaderText
$headerPanel.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = (T 'Windows 更新只在你点击的时候发生')
$subtitle.Location = New-Object System.Drawing.Point(86, 52)
$subtitle.AutoSize = $true
$subtitle.BackColor = $script:UiPalette.Header
$subtitle.ForeColor = $script:UiPalette.HeaderMuted
$headerPanel.Controls.Add($subtitle)

$settingsButton = New-Object WulUi.FlatButton
$settingsButton.Text = (T '设置...')
$settingsButton.Location = New-Object System.Drawing.Point(524, 30)
$settingsButton.Size = New-Object System.Drawing.Size(72, 32)
$settingsButton.Font = Get-UiFont 9
$settingsButton.TabIndex = 4
$settingsButton.Add_Click({ Open-SettingsDialog })
Set-UiButtonStyle -Button $settingsButton -Style 'HeaderGhost' -ParentColor $script:UiPalette.Header
$headerPanel.Controls.Add($settingsButton)

$moreButton = New-Object WulUi.FlatButton
$moreButton.Text = (T '更多...')
$moreButton.Location = New-Object System.Drawing.Point(604, 30)
$moreButton.Size = New-Object System.Drawing.Size(64, 32)
$moreButton.Font = Get-UiFont 9
$moreButton.TabIndex = 5
$moreButton.Add_Click({ Show-MoreMenu })
Set-UiButtonStyle -Button $moreButton -Style 'HeaderGhost' -ParentColor $script:UiPalette.Header
$headerPanel.Controls.Add($moreButton)
$script:MoreLink = $moreButton

$githubButton = New-Object WulUi.FlatButton
$githubButton.Text = 'GitHub'
$githubButton.Location = New-Object System.Drawing.Point(676, 30)
$githubButton.Size = New-Object System.Drawing.Size(64, 32)
$githubButton.Font = Get-UiFont 9
$githubButton.TabIndex = 6
$githubButton.Add_Click({ try { Start-Process $script:AppRepositoryUrl } catch { } })
Set-UiButtonStyle -Button $githubButton -Style 'HeaderGhost' -ParentColor $script:UiPalette.Header
$headerPanel.Controls.Add($githubButton)

$statusCard = New-Object WulUi.CardPanel
$statusCard.Location = New-Object System.Drawing.Point(20, 108)
$statusCard.Size = New-Object System.Drawing.Size(720, 160)
$statusCard.BackColor = $script:UiPalette.Background
$statusCard.CardColor = $script:UiPalette.Surface
$statusCard.BorderColor = $script:UiPalette.Border
$statusCard.CornerRadius = 16
$statusCard.BorderThickness = 1
$statusCard.AccentWidth = 4
$statusCard.AccentColor = $script:UiPalette.Accent
$script:StatusCard = $statusCard
$script:Form.Controls.Add($statusCard)

$stateCaption = New-Object System.Windows.Forms.Label
$stateCaption.Text = (T '当前状态')
$stateCaption.Location = New-Object System.Drawing.Point(24, 16)
$stateCaption.AutoSize = $true
$stateCaption.BackColor = $script:UiPalette.Surface
$stateCaption.ForeColor = $script:UiPalette.Muted
$statusCard.Controls.Add($stateCaption)

$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Text = (T '正在读取...')
$script:StatusLabel.Location = New-Object System.Drawing.Point(24, 32)
$script:StatusLabel.AutoSize = $true
$script:StatusLabel.BackColor = $script:UiPalette.Surface
$script:StatusLabel.Font = Get-UiFont 16.5 -Bold
$statusCard.Controls.Add($script:StatusLabel)

$script:ServiceStatusLabels = @()
$servicePositions = @(24, 236, 448)
for ($i = 0; $i -lt $script:ServiceNames.Count; $i++) {
    $serviceLabel = New-Object System.Windows.Forms.Label
    $serviceLabel.Text = ''
    $serviceLabel.Location = New-Object System.Drawing.Point($servicePositions[[Math]::Min($i, $servicePositions.Count - 1)], 82)
    $serviceLabel.AutoSize = $true
    $serviceLabel.BackColor = $script:UiPalette.Surface
    $serviceLabel.ForeColor = $script:UiPalette.Muted
    $serviceLabel.Font = Get-UiFont 9
    $statusCard.Controls.Add($serviceLabel)
    $script:ServiceStatusLabels += $serviceLabel
}

$script:OverviewSummaryLabel = New-Object System.Windows.Forms.Label
$script:OverviewSummaryLabel.Location = New-Object System.Drawing.Point(24, 113)
$script:OverviewSummaryLabel.Size = New-Object System.Drawing.Size(668, 22)
$script:OverviewSummaryLabel.AutoSize = $false
$script:OverviewSummaryLabel.AutoEllipsis = $true
$script:OverviewSummaryLabel.BackColor = $script:UiPalette.Surface
$script:OverviewSummaryLabel.ForeColor = $script:UiPalette.Muted
$script:OverviewSummaryLabel.Font = Get-UiFont 9
$script:OverviewSummaryLabel.Text = (T '正在读取保护详情...')
$statusCard.Controls.Add($script:OverviewSummaryLabel)

$script:UpdateButton = New-Object WulUi.FlatButton
$script:UpdateButton.Text = (T '我要更新...')
$script:UpdateButton.Location = New-Object System.Drawing.Point(20, 280)
$script:UpdateButton.Size = New-Object System.Drawing.Size(176, 44)
$script:UpdateButton.Font = Get-UiFont 10 -Bold
$script:UpdateButton.Add_Click({ Start-UpdateQuery })
Set-UiButtonStyle -Button $script:UpdateButton -Style 'Primary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:UpdateButton)

$script:LockButton = New-Object WulUi.FlatButton
$script:LockButton.Text = (T '锁定更新')
$script:LockButton.Location = New-Object System.Drawing.Point(208, 280)
$script:LockButton.Size = New-Object System.Drawing.Size(112, 44)
$script:LockButton.Font = Get-UiFont 9.5
$script:LockButton.Add_Click({ Invoke-LockFromUi })
Set-UiButtonStyle -Button $script:LockButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:LockButton)

$script:UnlockButton = New-Object WulUi.FlatButton
$script:UnlockButton.Text = (T '永久解锁')
$script:UnlockButton.Location = New-Object System.Drawing.Point(332, 280)
$script:UnlockButton.Size = New-Object System.Drawing.Size(140, 44)
$script:UnlockButton.Font = Get-UiFont 9.5
$script:UnlockButton.Add_Click({ Invoke-UnlockFromUi })
Set-UiButtonStyle -Button $script:UnlockButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:UnlockButton)

$script:RefreshButton = New-Object WulUi.FlatButton
$script:RefreshButton.Text = (T '刷新状态')
$script:RefreshButton.Location = New-Object System.Drawing.Point(600, 280)
$script:RefreshButton.Size = New-Object System.Drawing.Size(120, 44)
$script:RefreshButton.Font = Get-UiFont 9.5
$script:RefreshButton.Add_Click({ Update-UiState })
Set-UiButtonStyle -Button $script:RefreshButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:RefreshButton)

$script:CancelButton = New-Object WulUi.FlatButton
$script:CancelButton.Text = (T '取消任务')
$script:CancelButton.Location = New-Object System.Drawing.Point(484, 280)
$script:CancelButton.Size = New-Object System.Drawing.Size(104, 44)
$script:CancelButton.Font = Get-UiFont 9
$script:CancelButton.Visible = $false
$script:CancelButton.Add_Click({ Invoke-CancelUiJobFromUi })
Set-UiButtonStyle -Button $script:CancelButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:CancelButton)

$script:BusyLabel = New-Object System.Windows.Forms.Label
$script:BusyLabel.Location = New-Object System.Drawing.Point(20, 332)
$script:BusyLabel.Size = New-Object System.Drawing.Size(600, 20)
$script:BusyLabel.Font = Get-UiFont 9
$script:BusyLabel.ForeColor = $script:UiPalette.Accent
$script:BusyLabel.Visible = $false
$script:Form.Controls.Add($script:BusyLabel)

$script:ProgressBar = New-Object System.Windows.Forms.ProgressBar
$script:ProgressBar.Location = New-Object System.Drawing.Point(20, 356)
$script:ProgressBar.Size = New-Object System.Drawing.Size(720, 8)
$script:ProgressBar.Style = 'Marquee'
$script:ProgressBar.Visible = $false
$script:Form.Controls.Add($script:ProgressBar)

$logCard = New-Object WulUi.CardPanel
$logCard.Location = New-Object System.Drawing.Point(20, 376)
$logCard.Size = New-Object System.Drawing.Size(720, 204)
$logCard.BackColor = $script:UiPalette.Background
$logCard.CardColor = $script:UiPalette.Surface
$logCard.BorderColor = $script:UiPalette.Border
$logCard.CornerRadius = 16
$logCard.BorderThickness = 1
$script:Form.Controls.Add($logCard)

$logTitle = New-Object System.Windows.Forms.Label
$logTitle.Text = (T '最近操作')
$logTitle.Location = New-Object System.Drawing.Point(24, 14)
$logTitle.AutoSize = $true
$logTitle.BackColor = $script:UiPalette.Surface
$logTitle.ForeColor = $script:UiPalette.Text
$logTitle.Font = Get-UiFont 10 -Bold
$logCard.Controls.Add($logTitle)

$searchGlyph = New-Object System.Windows.Forms.Label
$searchGlyph.Text = [string][char]0xE721
$searchGlyph.Location = New-Object System.Drawing.Point(462, 14)
$searchGlyph.Size = New-Object System.Drawing.Size(22, 22)
$searchGlyph.BackColor = $script:UiPalette.Surface
$searchGlyph.ForeColor = $script:UiPalette.Muted
$searchGlyph.Font = New-Object System.Drawing.Font('Segoe MDL2 Assets', 10)
$searchGlyph.TextAlign = 'MiddleCenter'
$searchGlyph.TabStop = $false
$logCard.Controls.Add($searchGlyph)

$script:LogSearchBox = New-Object System.Windows.Forms.TextBox
$script:LogSearchBox.Location = New-Object System.Drawing.Point(490, 11)
$script:LogSearchBox.Size = New-Object System.Drawing.Size(206, 26)
$script:LogSearchBox.BackColor = $script:UiPalette.SurfaceMuted
$script:LogSearchBox.ForeColor = $script:UiPalette.Text
$script:LogSearchBox.BorderStyle = 'FixedSingle'
$script:LogSearchBox.Font = Get-UiFont 9
$script:LogSearchBox.Name = 'LogSearchBox'
$script:LogSearchBox.AccessibleName = (T '筛选日志')
$script:LogSearchBox.Add_TextChanged({ Update-LogView })
$logCard.Controls.Add($script:LogSearchBox)

$logAreaCard = New-Object WulUi.CardPanel
$logAreaCard.Location = New-Object System.Drawing.Point(20, 48)
$logAreaCard.Size = New-Object System.Drawing.Size(680, 138)
$logAreaCard.BackColor = $script:UiPalette.Surface
$logAreaCard.CardColor = $script:UiPalette.SurfaceMuted
$logAreaCard.BorderColor = $script:UiPalette.Border
$logAreaCard.CornerRadius = 10
$logAreaCard.BorderThickness = 1
$logCard.Controls.Add($logAreaCard)

$script:LogBox = New-Object System.Windows.Forms.TextBox
$script:LogBox.Location = New-Object System.Drawing.Point(10, 8)
$script:LogBox.Size = New-Object System.Drawing.Size(660, 122)
$script:LogBox.Multiline = $true
$script:LogBox.ReadOnly = $true
$script:LogBox.ScrollBars = 'Vertical'
$script:LogBox.BorderStyle = 'None'
$script:LogBox.BackColor = $script:UiPalette.SurfaceMuted
$script:LogBox.ForeColor = $script:UiPalette.Text
$script:LogBox.Font = Get-UiFont 8.5
$script:LogBox.Name = 'LogBox'
$logAreaCard.Controls.Add($script:LogBox)

$footer = New-Object System.Windows.Forms.Label
$footer.Text = 'v' + $script:Version + (T '   F1 快捷键   日志: ') + $script:LogFile
$script:FooterLabel = $footer
$footer.Location = New-Object System.Drawing.Point(20, 590)
$footer.Size = New-Object System.Drawing.Size(620, 20)
$footer.AutoSize = $false
$footer.AutoEllipsis = $true
$footer.BackColor = $script:UiPalette.Background
$footer.ForeColor = $script:UiPalette.Faint
$footer.Font = Get-UiFont 8.5
$script:Form.Controls.Add($footer)

$script:ExitButton = New-Object WulUi.FlatButton
$script:ExitButton.Text = (T '退出')
$script:ExitButton.Location = New-Object System.Drawing.Point(660, 584)
$script:ExitButton.Size = New-Object System.Drawing.Size(80, 32)
$script:ExitButton.Font = Get-UiFont 9
$script:ExitButton.Add_Click({ $script:ExitRequested = $true; $script:Form.Close() })
Set-UiButtonStyle -Button $script:ExitButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:ExitButton)

$script:UiToolTip = New-Object System.Windows.Forms.ToolTip
$script:UiToolTip.AutoPopDelay = 6000
$script:UiToolTip.InitialDelay = 500
$script:UiToolTip.ReshowDelay = 100
try {
    $script:UiToolTip.SetToolTip($settingsButton, (T '设置（F8）'))
    $script:UiToolTip.SetToolTip($moreButton, (T '更多操作'))
    $script:UiToolTip.SetToolTip($githubButton, (T '打开 GitHub 仓库'))
    $script:UiToolTip.SetToolTip($script:UpdateButton, (T '选择并安装 Windows 更新，完成后会自动重新上锁'))
    $script:UiToolTip.SetToolTip($script:LockButton, (T '立即恢复锁定（Ctrl+L）'))
    $script:UiToolTip.SetToolTip($script:UnlockButton, (T '永久解除更新锁定（Ctrl+U）；之后需要手动重新锁定'))
    $script:UiToolTip.SetToolTip($script:RefreshButton, (T '刷新状态（F5）'))
if ($script:CancelButton) { $script:UiToolTip.SetToolTip($script:CancelButton, (T '取消当前后台任务')) }
    $script:UiToolTip.SetToolTip($script:LogSearchBox, (T '筛选日志内容（Ctrl+F）'))
    $script:UiToolTip.SetToolTip($script:LogBox, (T '显示最近 25 条日志；输入筛选词后会在最近 500 条中查找'))
} catch { }

try {
    $script:TrayIcons['Locked'] = New-UiStateIcon -Color $script:UiPalette.Success
    $script:TrayIcons['Unlocked'] = New-UiStateIcon -Color $script:UiPalette.Warning
    $script:TrayIcons['Mixed'] = New-UiStateIcon -Color $script:UiPalette.Danger
} catch { }

$script:Form.Add_KeyDown({
    param($sender, $e)
    if ($e.Control) {
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::F) {
            $e.Handled = $true; $e.SuppressKeyPress = $true
            if ($script:LogSearchBox) { $script:LogSearchBox.Focus(); $script:LogSearchBox.SelectAll() }
            return
        }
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
        Invoke-DiagnosticsFromUi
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
$script:UiTimer.Interval = 1000
$script:UiTimer.Add_Tick({
    try { Update-UiOpenFormDpi } catch { }
    if ($script:ShowEvent) {
        try { if ($script:ShowEvent.WaitOne(0)) { Show-MainWindow } } catch { }
    }
    if (-not (Test-UiModalActive)) {
        try { [void](Update-UiTheme) } catch { }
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
                $script:Tray.BalloonTipText = (T '已最小化到托盘。双击托盘图标可以重新打开。')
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
$script:TrayStatusItem.Text = (T '状态: 读取中')
$script:TrayStatusItem.Enabled = $false
[void]$script:TrayMenu.Items.Add($script:TrayStatusItem)
[void]$script:TrayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$openItem = New-Object System.Windows.Forms.ToolStripMenuItem
$openItem.Text = (T '打开 WinUpdateLock')
$openItem.Add_Click({ Show-MainWindow })
[void]$script:TrayMenu.Items.Add($openItem)
$script:TrayLockItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayLockItem.Text = (T '锁定更新')
$script:TrayLockItem.Add_Click({ Invoke-LockFromUi })
[void]$script:TrayMenu.Items.Add($script:TrayLockItem)
$script:TrayUnlockItem = New-Object System.Windows.Forms.ToolStripMenuItem
$script:TrayUnlockItem.Text = (T '永久解锁')
$script:TrayUnlockItem.Add_Click({ Invoke-UnlockFromUi })
[void]$script:TrayMenu.Items.Add($script:TrayUnlockItem)
[void]$script:TrayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$trayCheckItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayCheckItem.Text = (T '检查软件更新')
$trayCheckItem.Add_Click({ Invoke-CheckAppUpdateFromUi })
[void]$script:TrayMenu.Items.Add($trayCheckItem)
$trayUninstallItem = New-Object System.Windows.Forms.ToolStripMenuItem
$trayUninstallItem.Text = (T '卸载 WinUpdateLock...')
$trayUninstallItem.Add_Click({ Invoke-UninstallFromUi })
[void]$script:TrayMenu.Items.Add($trayUninstallItem)
[void]$script:TrayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$exitItem = New-Object System.Windows.Forms.ToolStripMenuItem
$exitItem.Text = (T '退出')
$exitItem.Add_Click({
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $script:ExitRequested = $true; $script:Form.Close()
})
[void]$script:TrayMenu.Items.Add($exitItem)
$script:TrayMenu.Add_Opening({
    if ($script:TrayStatusItem) {
        $st = Get-OverallState
        if ($st -eq 'Locked') { $script:TrayStatusItem.Text = (T '状态: 已锁定') }
        elseif ($st -eq 'Unlocked') { $script:TrayStatusItem.Text = (T '状态: 未锁定') }
        else { $script:TrayStatusItem.Text = (T '状态: 混合') }
        if ($script:TrayLockItem) { $script:TrayLockItem.Enabled = ((-not $script:Busy) -and (-not $script:SelDialog) -and ($st -ne 'Locked')) }
        if ($script:TrayUnlockItem) { $script:TrayUnlockItem.Enabled = ((-not $script:Busy) -and (-not $script:SelDialog) -and ($st -ne 'Unlocked')) }
    }
})
$script:Tray.ContextMenuStrip = $script:TrayMenu
$script:Tray.Visible = $true

$script:Form.Add_Shown({
    try { [WulUi.Native]::UseDarkTitleBar($script:Form) } catch { }
    try { Update-UiControlWindowThemes -Control $script:Form -Dark ($script:EffectiveUiTheme -eq 'dark') } catch { }
    if ($script:LogSearchBox) { try { [WulUi.Native]::SetCueBanner($script:LogSearchBox, (T '筛选日志 (Ctrl+F)')) } catch { } }
    Update-UiState
    if ($script:UiTimer) { $script:UiTimer.Start() }
    if ($FirstRun -and -not $Hidden -and -not $SmokeTest) {
        try { Start-FirstRunSetup } catch {
            try { Show-UiMessage (((T '首次设置启动失败：')) + [string]$_.Exception.Message) 'WinUpdateLock' 'Warning' } catch { }
        }
    }
})

$script:Form.Add_FormClosing({
    param($sender, $e)
    if ($script:Busy) {
        $e.Cancel = $true
        Show-UiMessage (T '操作进行中，请取消任务或等待完成后再关闭。') 'WinUpdateLock' 'Warning'
        return
    }
    if ($script:Settings -and $script:Settings.CloseToTray -and (-not $script:ExitRequested) -and ($e.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing)) {
        $e.Cancel = $true
        $script:Form.Hide()
        $script:Form.ShowInTaskbar = $false
        if ($script:Tray) {
            $script:Tray.BalloonTipTitle = 'WinUpdateLock'
            $script:Tray.BalloonTipText = (T '程序仍在托盘运行。双击托盘图标可以重新打开，右键菜单可退出。')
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

Initialize-UiDpiScale -Form $script:Form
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

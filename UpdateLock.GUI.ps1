#Requires -Version 5.1
<#
    WinUpdateLock GUI (v0.8.0)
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

        public static void SetCueBanner(TextBox box, string text)
        {
            try { if (box != null) SendMessage(box.Handle, 0x1501, (IntPtr)1, text); } catch { }
        }

        public static void UseDarkTitleBar(Form form)
        {
            try { if (form != null) { int on = 1; DwmSetWindowAttribute(form.Handle, 20, ref on, 4); } } catch { }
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
            Color border = Enabled ? ButtonBorderColor : Color.FromArgb(226, 232, 240);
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
$script:SettingsDialog = $null
$script:ExitRequested = $false
$script:HiddenContext = $null
$script:CorePath = Join-Path $PSScriptRoot 'UpdateLock.Core.ps1'
$script:JobStatusFile = Join-Path $script:DataDir 'gui-job-status.json'
$script:QueryFile = Join-Path $script:DataDir 'gui-query.json'
$script:InstallFile = Join-Path $script:DataDir 'gui-install.json'
$script:SelectionFile = Join-Path $script:DataDir 'gui-selection.json'
$script:AppUpdateCheckFile = Join-Path $script:DataDir 'gui-app-update-check.json'
$script:AppUpdateInstallFile = Join-Path $script:DataDir 'gui-app-update-install.json'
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
$script:TrayIcons = @{}
$script:StatusCard = $null
$script:ServiceStatusLabels = @()
$script:OverviewSummaryLabel = $null
$script:LogSearchBox = $null
$script:UiToolTip = $null
$script:UiPalette = @{
    Background = [System.Drawing.Color]::FromArgb(244, 247, 251)
    Surface = [System.Drawing.Color]::FromArgb(255, 255, 255)
    SurfaceMuted = [System.Drawing.Color]::FromArgb(248, 250, 252)
    Border = [System.Drawing.Color]::FromArgb(226, 232, 240)
    BorderStrong = [System.Drawing.Color]::FromArgb(203, 213, 225)
    Text = [System.Drawing.Color]::FromArgb(15, 23, 42)
    Muted = [System.Drawing.Color]::FromArgb(100, 116, 139)
    Faint = [System.Drawing.Color]::FromArgb(148, 163, 184)
    Accent = [System.Drawing.Color]::FromArgb(37, 99, 235)
    AccentHover = [System.Drawing.Color]::FromArgb(29, 78, 216)
    AccentPressed = [System.Drawing.Color]::FromArgb(30, 64, 175)
    Header = [System.Drawing.Color]::FromArgb(10, 22, 40)
    HeaderHover = [System.Drawing.Color]::FromArgb(26, 43, 68)
    HeaderPressed = [System.Drawing.Color]::FromArgb(38, 60, 92)
    HeaderText = [System.Drawing.Color]::FromArgb(255, 255, 255)
    HeaderMuted = [System.Drawing.Color]::FromArgb(165, 188, 219)
    Success = [System.Drawing.Color]::FromArgb(21, 128, 61)
    Warning = [System.Drawing.Color]::FromArgb(180, 83, 9)
    Danger = [System.Drawing.Color]::FromArgb(185, 28, 28)
}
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

function Test-UiModalActive {
    return [bool]($script:SelDialog -or $script:SettingsDialog -or $script:DataHistoryDialog -or $script:UpdateNoticeDialog)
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
    $Button.DisabledFillColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
    $Button.DisabledTextColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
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
            $Button.HoverColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
            $Button.PressedColor = [System.Drawing.Color]::FromArgb(226, 232, 240)
            $Button.ButtonTextColor = $script:UiPalette.Text
            $Button.ButtonBorderColor = [System.Drawing.Color]::Transparent
            $Button.FocusColor = $script:UiPalette.Accent
        }
        'Danger' {
            $Button.BorderThickness = 1
            $Button.FillColor = [System.Drawing.Color]::FromArgb(254, 242, 242)
            $Button.HoverColor = [System.Drawing.Color]::FromArgb(254, 226, 226)
            $Button.PressedColor = [System.Drawing.Color]::FromArgb(252, 213, 213)
            $Button.ButtonTextColor = [System.Drawing.Color]::FromArgb(185, 28, 28)
            $Button.ButtonBorderColor = [System.Drawing.Color]::FromArgb(252, 165, 165)
            $Button.FocusColor = [System.Drawing.Color]::FromArgb(185, 28, 28)
        }
        default {
            $Button.BorderThickness = 1
            $Button.FillColor = $script:UiPalette.Surface
            $Button.HoverColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
            $Button.PressedColor = [System.Drawing.Color]::FromArgb(226, 232, 240)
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
            else { $text = '（没有匹配的日志）' }
        } else {
            $lines = @(Get-Content -LiteralPath $script:LogFile -Tail 25 -Encoding UTF8 -ErrorAction SilentlyContinue)
            if ($lines.Count -gt 0) { $text = ($lines -join [Environment]::NewLine) }
            else { $text = '（暂无日志）' }
        }
    } catch {
        $text = '（读取日志失败）'
    }
    if ($script:LogBox.Text -ne $text) {
        $script:LogBox.Text = $text
        $script:LogBox.SelectionStart = $script:LogBox.Text.Length
        $script:LogBox.ScrollToCaret()
    }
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
    $stateText = '混合状态（建议重新锁定）'
    $stateColor = $palette.Danger
    $stateKey = 'Mixed'
    if ($state -eq 'Locked') {
        $stateText = '已锁定（Windows 更新已停用）'
        $stateColor = $palette.Success
        $stateKey = 'Locked'
    } elseif ($state -eq 'Unlocked') {
        $stateText = '未锁定（Windows 更新正常运转）'
        $stateColor = $palette.Warning
        $stateKey = 'Unlocked'
    }
    $shortState = '混合'
    if ($state -eq 'Locked') { $shortState = '已锁定' }
    elseif ($state -eq 'Unlocked') { $shortState = '未锁定' }
    if ($script:Tray) {
        try {
            $script:Tray.Text = 'WinUpdateLock - ' + $shortState
            if ($script:TrayIcons.ContainsKey($stateKey) -and $script:TrayIcons[$stateKey]) {
                $script:Tray.Icon = $script:TrayIcons[$stateKey]
            }
        } catch { }
    }
    if ($script:TrayStatusItem) { $script:TrayStatusItem.Text = '状态: ' + $shortState }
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
        $status = '未找到'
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
    $detail += ('更新任务: 可用/就绪=' + $enabled + '，禁用=' + $disabled)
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
    $backupSummary = '不存在'
    if (Test-Path -LiteralPath $script:BackupFile) {
        $b = Read-Backup
        if ($b) {
            $backupSummary = '存在'
            try {
                $created = [datetime]$b.CreatedAt
                $backupSummary += '（' + $created.ToString('yyyy-MM-dd HH:mm') + '）'
            } catch { }
        } else { $backupSummary = '读取失败' }
    }
    $detail += ('备份: ' + $backupSummary)
    if ($script:OverviewSummaryLabel) {
        $script:OverviewSummaryLabel.Text = '更新任务 ' + $enabled + ' 可用 / ' + $disabled + ' 禁用    ·    策略 ' + $policyOn + '/' + $policyTotal + '    ·    备份 ' + $backupSummary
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
        [string]$BusyText
    )
    if ($script:Busy) { return }
    Initialize-AppData
    Remove-Item -LiteralPath $script:JobStatusFile -Force -ErrorAction SilentlyContinue
    Set-UiBusy -Busy $true -Text $BusyText
    $script:JobKind = $Kind
    try {
        $script:Job = Start-Job -ScriptBlock $JobScript -ArgumentList $Arguments
    } catch {
        $script:Job = $null
        $script:JobKind = ''
        Set-UiBusy -Busy $false
        try { Update-UiState } catch { }
        Show-UiMessage ('无法启动后台任务: ' + $_.Exception.Message) 'WinUpdateLock' 'Error'
        return
    }
    if ($script:UiTimer) {
        $script:UiTimer.Interval = 250
        $script:UiTimer.Start()
    }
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
    $script:SelDialog.BackColor = $script:UiPalette.Background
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
    $lbl.BackColor = $script:UiPalette.Background
    $lbl.ForeColor = $script:UiPalette.Text
    $script:SelDialog.Controls.Add($lbl)

    $script:SelFeatureCheck = New-Object System.Windows.Forms.CheckBox
    $script:SelFeatureCheck.Text = '显示功能更新（大版本升级，可能耗时更长并需要重启）'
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
    $script:SelList.HorizontalScrollbar = $true
    $script:SelList.IntegralHeight = $false
    $script:SelDialog.Controls.Add($script:SelList)
    Update-UpdateSelectionList

    $script:SelAutoRestartCheck = New-Object System.Windows.Forms.CheckBox
    $script:SelAutoRestartCheck.Text = '更新完成后如需重启，60 秒后自动重启（可用 shutdown /a 取消）'
    $script:SelAutoRestartCheck.Location = New-Object System.Drawing.Point(16, 336)
    $script:SelAutoRestartCheck.AutoSize = $true
    $script:SelAutoRestartCheck.BackColor = $script:UiPalette.Background
    $script:SelDialog.Controls.Add($script:SelAutoRestartCheck)

    $btnAll = New-Object WulUi.FlatButton
    $btnAll.Text = '全选'
    $btnAll.Location = New-Object System.Drawing.Point(16, 374)
    $btnAll.Size = New-Object System.Drawing.Size(76, 34)
    Set-UiButtonStyle -Button $btnAll -Style 'Secondary'
    $btnAll.Add_Click({
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) { $script:SelList.SetItemChecked($i, $true) }
    })
    $script:SelDialog.Controls.Add($btnAll)

    $btnNone = New-Object WulUi.FlatButton
    $btnNone.Text = '清空'
    $btnNone.Location = New-Object System.Drawing.Point(100, 374)
    $btnNone.Size = New-Object System.Drawing.Size(76, 34)
    Set-UiButtonStyle -Button $btnNone -Style 'Secondary'
    $btnNone.Add_Click({
        for ($i = 0; $i -lt $script:SelList.Items.Count; $i++) { $script:SelList.SetItemChecked($i, $false) }
    })
    $script:SelDialog.Controls.Add($btnNone)

    $btnSecurity = New-Object WulUi.FlatButton
    $btnSecurity.Text = '只选安全更新'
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

    $btnInstall = New-Object WulUi.FlatButton
    $btnInstall.Text = '安装选中项'
    $btnInstall.Location = New-Object System.Drawing.Point(376, 374)
    $btnInstall.Size = New-Object System.Drawing.Size(120, 34)
    Set-UiButtonStyle -Button $btnInstall -Style 'Primary'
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

    $btnCancel = New-Object WulUi.FlatButton
    $btnCancel.Text = '取消并上锁'
    $btnCancel.Location = New-Object System.Drawing.Point(504, 374)
    $btnCancel.Size = New-Object System.Drawing.Size(100, 34)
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
        if ($script:UiTimer) { $script:UiTimer.Interval = 1000 }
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
            'appcheck' { Show-AppUpdateCheckResult }
            'appinstall' { Show-AppUpdateInstallResult }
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
    if ($script:Busy -or (Test-UiModalActive)) { return }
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
    if ($script:Busy -or (Test-UiModalActive)) { return }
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
    if ($script:Busy -or (Test-UiModalActive)) { return }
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
        'Ctrl+F        筛选最近操作日志',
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
    if ($script:Busy -or (Test-UiModalActive) -or $script:SettingsDialog) { return }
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
    $dlg.BackColor = $script:UiPalette.Background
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

    $startupGroup = New-Object WulUi.CardPanel
    $startupGroup.Title = '启动与后台'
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

    $launcherGroup = New-Object WulUi.CardPanel
    $launcherGroup.Title = '桌面启动器'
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

    $reminderGroup = New-Object WulUi.CardPanel
    $reminderGroup.Title = '每月更新提醒'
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

    Set-UiChildBackground -Container $startupGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $launcherGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $reminderGroup -Color $script:UiPalette.Surface

    $dataBtn = New-Object WulUi.FlatButton
    $dataBtn.Name = 'SettingsDataHistory'
    $dataBtn.Text = '数据与历史...'
    $dataBtn.Location = New-Object System.Drawing.Point(20, 570)
    $dataBtn.Size = New-Object System.Drawing.Size(128, 32)
    $dataBtn.Add_Click({ Show-DataHistoryDialog })
    Set-UiButtonStyle -Button $dataBtn -Style 'Secondary'
    $dlg.Controls.Add($dataBtn)

    $saveBtn = New-Object WulUi.FlatButton
    $saveBtn.Name = 'SettingsSave'
    $saveBtn.Text = '保存'
    $saveBtn.Location = New-Object System.Drawing.Point(446, 570)
    $saveBtn.Size = New-Object System.Drawing.Size(84, 32)
    Set-UiButtonStyle -Button $saveBtn -Style 'Primary'

    $cancelBtn = New-Object WulUi.FlatButton
    $cancelBtn.Name = 'SettingsCancel'
    $cancelBtn.Text = '取消'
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
            if ($savedOk) { $message += [Environment]::NewLine + [Environment]::NewLine + '注意：设置文件已经保存；以上失败项目会在重新保存时重试。取消不会回滚已保存的设置。' }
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
    $dlg.BackColor = $script:UiPalette.Background
    $dlg.Font = Get-UiFont 9.5
    $dlg.Icon = $script:AppIcon

    $info = New-Object System.Windows.Forms.Label
    $info.Text = '数据与历史 — 以下操作会立即生效。'
    $info.Location = New-Object System.Drawing.Point(20, 14)
    $info.AutoSize = $true
    $info.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $dlg.Controls.Add($info)

    $locationGroup = New-Object WulUi.CardPanel
    $locationGroup.Title = '保存位置'
    $locationGroup.Location = New-Object System.Drawing.Point(16, 42)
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
    $pathLabel.ForeColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
    $locationGroup.Controls.Add($pathLabel)

    $openBtn = New-Object WulUi.FlatButton
    $openBtn.Name = 'HistoryOpen'
    $openBtn.Text = '打开'
    $openBtn.Location = New-Object System.Drawing.Point(346, 24)
    $openBtn.Size = New-Object System.Drawing.Size(58, 28)
    Set-UiButtonStyle -Button $openBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $locationGroup.Controls.Add($openBtn)

    $changeBtn = New-Object WulUi.FlatButton
    $changeBtn.Name = 'HistoryChange'
    $changeBtn.Text = '更改...'
    $changeBtn.Location = New-Object System.Drawing.Point(410, 24)
    $changeBtn.Size = New-Object System.Drawing.Size(72, 28)
    Set-UiButtonStyle -Button $changeBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $locationGroup.Controls.Add($changeBtn)

    $resetBtn = New-Object WulUi.FlatButton
    $resetBtn.Name = 'HistoryReset'
    $resetBtn.Text = '恢复默认'
    $resetBtn.Location = New-Object System.Drawing.Point(488, 24)
    $resetBtn.Size = New-Object System.Drawing.Size(86, 28)
    Set-UiButtonStyle -Button $resetBtn -Style 'Secondary' -ParentColor $script:UiPalette.Surface
    $locationGroup.Controls.Add($resetBtn)

    $locationDesc = New-Object System.Windows.Forms.Label
    $locationDesc.Text = '保存位置决定操作日志 update-lock.log 的存放目录；更改或恢复默认时会把现有日志一起移动。'
    $locationDesc.Location = New-Object System.Drawing.Point(16, 82)
    $locationDesc.AutoSize = $true
    $locationDesc.MaximumSize = New-Object System.Drawing.Size(570, 0)
    $locationDesc.ForeColor = [System.Drawing.Color]::FromArgb(107, 114, 128)
    $locationGroup.Controls.Add($locationDesc)

    $historyGroup = New-Object WulUi.CardPanel
    $historyGroup.Title = '已保存的历史'
    $historyGroup.Location = New-Object System.Drawing.Point(16, 174)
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
    $clearBtn.Text = '清除'
    $clearBtn.Location = New-Object System.Drawing.Point(518, 22)
    $clearBtn.Size = New-Object System.Drawing.Size(66, 28)
    Set-UiButtonStyle -Button $clearBtn -Style 'Danger' -ParentColor $script:UiPalette.Surface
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

    Set-UiChildBackground -Container $locationGroup -Color $script:UiPalette.Surface
    Set-UiChildBackground -Container $historyGroup -Color $script:UiPalette.Surface

    $closeBtn = New-Object WulUi.FlatButton
    $closeBtn.Name = 'HistoryClose'
    $closeBtn.Text = '关闭'
    $closeBtn.Location = New-Object System.Drawing.Point(532, 346)
    $closeBtn.Size = New-Object System.Drawing.Size(84, 32)
    Set-UiButtonStyle -Button $closeBtn -Style 'Secondary'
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
    if ($script:Busy -or (Test-UiModalActive)) { return }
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
        $lines += '如需恢复锁定，请点击主窗口的“锁定更新”；如果备份文件缺失或损坏，请先点击“永久解锁”恢复系统默认，再重新锁定。'
    }
    $icon = 'Information'
    if (-not $r.Healthy) { $icon = 'Warning' }
    Show-UiMessage ($lines -join [Environment]::NewLine) 'WinUpdateLock - 锁状态自检' $icon
}

function Invoke-ToggleReminderFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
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
        $notesCaption.Text = '新版本更新内容：'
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
    $urlCaption.Text = '手动更新地址（可以复制，也可点“打开下载地址”）：'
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
    $openButton.Text = '打开下载地址'
    $openButton.Location = New-Object System.Drawing.Point(18, $buttonY)
    $openButton.Size = New-Object System.Drawing.Size(120, 34)
    $openButton.Add_Click({ try { Start-Process $script:UpdateNoticeUrl } catch { } })
    Set-UiButtonStyle -Button $openButton -Style 'Secondary'
    $dlg.Controls.Add($openButton)
    $copyButton = New-Object WulUi.FlatButton
    $copyButton.Text = '复制地址'
    $copyButton.Location = New-Object System.Drawing.Point(146, $buttonY)
    $copyButton.Size = New-Object System.Drawing.Size(100, 34)
    $copyButton.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText($script:UpdateNoticeUrl) } catch { } })
    Set-UiButtonStyle -Button $copyButton -Style 'Secondary'
    $dlg.Controls.Add($copyButton)
    if ($OfferUpdate) {
        $updateButton = New-Object WulUi.FlatButton
        $updateButton.Text = '自动更新'
        $updateButton.Location = New-Object System.Drawing.Point(330, $buttonY)
        $updateButton.Size = New-Object System.Drawing.Size(110, 34)
        Set-UiButtonStyle -Button $updateButton -Style 'Primary'
        $updateButton.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $updateButton.Add_Click({ $script:UpdateNoticeResult = 'update'; $script:UpdateNoticeDialog.Close() })
        $dlg.Controls.Add($updateButton)
        $cancelButton = New-Object WulUi.FlatButton
        $cancelButton.Text = '暂不更新'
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
        $closeButton.Text = '关闭'
        $closeButton.Location = New-Object System.Drawing.Point(462, $buttonY)
        $closeButton.Size = New-Object System.Drawing.Size(100, 34)
        Set-UiButtonStyle -Button $closeButton -Style 'Secondary'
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

function Read-UiJobJson {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Start-AppUpdateInstallJob {
    if ($script:Busy -or (Test-UiModalActive)) {
        Show-UiMessage '当前有另一个操作或对话框正在进行，请稍后再试。' 'WinUpdateLock' 'Warning'
        return
    }
    Initialize-AppData
    Remove-Item -LiteralPath $script:AppUpdateInstallFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'appinstall' -BusyText '正在下载并安装 WinUpdateLock 软件更新...' -Arguments @($script:CorePath, $script:JobStatusFile, $script:AppUpdateInstallFile) -JobScript {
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
            if (-not $err) { $err = '写入软件更新结果失败: ' + $_.Exception.Message }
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
        if (-not $errText) { $errText = '未收到软件更新检查结果。' }
        Send-UpdateBalloon ('自动检查软件更新失败。手动下载地址: ' + $script:AppRepositoryUrl)
        [void](Show-AppUpdateNotice -TitleText 'WinUpdateLock 无法检查软件更新' -MessageText ('自动检查软件更新失败：' + $errText + [Environment]::NewLine + [Environment]::NewLine + '你可以打开下面的 GitHub 地址查看并手动下载新版本；是否更新由你决定。') -Url $script:AppRepositoryUrl)
        return
    }
    if (-not $info.UpdateAvailable) {
        Show-UiMessage ('当前已是最新版本 v' + $info.CurrentVersion + '。') 'WinUpdateLock' 'Information'
        return
    }
    $msg = '发现 WinUpdateLock 新版本 v' + $info.LatestVersion + '（当前 v' + $info.CurrentVersion + '）。' + [Environment]::NewLine + [Environment]::NewLine + '你可以点“自动更新”下载并安装，也可以打开下面的 GitHub 地址手动下载；是否更新由你决定。' + [Environment]::NewLine + '自动更新会备份旧程序文件，Windows 更新锁定状态不受影响。'
    $notesText = [string]$info.Notes
    if ([string]::IsNullOrWhiteSpace($notesText)) {
        $notesText = '未能读取该版本的更新说明。'
        if (-not [string]::IsNullOrWhiteSpace([string]$info.NotesError)) { $notesText += ' ' + [string]$info.NotesError }
        $notesText += [Environment]::NewLine + '可以打开下面的下载地址查看完整更新说明。'
    }
    $url = [string]$info.RepositoryUrl
    if (-not $url) { $url = $script:AppRepositoryUrl }
    $choice = Show-AppUpdateNotice -TitleText ('WinUpdateLock 新版本 v' + $info.LatestVersion) -MessageText $msg -Url $url -OfferUpdate -Notes $notesText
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
        if (-not $errText) { $errText = '未收到软件更新结果。' }
        Send-UpdateBalloon ('自动更新失败。手动下载地址: ' + $script:AppRepositoryUrl)
        [void](Show-AppUpdateNotice -TitleText 'WinUpdateLock 自动更新失败' -MessageText ('自动更新失败：' + $errText + [Environment]::NewLine + [Environment]::NewLine + '你可以打开下面的地址手动更新；是否更新由你决定。') -Url $script:AppRepositoryUrl)
        return
    }
    if ($res.Installed) {
        Show-UiMessage ('WinUpdateLock 已更新到 v' + $res.NewVersion + '。' + [Environment]::NewLine + '请退出并重新打开程序以使用新版本。' + [Environment]::NewLine + '旧程序文件已备份到: ' + $res.BackupDir) 'WinUpdateLock' 'Information'
    } else {
        Show-UiMessage ([string]$res.Message) 'WinUpdateLock' 'Information'
    }
}

function Invoke-CheckAppUpdateFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
    if (Test-UpdateModeActive) {
        Show-UiMessage '请先完成当前 Windows 更新流程，再检查软件更新。' 'WinUpdateLock' 'Warning'
        return
    }
    Initialize-AppData
    Remove-Item -LiteralPath $script:AppUpdateCheckFile -Force -ErrorAction SilentlyContinue
    Start-UiJob -Kind 'appcheck' -BusyText '正在检查软件更新...' -Arguments @($script:CorePath, $script:JobStatusFile, $script:AppUpdateCheckFile) -JobScript {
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
            if (-not $err) { $err = '写入软件更新检查结果失败: ' + $_.Exception.Message }
        }
        [ordered]@{ Ok = $resultOk; Error = $err } | ConvertTo-Json | Set-Content -LiteralPath $statusFile -Encoding UTF8
    }
}

function Invoke-UninstallFromUi {
    if ($script:Busy -or (Test-UiModalActive)) { return }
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
$script:Form.ClientSize = New-Object System.Drawing.Size(760, 632)
$script:Form.StartPosition = 'CenterScreen'
$script:Form.FormBorderStyle = 'FixedSingle'
$script:Form.MaximizeBox = $false
$script:Form.BackColor = $script:UiPalette.Background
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
    $headerIcon = New-Object System.Drawing.Icon($script:IconPath, 64, 64)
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
$subtitle.Text = 'Windows 更新只在你点击的时候发生'
$subtitle.Location = New-Object System.Drawing.Point(86, 52)
$subtitle.AutoSize = $true
$subtitle.BackColor = $script:UiPalette.Header
$subtitle.ForeColor = $script:UiPalette.HeaderMuted
$headerPanel.Controls.Add($subtitle)

$settingsButton = New-Object WulUi.FlatButton
$settingsButton.Text = '设置...'
$settingsButton.Location = New-Object System.Drawing.Point(524, 30)
$settingsButton.Size = New-Object System.Drawing.Size(72, 32)
$settingsButton.Font = Get-UiFont 9
$settingsButton.TabIndex = 4
$settingsButton.Add_Click({ Open-SettingsDialog })
Set-UiButtonStyle -Button $settingsButton -Style 'HeaderGhost' -ParentColor $script:UiPalette.Header
$headerPanel.Controls.Add($settingsButton)

$moreButton = New-Object WulUi.FlatButton
$moreButton.Text = '更多...'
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
$githubButton.Add_Click({ try { Start-Process 'https://github.com/xiyan1314/win-update-lock' } catch { } })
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
$stateCaption.Text = '当前状态'
$stateCaption.Location = New-Object System.Drawing.Point(24, 16)
$stateCaption.AutoSize = $true
$stateCaption.BackColor = $script:UiPalette.Surface
$stateCaption.ForeColor = $script:UiPalette.Muted
$statusCard.Controls.Add($stateCaption)

$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Text = '正在读取...'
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
$script:OverviewSummaryLabel.Text = '正在读取保护详情...'
$statusCard.Controls.Add($script:OverviewSummaryLabel)

$script:UpdateButton = New-Object WulUi.FlatButton
$script:UpdateButton.Text = '我要更新...'
$script:UpdateButton.Location = New-Object System.Drawing.Point(20, 280)
$script:UpdateButton.Size = New-Object System.Drawing.Size(192, 44)
$script:UpdateButton.Font = Get-UiFont 10 -Bold
$script:UpdateButton.Add_Click({ Start-UpdateQuery })
Set-UiButtonStyle -Button $script:UpdateButton -Style 'Primary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:UpdateButton)

$script:LockButton = New-Object WulUi.FlatButton
$script:LockButton.Text = '锁定更新'
$script:LockButton.Location = New-Object System.Drawing.Point(224, 280)
$script:LockButton.Size = New-Object System.Drawing.Size(124, 44)
$script:LockButton.Font = Get-UiFont 9.5
$script:LockButton.Add_Click({ Invoke-LockFromUi })
Set-UiButtonStyle -Button $script:LockButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:LockButton)

$script:UnlockButton = New-Object WulUi.FlatButton
$script:UnlockButton.Text = '永久解锁'
$script:UnlockButton.Location = New-Object System.Drawing.Point(360, 280)
$script:UnlockButton.Size = New-Object System.Drawing.Size(124, 44)
$script:UnlockButton.Font = Get-UiFont 9.5
$script:UnlockButton.Add_Click({ Invoke-UnlockFromUi })
Set-UiButtonStyle -Button $script:UnlockButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:UnlockButton)

$script:RefreshButton = New-Object WulUi.FlatButton
$script:RefreshButton.Text = '刷新状态'
$script:RefreshButton.Location = New-Object System.Drawing.Point(600, 280)
$script:RefreshButton.Size = New-Object System.Drawing.Size(120, 44)
$script:RefreshButton.Font = Get-UiFont 9.5
$script:RefreshButton.Add_Click({ Update-UiState })
Set-UiButtonStyle -Button $script:RefreshButton -Style 'Secondary' -ParentColor $script:UiPalette.Background
$script:Form.Controls.Add($script:RefreshButton)

$script:BusyLabel = New-Object System.Windows.Forms.Label
$script:BusyLabel.Location = New-Object System.Drawing.Point(20, 332)
$script:BusyLabel.Size = New-Object System.Drawing.Size(600, 20)
$script:BusyLabel.Font = Get-UiFont 9
$script:BusyLabel.ForeColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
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
$logTitle.Text = '最近操作'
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
$script:LogSearchBox.AccessibleName = '筛选日志'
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
$footer.Text = 'v' + $script:Version + '   F1 快捷键   日志: ' + $script:LogFile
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
$script:ExitButton.Text = '退出'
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
    $script:UiToolTip.SetToolTip($settingsButton, '设置（F8）')
    $script:UiToolTip.SetToolTip($moreButton, '更多操作')
    $script:UiToolTip.SetToolTip($githubButton, '打开 GitHub 仓库')
    $script:UiToolTip.SetToolTip($script:UpdateButton, '选择并安装 Windows 更新，完成后会自动重新上锁')
    $script:UiToolTip.SetToolTip($script:LockButton, '立即恢复锁定（Ctrl+L）')
    $script:UiToolTip.SetToolTip($script:UnlockButton, '永久解除更新锁定（Ctrl+U）；之后需要手动重新锁定')
    $script:UiToolTip.SetToolTip($script:RefreshButton, '刷新状态（F5）')
    $script:UiToolTip.SetToolTip($script:LogSearchBox, '筛选日志内容（Ctrl+F）')
    $script:UiToolTip.SetToolTip($script:LogBox, '显示最近 25 条日志；输入筛选词后会在最近 500 条中查找')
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
$script:UiTimer.Interval = 1000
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
$exitItem.Add_Click({
    if ($script:Busy -or (Test-UiModalActive)) { return }
    $script:ExitRequested = $true; $script:Form.Close()
})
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

$script:Form.Add_Shown({
    try { [WulUi.Native]::UseDarkTitleBar($script:Form) } catch { }
    if ($script:LogSearchBox) { try { [WulUi.Native]::SetCueBanner($script:LogSearchBox, '筛选日志 (Ctrl+F)') } catch { } }
    Update-UiState
    if ($script:UiTimer) { $script:UiTimer.Start() }
})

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

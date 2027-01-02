<#
    WinUpdateLock shared core (dot-sourced by UpdateLock.ps1 and UpdateLock.GUI.ps1).
    All functions and script-scope settings live here.
#>

# Harden module discovery before any Windows PowerShell module can auto-load.
# A same-user medium-integrity process can write to the per-user module folder;
# elevated deployment/migration cmdlets must load only from trusted system paths.
try {
    $wulSystemDirectory = [Environment]::SystemDirectory
    $wulTrustedModulePaths = @([IO.Path]::Combine($wulSystemDirectory, 'WindowsPowerShell\v1.0\Modules'))
    $wulTrustedProgramFiles = [Environment]::GetFolderPath('ProgramFiles')
    if ($wulTrustedProgramFiles) {
        $wulCommonModules = [IO.Path]::Combine($wulTrustedProgramFiles, 'WindowsPowerShell\Modules')
        if ([IO.Directory]::Exists($wulCommonModules)) { $wulTrustedModulePaths += $wulCommonModules }
    }
    $env:PSModulePath = ($wulTrustedModulePaths -join ';')
} catch { }

$ErrorActionPreference = 'Continue'
try {
    [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $OutputEncoding = [Console]::OutputEncoding
    $Host.UI.RawUI.WindowTitle = 'WinUpdateLock'
} catch { }

$script:Version = '0.12.3'
$script:PowerShellExePath = [IO.Path]::Combine([Environment]::SystemDirectory, 'WindowsPowerShell\v1.0\powershell.exe')
if (-not [IO.File]::Exists($script:PowerShellExePath)) { $script:PowerShellExePath = [IO.Path]::Combine($PSHOME, 'powershell.exe') }
$script:AppRoot = $PSScriptRoot
. (Join-Path $script:AppRoot 'UpdateLock.Localization.ps1')
$defaultDataDir = [IO.Path]::GetFullPath((Join-Path $env:ProgramData 'WinUpdateLock'))
if ($defaultDataDir.Length -gt 3) { $defaultDataDir = $defaultDataDir.TrimEnd('\') }
$script:DefaultDataDir = $defaultDataDir
$script:DataDirPointerFile = Join-Path $script:DefaultDataDir 'data-dir.json'
$script:DataDir = $script:DefaultDataDir
$script:DataDirIsCustom = $false
$script:DataDirResolutionWarning = ''
$script:DataDirAclHardenedFor = ''
$script:DataDirOwnerTrustedAtLoad = $true
$script:DataDirResolutionWarningCode = ''
$script:DataDirResolutionWarningDetail = ''
$script:DefaultDataDirAclHardenedFor = ''
$script:IsElevatedProcess = $false
try {
    $elevationIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $elevationPrincipal = New-Object Security.Principal.WindowsPrincipal($elevationIdentity)
    $script:IsElevatedProcess = $elevationPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }

function Test-AppTrustedPathOwner {
    param([string]$Path)
    if (-not $Path) { return $false }
    try {
        $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
        $ownerSid = ''
        try { $ownerSid = $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value } catch { $ownerSid = '' }
        if (-not $ownerSid) { return $false }
        if ($ownerSid -eq 'S-1-5-18' -or $ownerSid -eq 'S-1-5-32-544') { return $true }
        # UAC elevation only changes the integrity level, not the user SID. A medium-integrity
        # process running under the same admin account can create user-owned files in writable
        # locations; elevated data operations must only trust Administrators/SYSTEM-owned data.
        if ($script:IsElevatedProcess) { return $false }
        $currentSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        return ($ownerSid -eq $currentSid)
    } catch { return $false }
}

function Test-AppPathHasReparsePoint {
    param([string]$Path)
    if (-not $Path) { return $true }
    $current = $Path
    while ($current) {
        $item = $null
        try { $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop } catch { $item = $null }
        if ($item -and (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) { return $true }
        $parent = Split-Path -Path $current -Parent
        if (-not $parent -or $parent.Equals($current, [System.StringComparison]::OrdinalIgnoreCase)) { break }
        $current = $parent
    }
    return $false
}

function Remove-UpdateUnsafeDataFile {
    param([string]$Path)
    if (-not $Path) { return }
    $item = $null
    try { $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop } catch { return }
    if (-not $item -or $item.PSIsContainer) { return }
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction Stop
        return
    }
    $trusted = $false
    try { $trusted = Test-AppTrustedPathOwner -Path $Path } catch { $trusted = $false }
    if (-not $trusted) { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop }
}

function Resolve-UpdatePhysicalPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    $full = $null
    try { $full = [IO.Path]::GetFullPath($Path) } catch { return '' }
    $trimmed = $full
    if ($trimmed.Length -gt 3) { $trimmed = $trimmed.TrimEnd('\') }
    $suffixParts = New-Object 'System.Collections.Generic.List[string]'
    $probe = $trimmed
    while ($probe -and -not (Test-Path -LiteralPath $probe)) {
        $probeRoot = [IO.Path]::GetPathRoot($probe)
        if (-not $probeRoot -or $probe.Equals($probeRoot, [System.StringComparison]::OrdinalIgnoreCase)) { break }
        $leaf = Split-Path -Leaf $probe
        $parent = Split-Path -Parent $probe
        if (-not $leaf -or -not $parent -or $parent -eq $probe) { break }
        $suffixParts.Insert(0, $leaf)
        $probe = $parent
    }
    if (-not $probe -or -not (Test-Path -LiteralPath $probe)) { return $trimmed }
    if (-not ('WulPathNative' -as [type])) {
        $nativeSource = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class WulPathNative
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(string lpFileName, uint dwDesiredAccess, uint dwShareMode, IntPtr lpSecurityAttributes, uint dwCreationDisposition, uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFinalPathNameByHandleW(SafeFileHandle hFile, StringBuilder lpszFilePath, uint cchFilePath, uint dwFlags);

    public static string GetFinalPath(string path)
    {
        using (SafeFileHandle handle = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero))
        {
            if (handle == null || handle.IsInvalid) { return null; }
            StringBuilder builder = new StringBuilder(32768);
            uint length = GetFinalPathNameByHandleW(handle, builder, (uint)builder.Capacity, 0);
            if (length == 0) { return null; }
            return builder.ToString();
        }
    }
}
'@
        try { Add-Type -TypeDefinition $nativeSource -ErrorAction Stop } catch { return $trimmed }
    }
    $final = $null
    try { $final = [WulPathNative]::GetFinalPath($probe) } catch { $final = $null }
    if (-not $final) { return $trimmed }
    if ($final.StartsWith('\\?\UNC\')) { $final = '\\' + $final.Substring(8) }
    elseif ($final.StartsWith('\\?\')) { $final = $final.Substring(4) }
    if ($suffixParts.Count -gt 0) {
        $base = $final
        if ($base.Length -gt 3) { $base = $base.TrimEnd('\') }
        return ($base.TrimEnd('\') + '\' + ($suffixParts -join '\'))
    }
    return $final
}

function Test-AppDataPointerPathAllowed {
    param([string]$Path, [switch]$SkipOwnerCheck)
    if (-not $Path) { return $false }
    if ($Path -notmatch '^[A-Za-z]:[\\/]') { return $false }
    try { $full = [IO.Path]::GetFullPath($Path) } catch { return $false }
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    if ($full.Length -gt 200) { return $false }
    $root = [IO.Path]::GetPathRoot($full)
    if (-not $root -or $root.Equals($full, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    if (Test-AppPathHasReparsePoint -Path $full) { return $false }

    # Reject targets that are or contain protected roots, or that live inside system/program/
    # app/default-data roots and shared system known folders (Common Start Menu, Templates,
    # Public Documents, etc.). Dedicated subfolders directly under ProgramData, Users or Public
    # remain eligible if they pass owner/reparse/containment checks.
    $knownFolderPaths = New-Object System.Collections.Generic.List[string]
    foreach ($folderName in [Enum]::GetNames([Environment+SpecialFolder])) {
        try {
            $folderPath = [Environment]::GetFolderPath($folderName)
            if ($folderPath) { $knownFolderPaths.Add([string]$folderPath) }
        } catch { }
    }
    $commonForbidden = New-Object System.Collections.Generic.List[string]
    foreach ($folderName in @(
        'CommonStartMenu', 'CommonPrograms', 'CommonStartup', 'CommonDesktopDirectory',
        'CommonTemplates', 'CommonDocuments', 'CommonMusic', 'CommonPictures', 'CommonVideos',
        'CommonAdminTools', 'CommonOemLinks'
    )) {
        try {
            $folderPath = [Environment]::GetFolderPath($folderName)
            if ($folderPath) { $commonForbidden.Add([string]$folderPath) }
        } catch { }
    }
    # GetFolderPath for ProgramData-based common folders follows an overridden ProgramData
    # environment variable. Construct the real shared paths from CommonApplicationData so the
    # loader, migration and uninstall use the same protection even in isolated test processes.
    $commonDataRoot = ''
    try { $commonDataRoot = [Environment]::GetFolderPath('CommonApplicationData') } catch { }
    if (-not $commonDataRoot) { $commonDataRoot = $env:ALLUSERSPROFILE }
    if ($commonDataRoot) {
        foreach ($relativePath in @(
            'Microsoft\Windows\Start Menu',
            'Microsoft\Windows\Start Menu\Programs',
            'Microsoft\Windows\Start Menu\Programs\Startup',
            'Microsoft\Windows\Start Menu\Programs\Administrative Tools',
            'Microsoft\Windows\Templates',
            'OEM Links'
        )) {
            $commonForbidden.Add((Join-Path $commonDataRoot $relativePath))
        }
        $knownFolderPaths.Add([string]$commonDataRoot)
    }
    $defaultUserRoot = ''
    try {
        $userProfileRoot = [Environment]::GetFolderPath('UserProfile')
        if ($userProfileRoot) {
            $usersRoot = Split-Path -Path $userProfileRoot -Parent
            if ($usersRoot) { $defaultUserRoot = Join-Path $usersRoot 'Default' }
        }
    } catch { }
    $trustedWindowsRoot = ''
    $trustedProgramFiles = ''
    $trustedProgramFilesX86 = ''
    try { $trustedWindowsRoot = Split-Path -Parent ([Environment]::SystemDirectory) } catch { }
    try { $trustedProgramFiles = [Environment]::GetFolderPath('ProgramFiles') } catch { }
    try { $trustedProgramFilesX86 = [Environment]::GetFolderPath('ProgramFilesX86') } catch { }
    $descendantForbidden = @(
        $trustedWindowsRoot,
        $trustedProgramFiles,
        $trustedProgramFilesX86,
        $script:AppRoot,
        $script:DefaultDataDir,
        $defaultUserRoot
    ) + $commonForbidden.ToArray()
    $protectedRoots = @(
        $env:ProgramData,
        $env:ALLUSERSPROFILE,
        $env:USERPROFILE,
        $env:PUBLIC,
        $env:LOCALAPPDATA,
        $env:APPDATA,
        $defaultUserRoot
    ) + $knownFolderPaths.ToArray()
    $normalizeRoot = {
        param([string]$RootPath)
        if (-not $RootPath) { return '' }
        try { $rootFull = [IO.Path]::GetFullPath($RootPath) } catch { return '' }
        if ($rootFull.Length -gt 3) { $rootFull = $rootFull.TrimEnd('\') }
        return $rootFull
    }
    $forbiddenNormalized = New-Object 'System.Collections.Generic.List[string]'
    foreach ($itemPath in $descendantForbidden) {
        $normalizedRoot = & $normalizeRoot $itemPath
        if ($normalizedRoot -and -not $forbiddenNormalized.Contains($normalizedRoot)) { $forbiddenNormalized.Add($normalizedRoot) }
    }
    $protectedNormalized = New-Object 'System.Collections.Generic.List[string]'
    foreach ($itemPath in @($descendantForbidden + $protectedRoots)) {
        $normalizedRoot = & $normalizeRoot $itemPath
        if ($normalizedRoot -and -not $protectedNormalized.Contains($normalizedRoot)) { $protectedNormalized.Add($normalizedRoot) }
    }

    # Compare the lexical path and its final physical path. This catches short names, drive
    # aliases and reparse-based redirection while preserving the strict local-fixed-drive rule.
    $physical = $full
    try { $resolvedPhysical = Resolve-UpdatePhysicalPath -Path $full; if ($resolvedPhysical) { $physical = $resolvedPhysical } } catch { }
    if ($physical.Length -gt 3) { $physical = $physical.TrimEnd('\') }
    if ($physical.Length -gt 200) { return $false }
    $candidates = @($full)
    if (-not $physical.Equals($full, [System.StringComparison]::OrdinalIgnoreCase)) { $candidates += $physical }
    foreach ($candidate in $candidates) {
        $candidateRoot = [IO.Path]::GetPathRoot($candidate)
        if (-not $candidateRoot -or $candidateRoot.Equals($candidate, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
        try {
            $drive = New-Object System.IO.DriveInfo($candidateRoot)
            if ($drive.DriveType -ne [System.IO.DriveType]::Fixed) { return $false }
            if (@('NTFS', 'ReFS') -notcontains $drive.DriveFormat) { return $false }
        } catch { return $false }
        foreach ($forbiddenPath in $forbiddenNormalized) {
            if ($candidate.Equals($forbiddenPath, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
            if ($candidate.StartsWith(($forbiddenPath + [IO.Path]::DirectorySeparatorChar), [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
        }
        foreach ($protectedPath in $protectedNormalized) {
            if ($candidate.Equals($protectedPath, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
            if ($protectedPath.StartsWith(($candidate + [IO.Path]::DirectorySeparatorChar), [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
        }
    }
    if (Test-Path -LiteralPath $full) {
        try {
            $item = Get-Item -LiteralPath $full -Force -ErrorAction Stop
            if (-not $item.PSIsContainer) { return $false }
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
            if (-not $SkipOwnerCheck -and -not (Test-AppTrustedPathOwner -Path $full)) { return $false }
        } catch { return $false }
    }
    return $true
}

function Resolve-DataDirResolutionWarningText {
    $code = [string]$script:DataDirResolutionWarningCode
    $detail = [string]$script:DataDirResolutionWarningDetail
    switch ($code) {
        'default-owner' { return (T '默认数据目录的所有者不可信，已停止使用。') }
        'pointer-reparse' { return (T 'data-dir.json 是符号链接或目录联接，已忽略') }
        'pointer-owner' { return (T 'data-dir.json 的所有者不可信，已忽略') }
        'missing-datadir' { return (T 'data-dir.json 缺少 DataDir') }
        'unc' { return (T 'data-dir.json 的 DataDir 是 UNC/网络路径，已忽略') }
        'not-absolute' { return (T 'data-dir.json 的 DataDir 不是绝对路径，已忽略') }
        'unsafe' { return (T 'data-dir.json 的 DataDir 指向不安全的目录，已忽略') }
        'custom-unavailable' { return ((T '自定义数据目录不可用: ') + $detail) }
        'read-failed' { return ((T '读取 data-dir.json 失败: ') + $detail) }
        default { return '' }
    }
}

if (Test-Path -LiteralPath $script:DefaultDataDir -PathType Container) {
    try { $script:DataDirOwnerTrustedAtLoad = Test-AppTrustedPathOwner -Path $script:DefaultDataDir } catch { $script:DataDirOwnerTrustedAtLoad = $false }
    if (-not $script:DataDirOwnerTrustedAtLoad) {
        $script:DataDirResolutionWarningCode = 'default-owner'
        $script:DataDirResolutionWarning = (T '默认数据目录的所有者不可信，已停止使用。')
    }
}
if ($script:DataDirOwnerTrustedAtLoad -and (Test-Path -LiteralPath $script:DataDirPointerFile -PathType Leaf)) {
    try {
        $pointerItem = Get-Item -LiteralPath $script:DataDirPointerFile -Force -ErrorAction Stop
        if (($pointerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            $script:DataDirResolutionWarningCode = 'pointer-reparse'
            $script:DataDirResolutionWarning = (T 'data-dir.json 是符号链接或目录联接，已忽略')
        } elseif (-not (Test-AppTrustedPathOwner -Path $script:DataDirPointerFile)) {
            $script:DataDirResolutionWarningCode = 'pointer-owner'
            $script:DataDirResolutionWarning = (T 'data-dir.json 的所有者不可信，已忽略')
        } else {
            $pointerRaw = Get-Content -LiteralPath $script:DataDirPointerFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $pointerDir = ''
            if ($pointerRaw -and $pointerRaw.PSObject.Properties['DataDir']) { $pointerDir = ([string]$pointerRaw.DataDir).Trim() }
            if (-not $pointerDir) {
                $script:DataDirResolutionWarningCode = 'missing-datadir'
                $script:DataDirResolutionWarning = (T 'data-dir.json 缺少 DataDir')
            } elseif ($pointerDir -match '^[\\/]{2}') {
                $script:DataDirResolutionWarningCode = 'unc'
                $script:DataDirResolutionWarning = (T 'data-dir.json 的 DataDir 是 UNC/网络路径，已忽略')
            } elseif ($pointerDir -notmatch '^[A-Za-z]:[\\/]') {
                $script:DataDirResolutionWarningCode = 'not-absolute'
                $script:DataDirResolutionWarning = (T 'data-dir.json 的 DataDir 不是绝对路径，已忽略')
            } else {
                $pointerFull = [IO.Path]::GetFullPath($pointerDir)
                if ($pointerFull.Length -gt 3) { $pointerFull = $pointerFull.TrimEnd('\') }
                if (-not $pointerFull.Equals($script:DefaultDataDir, [System.StringComparison]::OrdinalIgnoreCase)) {
                    if (-not (Test-AppDataPointerPathAllowed -Path $pointerFull)) {
                        $script:DataDirResolutionWarningCode = 'unsafe'
                        $script:DataDirResolutionWarning = (T 'data-dir.json 的 DataDir 指向不安全的目录，已忽略')
                    } else {
                        $script:DataDir = $pointerFull
                        $script:DataDirIsCustom = $true
                        if (-not (Test-Path -LiteralPath $pointerFull -PathType Container)) {
                            $script:DataDirResolutionWarningCode = 'custom-unavailable'
                            $script:DataDirResolutionWarningDetail = $pointerFull
                            $script:DataDirResolutionWarning = (T '自定义数据目录不可用: ') + $pointerFull
                        }
                    }
                }
            }
        }
    } catch {
        $script:DataDirResolutionWarningCode = 'read-failed'
        $script:DataDirResolutionWarningDetail = [string]$_.Exception.Message
        $script:DataDirResolutionWarning = (T '读取 data-dir.json 失败: ') + $_.Exception.Message
    }
}
$script:BackupFile = Join-Path $script:DataDir 'backup.json'
$script:LogDir = $script:DataDir
$script:LogFile = Join-Path $script:DataDir 'update-lock.log'
$script:AppRoot = $PSScriptRoot
$script:AppRepositorySlug = 'xiyan1314/win-update-lock'
$script:AppRepositoryUrl = 'https://github.com/xiyan1314/win-update-lock/releases'
$script:UpdateManifestAssetName = 'update-manifest.json'
$script:UpdateManifestSignatureAssetName = 'update-manifest.json.sig'
# Ed25519 update-manifest verification keys. Only these embedded keys are trusted;
# the client never accepts a public key from the network. Key ids are matched exactly.
$script:UpdateSigningPublicKeys = [ordered]@{
    'primary-2027' = 'e799235994832986747b12f9a578d739c069480f8b3d7d58a5171022928ff38c'
    'backup-2027' = '8652668ac26dda8e149234f6b49dd95b28d0ac50037e8b412bb2824c5a8413c4'
}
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
$script:DiscoveryFile = Join-Path $script:DataDir 'discovery.json'
$script:DiscoveryCache = $null
$script:DiscoveryCacheStamp = $null
$script:DiscoveryCacheLoaded = $false
$script:UpdateTaskDiscoveryPattern = '(?i)(usoclient|wuauclt|waasmedic|updateorchestrator|windowsupdate|mousocoreworker)'
$script:AllowedThemeNames = @('system', 'light', 'dark')
$script:UpdateServiceDllDiscoveryPattern = '(?i)^(wuaueng|wuauserv|usosvc|waasmedicsvc|waasmedicimpl)\.dll$'
$script:OperationLockName = 'Global\WinUpdateLock-Operation-v1'
$script:OperationLockWaitMs = 1500
$script:OperationLockHeld = 0
$script:OperationLockKind = ''
$script:OperationLockMutex = $null
$script:SettingsLockName = 'Global\WinUpdateLock-Settings-v1'
$script:SettingsLockHeld = 0
$script:SettingsLockMutex = $null
$script:BaselineTaskSnapshotComplete = $false
$script:LastTaskSnapshotComplete = $false

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Initialize-AppData {
    if (-not (Test-Path -LiteralPath $script:DataDir -PathType Container)) {
        if ($script:DataDirIsCustom) {
            throw ((T '自定义数据目录不存在或不可访问: ') + $script:DataDir + (T '。请恢复该磁盘/目录，或删除 ') + $script:DataDirPointerFile + (T ' 后恢复默认数据目录。'))
        }
        New-Item -ItemType Directory -Force -Path $script:DataDir | Out-Null
    }
    if (Test-IsAdministrator) {
        if (-not (Test-AppTrustedPathOwner -Path $script:DataDir)) {
            throw ((T '程序数据目录所有者不可信，已停止使用: ') + $script:DataDir)
        }
        if ($script:DataDirAclHardenedFor -ne $script:DataDir) {
            try { Protect-UpdateDataDirectoryTree -Path $script:DataDir }
            catch { throw ((T '无法应用程序数据目录安全 ACL: ') + $_.Exception.Message) }
            $script:DataDirAclHardenedFor = $script:DataDir
        }
        # A custom data directory is selected through the pointer in the default directory.
        # Tighten the default pointer directory too, otherwise a medium-integrity process
        # could replace the pointer while the custom directory itself remains protected.
        $defaultPathNormalized = Normalize-AppDirectoryPath -Path $script:DefaultDataDir
        if ($defaultPathNormalized -and -not $defaultPathNormalized.Equals($script:DataDir, [System.StringComparison]::OrdinalIgnoreCase)) {
            if (Test-Path -LiteralPath $defaultPathNormalized -PathType Container) {
                if (-not (Test-AppTrustedPathOwner -Path $defaultPathNormalized)) {
                    throw ((T '程序数据目录所有者不可信，已停止使用: ') + $defaultPathNormalized)
                }
                if ($script:DefaultDataDirAclHardenedFor -ne $defaultPathNormalized) {
                    try { Protect-UpdateDataDirectoryTree -Path $defaultPathNormalized }
                    catch { throw ((T '无法应用程序数据目录安全 ACL: ') + $_.Exception.Message) }
                    $script:DefaultDataDirAclHardenedFor = $defaultPathNormalized
                }
            }
        } elseif ($defaultPathNormalized -and $script:DataDirAclHardenedFor -eq $script:DataDir) {
            $script:DefaultDataDirAclHardenedFor = $defaultPathNormalized
        }
    }
}

function Get-UpdateSessionRuntimeDir {
    param([string]$DataDir = $script:DataDir)
    $normalized = Normalize-AppDirectoryPath -Path $DataDir
    $sessionId = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $sid = [string]$identity.User.Value
    if (-not $sid) { $sid = [string]$identity.Name }
    $safeSid = $sid -replace '[^A-Za-z0-9._-]', '_'
    return (Join-Path (Join-Path $normalized 'runtime') ('session-' + $sessionId + '-' + $safeSid))
}

function Enter-UpdateOperationLock {
    param([string]$Kind = 'operation', [int]$WaitMs = 1500)
    if ($script:OperationLockHeld -gt 0) {
        $script:OperationLockHeld++
        return $true
    }
    try {
        $mutex = New-Object System.Threading.Mutex($false, $script:OperationLockName)
    } catch {
        throw ((T '无法访问全机操作锁: ') + $_.Exception.Message)
    }
    $acquired = $false
    try {
        try {
            $acquired = $mutex.WaitOne([Math]::Max(0, [int]$WaitMs))
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
    } catch {
        try { $mutex.Dispose() } catch { }
        throw
    }
    if (-not $acquired) {
        try { $mutex.Dispose() } catch { }
        return $false
    }
    $script:OperationLockMutex = $mutex
    $script:OperationLockHeld = 1
    $script:OperationLockKind = $Kind
    return $true
}

function Exit-UpdateOperationLock {
    if ($script:OperationLockHeld -le 0) { return }
    $script:OperationLockHeld--
    if ($script:OperationLockHeld -gt 0) { return }
    $mutex = $script:OperationLockMutex
    $script:OperationLockMutex = $null
    $script:OperationLockKind = ''
    if ($mutex) {
        try { $mutex.ReleaseMutex() } catch { }
        try { $mutex.Dispose() } catch { }
    }
}

function Enter-UpdateSettingsLock {
    param([int]$WaitMs = 5000)
    if ($script:SettingsLockHeld -gt 0) {
        $script:SettingsLockHeld++
        return $true
    }
    try {
        $mutex = New-Object System.Threading.Mutex($false, $script:SettingsLockName)
    } catch {
        throw ((T '无法访问全机设置锁: ') + $_.Exception.Message)
    }
    $acquired = $false
    try {
        try {
            $acquired = $mutex.WaitOne([Math]::Max(0, [int]$WaitMs))
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        }
    } catch {
        try { $mutex.Dispose() } catch { }
        throw
    }
    if (-not $acquired) {
        try { $mutex.Dispose() } catch { }
        return $false
    }
    $script:SettingsLockMutex = $mutex
    $script:SettingsLockHeld = 1
    return $true
}

function Exit-UpdateSettingsLock {
    if ($script:SettingsLockHeld -le 0) { return }
    $script:SettingsLockHeld--
    if ($script:SettingsLockHeld -gt 0) { return }
    $mutex = $script:SettingsLockMutex
    $script:SettingsLockMutex = $null
    if ($mutex) {
        try { $mutex.ReleaseMutex() } catch { }
        try { $mutex.Dispose() } catch { }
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

function Get-ServiceDefaultStartNumber {
    param([string]$Name)
    if ($Name -and $script:DefaultServiceStarts.ContainsKey($Name)) { return [int]$script:DefaultServiceStarts[$Name] }
    return 3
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
                    Write-AppLog ((T '设置服务 ') + $Name + (T ' 启动类型失败（可能是受保护服务）: ') + $_.Exception.Message) 'WARN'
                }
            }
        }
    }
    try {
        Set-ItemProperty -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name) -Name Start -Value $Start -ErrorAction Stop
    } catch {
        Write-AppLog ((T '写入服务 ') + $Name + (T ' 的注册表 Start 失败: ') + $_.Exception.Message) 'WARN'
    }
}

function Get-ServiceKeyDaclSddl {
    param([string]$Name)
    $sub = 'SYSTEM\CurrentControlSet\Services\' + $Name
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadSubTree)
    if (-not $key) { throw ((T '无法打开服务键 ') + $Name) }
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
    if (-not $key) { throw ((T '无法打开服务键 ') + $Name) }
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
    if (-not $key) { throw ((T '无法打开服务键 ') + $Name) }
    try {
        if ($Sddl) {
            try {
                $security = New-Object System.Security.AccessControl.RegistrySecurity
                $security.SetSecurityDescriptorSddlForm($Sddl)
                $key.SetAccessControl($security)
                return
            } catch {
                Write-AppLog ((T '还原 ') + $Name + (T ' 原始 ACL 失败，使用兼容还原: ') + $_.Exception.Message) 'WARN'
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

function Get-UpdateDiscoveryFileStamp {
    param([string]$Path)
    try {
        $item = Get-Item -LiteralPath $Path -ErrorAction Stop
        return ([string]$item.LastWriteTimeUtc.Ticks + ':' + [string]$item.Length)
    } catch { return $null }
}

function Read-UpdateDiscoveryCache {
    $path = $script:DiscoveryFile
    $stamp = Get-UpdateDiscoveryFileStamp -Path $path
    if (-not $stamp) {
        $script:DiscoveryCache = $null
        $script:DiscoveryCacheStamp = $null
        $script:DiscoveryCacheLoaded = $true
        return $null
    }
    if (-not (Test-AppTrustedPathOwner -Path $path)) {
        $script:DiscoveryCache = $null
        $script:DiscoveryCacheStamp = $stamp
        $script:DiscoveryCacheLoaded = $true
        return $null
    }
    if ($script:DiscoveryCacheLoaded -and $script:DiscoveryCacheStamp -eq $stamp) {
        return $script:DiscoveryCache
    }
    $cache = $null
    try {
        $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($raw -and $raw.PSObject.Properties['Services'] -and $raw.PSObject.Properties['Tasks']) { $cache = $raw }
    } catch { }
    $script:DiscoveryCache = $cache
    $script:DiscoveryCacheStamp = $stamp
    $script:DiscoveryCacheLoaded = $true
    return $cache
}

function Save-UpdateDiscoveryCache {
    param($Discovery)
    if (-not $Discovery) { return $false }
    Initialize-AppData
    try {
        Remove-UpdateUnsafeDataFile -Path $script:DiscoveryFile
        $json = $Discovery | ConvertTo-Json -Depth 8
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $temp = $script:DiscoveryFile + '.tmp-' + [guid]::NewGuid().ToString('N')
        $backupTemp = $script:DiscoveryFile + '.bak-' + [guid]::NewGuid().ToString('N')
        try {
            [IO.File]::WriteAllText($temp, $json, $utf8)
            if (Test-Path -LiteralPath $script:DiscoveryFile) {
                [IO.File]::Replace($temp, $script:DiscoveryFile, $backupTemp)
            } else {
                [IO.File]::Move($temp, $script:DiscoveryFile)
            }
        } finally {
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $backupTemp) { Remove-Item -LiteralPath $backupTemp -Force -ErrorAction SilentlyContinue }
        }
        $script:DiscoveryCache = $Discovery
        $script:DiscoveryCacheStamp = Get-UpdateDiscoveryFileStamp -Path $script:DiscoveryFile
        $script:DiscoveryCacheLoaded = $true
        return $true
    } catch {
        Write-AppLog ((T '保存更新组件查找结果失败: ') + $_.Exception.Message) 'WARN'
        return $false
    }
}

function Write-UpdateDiscoveryNotice {
    param($Discovery, [string]$Prefix = '')
    if (-not $Discovery) { Write-AppLog ($Prefix + (T '自动查找失败，将使用上一次保存的查找目标。')) 'WARN'; return }
    if (-not $Discovery.Complete) { Write-AppLog ($Prefix + (T '自动查找不完整；本次操作会保留上一次完整查找到的目标并使用当前扫描结果，可能遗漏额外更新组件。')) 'WARN' }
    elseif (-not $Discovery.Saved) { Write-AppLog ($Prefix + (T '自动查找结果未能保存；本次操作使用当前扫描结果，后续进程可能需要重新查找。')) 'WARN' }
}

function Test-UpdateDiscoveryComplete {
    param($Discovery)
    if (-not $Discovery) { return $false }
    if ($Discovery.PSObject.Properties['Complete'] -and [bool]$Discovery.Complete) { return $true }
    return $false
}

function Get-EffectiveUpdateDiscovery {
    param($Discovery = $null)
    if ($null -eq $Discovery) { return (Read-UpdateDiscoveryCache) }
    if (Test-UpdateDiscoveryComplete -Discovery $Discovery) { return $Discovery }
    $cached = Read-UpdateDiscoveryCache
    if (-not $cached) { return $Discovery }
    $sources = @($Discovery, $cached)
    $services = New-Object System.Collections.Generic.List[object]
    $serviceSeen = @{}
    foreach ($source in $sources) {
        if (-not $source -or -not $source.PSObject.Properties['Services'] -or -not $source.Services) { continue }
        foreach ($svc in @($source.Services)) {
            if (-not $svc -or -not $svc.PSObject.Properties['Name']) { continue }
            $name = [string]$svc.Name
            if (-not $name) { continue }
            $key = $name.ToLowerInvariant()
            if ($serviceSeen.ContainsKey($key)) { continue }
            $serviceSeen[$key] = $true
            $services.Add($svc)
        }
    }
    $tasks = New-Object System.Collections.Generic.List[object]
    $taskSeen = @{}
    foreach ($source in $sources) {
        if (-not $source -or -not $source.PSObject.Properties['Tasks'] -or -not $source.Tasks) { continue }
        foreach ($task in @($source.Tasks)) {
            if (-not $task -or -not $task.PSObject.Properties['TaskPath'] -or -not $task.PSObject.Properties['TaskName']) { continue }
            $path = [string]$task.TaskPath
            $name = [string]$task.TaskName
            if (-not $name) { continue }
            if ($path -and -not $path.EndsWith('\')) { $path += '\' }
            $key = ($path + $name).ToLowerInvariant()
            if ($taskSeen.ContainsKey($key)) { continue }
            $taskSeen[$key] = $true
            $tasks.Add($task)
        }
    }
    return [pscustomobject]@{
        Services = $services.ToArray()
        Tasks = $tasks.ToArray()
        Policies = @()
        Complete = $false
        EffectiveUnion = $true
    }
}

function Get-UpdateServiceTargets {
    param($Discovery = $null)
    $result = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($n in $script:ServiceNames) {
        if (-not $n) { continue }
        $key = ([string]$n).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $result.Add([string]$n)
    }
    $cache = Get-EffectiveUpdateDiscovery -Discovery $Discovery
    if ($cache -and $cache.PSObject.Properties['Services'] -and $cache.Services) {
        foreach ($svc in @($cache.Services)) {
            if (-not $svc -or -not $svc.PSObject.Properties['Name']) { continue }
            $n = [string]$svc.Name
            if (-not $n) { continue }
            $isBaseline = $false
            if ($svc.PSObject.Properties['IsBaseline']) { $isBaseline = [bool]$svc.IsBaseline }
            if ($isBaseline) { continue }
            $key = $n.ToLowerInvariant()
            if ($seen.ContainsKey($key)) { continue }
            if (-not (Get-Service -Name $n -ErrorAction SilentlyContinue)) { continue }
            $seen[$key] = $true
            $result.Add($n)
        }
    }
    return $result.ToArray()
}

function Get-ExtraUpdateTaskTargets {
    param($Discovery = $null)
    $result = New-Object System.Collections.Generic.List[object]
    $cache = Get-EffectiveUpdateDiscovery -Discovery $Discovery
    if (-not $cache -or -not $cache.PSObject.Properties['Tasks'] -or -not $cache.Tasks) { return $result.ToArray() }
    $seen = @{}
    foreach ($t in @($cache.Tasks)) {
        if (-not $t) { continue }
        $isBaseline = $false
        if ($t.PSObject.Properties['IsBaseline']) { $isBaseline = [bool]$t.IsBaseline }
        if ($isBaseline) { continue }
        if (-not $t.PSObject.Properties['TaskPath'] -or -not $t.PSObject.Properties['TaskName']) { continue }
        $name = [string]$t.TaskName
        $path = [string]$t.TaskPath
        if (-not $name -or -not $path) { continue }
        if (-not $path.EndsWith('\')) { $path += '\' }
        $key = ($path + $name).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $result.Add([pscustomobject]@{ TaskPath = $path; TaskName = $name })
    }
    return $result.ToArray()
}

function Get-UpdateRestoreServiceNames {
    param($Backup, $Discovery = $null)
    $result = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($n in @(Get-UpdateServiceTargets -Discovery $Discovery)) {
        if (-not $n) { continue }
        $key = ([string]$n).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $result.Add([string]$n)
    }
    # A backup that was validated structurally and passed the owner/integrity checks is the
    # authoritative record of extra services that earlier versions locked. Include those safe
    # service names too; otherwise a service discovered before discovery.json existed would
    # stay disabled after unlock/uninstall. Reject names that could escape the Services key.
    if ($Backup -and $Backup.PSObject.Properties['Services'] -and $Backup.Services) {
        foreach ($prop in @($Backup.Services.PSObject.Properties)) {
            $n = [string]$prop.Name
            if (-not $n -or $n.Length -gt 255 -or $n -eq '.' -or $n -eq '..' -or $n -match '[\\/:*?"<>|\x00-\x1f]') { continue }
            $key = $n.ToLowerInvariant()
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $result.Add($n)
        }
    }
    return $result.ToArray()
}

function Get-BaselineTaskSnapshot {
    # The ScheduledTasks module/cmdlets are expensive to load and query (~1s).
    # Reading the Task Scheduler 2.0 COM API is much faster and avoids loading the module.
    # Completion is tracked so callers can fail closed instead of treating an empty or
    # partial enumeration as proof that every update task is disabled/unlocked.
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
            $script:BaselineTaskSnapshotComplete = $true
            return ,@($out | Sort-Object { $_.TaskPath }, { $_.TaskName })
        }
    } catch {
        $folderFailed = $true
    }
    $out = @()
    $fallbackComplete = $true
    foreach ($folderPath in $script:TaskFolders) {
        $taskPath = $folderPath.TrimEnd('\') + '\'
        try {
            foreach ($t in @(Get-ScheduledTask -TaskPath $taskPath -ErrorAction Stop)) {
                $out += [ordered]@{ TaskPath = [string]$t.TaskPath; TaskName = [string]$t.TaskName; State = [string]$t.State }
            }
        } catch {
            if ($_.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound_TaskPath*') { $fallbackComplete = $false }
        }
    }
    $script:BaselineTaskSnapshotComplete = $fallbackComplete
    return ,@($out | Sort-Object { $_.TaskPath }, { $_.TaskName })
}

function Get-TaskSnapshot {
    param($Discovery = $null)
    $baseline = Get-BaselineTaskSnapshot
    $baselineComplete = [bool]$script:BaselineTaskSnapshotComplete
    $extras = @(Get-ExtraUpdateTaskTargets -Discovery $Discovery)
    if ($extras.Count -eq 0) {
        $script:LastTaskSnapshotComplete = $baselineComplete
        if ($null -eq $baseline) { return ,@() }
        return ,@($baseline | Sort-Object { $_.TaskPath }, { $_.TaskName })
    }
    $out = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    if ($baseline) {
        foreach ($t in $baseline) {
            if (-not $t) { continue }
            $path = [string]$t.TaskPath
            if ($path -and -not $path.EndsWith('\')) { $path += '\' }
            $name = [string]$t.TaskName
            $key = ($path + $name).ToLowerInvariant()
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $out.Add([ordered]@{ TaskPath = $path; TaskName = $name; State = [string]$t.State })
        }
    }
    $scheduler = $null
    $extrasComplete = $true
    try {
        $scheduler = New-Object -ComObject Schedule.Service
        $scheduler.Connect()
    } catch { $scheduler = $null }
    foreach ($ex in $extras) {
        $path = [string]$ex.TaskPath
        if ($path -and -not $path.EndsWith('\')) { $path += '\' }
        $name = [string]$ex.TaskName
        if (-not $name) { continue }
        $key = ($path + $name).ToLowerInvariant()
        if ($seen.ContainsKey($key)) { continue }
        try {
            if ($scheduler) {
                $folderPath = $path.TrimEnd('\')
                if (-not $folderPath) { $folderPath = '\' }
                $folder = $scheduler.GetFolder($folderPath)
                $task = $folder.GetTask($name)
                $state = ConvertTo-TaskStateName -State $task.State
            } else {
                $task = Get-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction Stop
                $state = [string]$task.State
            }
            $seen[$key] = $true
            $out.Add([ordered]@{ TaskPath = $path; TaskName = $name; State = $state })
        } catch {
            $fallbackError = $null
            if ($scheduler) {
                try {
                    $task = Get-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction Stop
                    $seen[$key] = $true
                    $out.Add([ordered]@{ TaskPath = $path; TaskName = $name; State = [string]$task.State })
                    continue
                } catch { $fallbackError = $_ }
            } else {
                $fallbackError = $_
            }
            # A missing extra task is stale discovery state, not an enumeration failure.
            # Any other read error must make the snapshot incomplete (fail closed).
            if ($fallbackError -and $fallbackError.FullyQualifiedErrorId -notlike 'CmdletizationQuery_NotFound*') {
                $extrasComplete = $false
            }
        }
    }
    $script:LastTaskSnapshotComplete = ($baselineComplete -and $extrasComplete)
    return ,@($out | Sort-Object { $_.TaskPath }, { $_.TaskName })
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

function Get-UpdateServiceDllPath {
    param([string]$Name)
    try {
        $item = Get-ItemProperty -Path ('HKLM:\SYSTEM\CurrentControlSet\Services\' + $Name + '\Parameters') -Name 'ServiceDll' -ErrorAction Stop
        return [string]$item.ServiceDll
    } catch { return $null }
}

function ConvertTo-UpdateRegistryIdentity {
    param([string]$Path)
    if (-not $Path) { return '' }
    if ($Path -match 'Registry::(.+)$') { return $Matches[1].ToLowerInvariant() }
    if ($Path -match '^HKLM:\\(.+)$') { return ('HKEY_LOCAL_MACHINE\' + $Matches[1]).ToLowerInvariant() }
    return $Path.ToLowerInvariant()
}

function New-UpdateDiscoveryServiceRow {
    param(
        [string]$Name,
        [bool]$IsBaseline,
        [string]$Source,
        [string]$DisplayName,
        [string]$ServiceDll
    )
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    $status = 'Missing'
    $startType = 'Unknown'
    $running = $false
    if ($svc) {
        $status = [string]$svc.Status
        $startType = [string]$svc.StartType
        $running = [bool]($svc.Status -eq 'Running')
    }
    return [pscustomobject]@{
        Name = $Name
        IsBaseline = $IsBaseline
        Source = $Source
        DisplayName = $DisplayName
        ServiceDll = $ServiceDll
        StartType = $startType
        Running = $running
        Status = $status
        RegStart = (Get-ServiceStartNumber -Name $Name)
    }
}

function Get-UpdateDiscovery {
    $isAdmin = Test-IsAdministrator
    $errors = New-Object System.Collections.Generic.List[string]
    $folderErrors = 0
    $xmlErrors = 0
    $serviceReadErrors = 0
    $serviceRegistryAvailable = $false
    $policyEnumerationErrors = 0
    $taskScanTotal = 0
    $serviceRows = New-Object System.Collections.Generic.List[object]

    $baselineServiceSet = @{}
    foreach ($n in $script:ServiceNames) {
        if (-not $n) { continue }
        $baselineServiceSet[([string]$n).ToLowerInvariant()] = $true
        $displayName = ''
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        if ($svc) { $displayName = [string]$svc.DisplayName }
        $serviceRows.Add((New-UpdateDiscoveryServiceRow -Name $n -IsBaseline $true -Source 'Known' -DisplayName $displayName -ServiceDll (Get-UpdateServiceDllPath -Name $n)))
    }
    $serviceRootKey = $null
    $serviceRootError = ''
    try { $serviceRootKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Services') } catch { $serviceRootError = [string]$_.Exception.Message }
    if (-not $serviceRootKey) {
        if (-not $serviceRootError) { $serviceRootError = (T '未找到服务注册表键') }
        [void]$errors.Add((T '无法打开服务注册表键: ') + $serviceRootError)
    } else {
        $serviceRegistryAvailable = $true
    }
    if ($serviceRootKey) {
        try {
            foreach ($subName in $serviceRootKey.GetSubKeyNames()) {
                $name = [string]$subName
                if (-not $name) { continue }
                $nameLower = $name.ToLowerInvariant()
                if ($baselineServiceSet.ContainsKey($nameLower)) { continue }
                $subKey = $null
                $paramsKey = $null
                $dll = $null
                $displayName = ''
                try {
                    $subKey = $serviceRootKey.OpenSubKey($name)
                    if (-not $subKey) { continue }
                    $displayValue = $subKey.GetValue('DisplayName')
                    if ($null -ne $displayValue) { $displayName = [string]$displayValue }
                    $paramsKey = $subKey.OpenSubKey('Parameters')
                    if ($paramsKey) {
                        $dllValue = $paramsKey.GetValue('ServiceDll')
                        if ($null -ne $dllValue) { $dll = [string]$dllValue }
                    }
                    if (-not $dll -and -not $displayName) { continue }
                    $dllBase = ''
                    if ($dll) {
                        try { $dllBase = [IO.Path]::GetFileName($dll.Trim('"')) } catch { $dllBase = '' }
                    }
                    $source = ''
                    if ($dllBase -and $dllBase -match $script:UpdateServiceDllDiscoveryPattern) { $source = 'ServiceDll' }
                    elseif (($displayName -and ($displayName -notmatch '^@')) -and ($displayName -match '^(Windows Update|Update Orchestrator Service|Windows Update Medic Service)')) { $source = 'DisplayName' }
                    if ($source) {
                        $serviceRows.Add((New-UpdateDiscoveryServiceRow -Name $name -IsBaseline $false -Source $source -DisplayName $displayName -ServiceDll $dll))
                    }
                } catch {
                    $serviceReadErrors++
                    if ($serviceReadErrors -le 3) { [void]$errors.Add((T '无法读取服务 ') + $name + ': ' + $_.Exception.Message) }
                } finally {
                    if ($paramsKey) { try { $paramsKey.Close() } catch { } }
                    if ($subKey) { try { $subKey.Close() } catch { } }
                }
            }
        } finally {
            try { $serviceRootKey.Close() } catch { }
        }
    }
    $services = @($serviceRows | Sort-Object @{ Expression = { if ($_.IsBaseline) { 0 } else { 1 } } }, Name)

    $taskRows = New-Object System.Collections.Generic.List[object]
    $baselineTaskKeys = @{}
    $baselineTasks = Get-BaselineTaskSnapshot
    if ($baselineTasks) {
        foreach ($t in $baselineTasks) {
            if (-not $t) { continue }
            $path = [string]$t.TaskPath
            if ($path -and -not $path.EndsWith('\')) { $path += '\' }
            $name = [string]$t.TaskName
            if (-not $name) { continue }
            $key = ($path + $name).ToLowerInvariant()
            if ($baselineTaskKeys.ContainsKey($key)) { continue }
            $baselineTaskKeys[$key] = $true
            $taskRows.Add([pscustomobject]@{ TaskPath = $path; TaskName = $name; State = [string]$t.State; IsBaseline = $true; Source = 'BaselineFolder' })
        }
    }
    $scheduler = $null
    try {
        $scheduler = New-Object -ComObject Schedule.Service
        $scheduler.Connect()
    } catch {
        $folderErrors++
        $scheduler = $null
        $errors.Add((T '无法连接任务计划程序: ') + $_.Exception.Message)
    }
    if ($scheduler) {
        $stack = New-Object System.Collections.Stack
        try { $stack.Push($scheduler.GetFolder('\')) } catch { $folderErrors++; $errors.Add((T '无法打开任务计划程序根目录: ') + $_.Exception.Message) }
        while ($stack.Count -gt 0) {
            $folder = $stack.Pop()
            $folderPath = [string]$folder.Path
            if (-not $folderPath) { $folderPath = '\' }
            if (-not $folderPath.EndsWith('\')) { $folderPath += '\' }
            try {
                foreach ($sub in $folder.GetFolders(0)) { $stack.Push($sub) }
            } catch {
                $folderErrors++
                $errors.Add((T '无法枚举任务子目录 ') + $folderPath + ': ' + $_.Exception.Message)
            }
            $folderTasks = $null
            try {
                $folderTasks = $folder.GetTasks(1)
            } catch {
                $folderErrors++
                $errors.Add((T '无法读取任务目录 ') + $folderPath + ': ' + $_.Exception.Message)
                continue
            }
            foreach ($t in $folderTasks) {
                $taskScanTotal++
                $name = [string]$t.Name
                if (-not $name) { continue }
                $key = ($folderPath + $name).ToLowerInvariant()
                if ($baselineTaskKeys.ContainsKey($key)) { continue }
                if ($name -match '^WinUpdateLock-') { continue }
                $xml = ''
                try { $xml = [string]$t.Xml } catch { $xmlErrors++ }
                if (($folderPath + $name + ' ' + $xml) -match $script:UpdateTaskDiscoveryPattern) {
                    $state = ''
                    try { $state = ConvertTo-TaskStateName -State $t.State } catch { $state = [string]$t.State }
                    $taskRows.Add([pscustomobject]@{ TaskPath = $folderPath; TaskName = $name; State = $state; IsBaseline = $false; Source = 'TaskScan' })
                }
            }
        }
    }
    $tasks = @($taskRows | Sort-Object @{ Expression = { if ($_.IsBaseline) { 0 } else { 1 } } }, TaskPath, TaskName)

    $policyRows = New-Object System.Collections.Generic.List[object]
    $policyRootIdentity = ConvertTo-UpdateRegistryIdentity -Path $script:PolicyRoot
    $policyAuIdentity = ConvertTo-UpdateRegistryIdentity -Path $script:PolicyAu
    $knownBaselinePolicyKeys = @{}
    $policyItems = New-Object System.Collections.Generic.List[object]
    $policyRootItem = $null
    try { $policyRootItem = Get-Item -LiteralPath $script:PolicyRoot -ErrorAction Stop } catch { }
    if ($policyRootItem) {
        $policyItems.Add($policyRootItem)
        try {
            foreach ($sub in (Get-ChildItem -LiteralPath $script:PolicyRoot -Recurse -ErrorAction Stop)) { $policyItems.Add($sub) }
        } catch { $policyEnumerationErrors++; [void]$errors.Add((T '无法枚举 Windows Update 策略: ') + $_.Exception.Message) }
    }
    foreach ($item in $policyItems) {
        $itemPath = [string]$item.PSPath
        $keyIdentity = ConvertTo-UpdateRegistryIdentity -Path $itemPath
        $props = $null
        try { $props = Get-ItemProperty -LiteralPath $itemPath -ErrorAction Stop } catch {
            $policyEnumerationErrors++
            if ($policyEnumerationErrors -le 3) { [void]$errors.Add((T '无法读取策略键 ') + $itemPath + ': ' + $_.Exception.Message) }
            continue
        }
        if (-not $props) { continue }
        foreach ($prop in $props.PSObject.Properties) {
            if ($prop.Name -match '^PS') { continue }
            $isBaseline = $false
            if (($keyIdentity -eq $policyRootIdentity) -and ($script:PolicyRootNames -contains $prop.Name)) { $isBaseline = $true }
            elseif (($keyIdentity -eq $policyAuIdentity) -and ($script:PolicyAuNames -contains $prop.Name)) { $isBaseline = $true }
            if ($isBaseline) { $knownBaselinePolicyKeys[($keyIdentity + '|' + ([string]$prop.Name).ToLowerInvariant())] = $true }
            $value = $prop.Value
            $valueText = ''
            try {
                if ($null -ne $value) {
                    if ($value -is [array]) { $valueText = (($value | ForEach-Object { [string]$_ }) -join ', ') }
                    else { $valueText = [string]$value }
                }
            } catch { $valueText = [string]$value }
            $policyRows.Add([pscustomobject]@{ Key = $itemPath; Name = [string]$prop.Name; Value = $valueText; IsBaseline = $isBaseline; Source = 'PolicyTree' })
        }
    }
    foreach ($n in $script:PolicyRootNames) {
        $k = ($policyRootIdentity + '|' + $n.ToLowerInvariant())
        if (-not $knownBaselinePolicyKeys.ContainsKey($k)) {
            $policyRows.Add([pscustomobject]@{ Key = $script:PolicyRoot; Name = $n; Value = $null; IsBaseline = $true; Source = 'BaselinePolicy' })
        }
    }
    foreach ($n in $script:PolicyAuNames) {
        $k = ($policyAuIdentity + '|' + $n.ToLowerInvariant())
        if (-not $knownBaselinePolicyKeys.ContainsKey($k)) {
            $policyRows.Add([pscustomobject]@{ Key = $script:PolicyAu; Name = $n; Value = $null; IsBaseline = $true; Source = 'BaselinePolicy' })
        }
    }
    $policies = @($policyRows | Sort-Object @{ Expression = { if ($_.IsBaseline) { 0 } else { 1 } } }, Key, Name)

    $extraServices = @($services | Where-Object { -not $_.IsBaseline })
    $extraTasks = @($tasks | Where-Object { -not $_.IsBaseline })
    $extraPolicies = @($policies | Where-Object { -not $_.IsBaseline })
    $complete = [bool]($isAdmin -and $serviceRegistryAvailable -and ($serviceReadErrors -eq 0) -and ($folderErrors -eq 0) -and ($xmlErrors -eq 0) -and ($policyEnumerationErrors -eq 0))
    $discovery = [pscustomobject]@{
        Version = 1
        GeneratedAt = (Get-Date).ToString('o')
        IsAdmin = [bool]$isAdmin
        Complete = $complete
        TaskScanTotal = $taskScanTotal
        FolderErrors = $folderErrors
        XmlErrors = $xmlErrors
        ServiceReadErrors = $serviceReadErrors
        PolicyReadErrors = $policyEnumerationErrors
        ServicesRegistryAvailable = [bool]$serviceRegistryAvailable
        Services = $services
        Tasks = $tasks
        Policies = $policies
        ExtraServiceCount = $extraServices.Count
        ExtraTaskCount = $extraTasks.Count
        ExtraPolicyCount = $extraPolicies.Count
        Errors = @($errors)
    }
    $saved = $false
    if ($complete) {
        $saved = Save-UpdateDiscoveryCache -Discovery $discovery
    }
    $discovery | Add-Member -NotePropertyName 'Saved' -NotePropertyValue ([bool]$saved) -Force
    return $discovery
}

function Invoke-SystemTaskAction {
    param([object[]]$TaskStates)
    if (-not $TaskStates -or $TaskStates.Count -eq 0) { return $null }
    Initialize-AppData
    if (-not (Test-Path -LiteralPath $script:HelperSource)) {
        throw ((T '缺少辅助脚本: ') + $script:HelperSource)
    }
    if (Test-Path -LiteralPath $script:HelperCopy) {
        Remove-Item -LiteralPath $script:HelperCopy -Force -ErrorAction Stop
    }
    Copy-Item -LiteralPath $script:HelperSource -Destination $script:HelperCopy -Force
    Remove-Item -LiteralPath $script:TaskResult -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $script:TaskRequest) {
        Remove-Item -LiteralPath $script:TaskRequest -Force -ErrorAction Stop
    }
    $request = [ordered]@{
        GeneratedAt = (Get-Date).ToString('o')
        Tasks = @($TaskStates | ForEach-Object {
            [ordered]@{ TaskPath = [string]$_.TaskPath; TaskName = [string]$_.TaskName; State = [string]$_.State }
        })
    }
    $request | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:TaskRequest -Encoding UTF8
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script:HelperCopy + '" -RequestPath "' + $script:TaskRequest + '" -ResultPath "' + $script:TaskResult + '"'
    $taskAction = New-ScheduledTaskAction -Execute $script:PowerShellExePath -Argument $argLine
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
        throw (T 'SYSTEM 任务操作超时，没有拿到结果。')
    }
    $result = Get-Content -LiteralPath $script:TaskResult -Raw -Encoding UTF8 | ConvertFrom-Json
    Remove-Item -LiteralPath $script:TaskRequest -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:TaskResult -Force -ErrorAction SilentlyContinue
    if ($result.Results) {
        foreach ($r in @($result.Results)) {
            if (-not $r.Success) {
                Write-AppLog ((T '任务 ') + $r.TaskName + (T ' 设置失败: ') + $r.Error) 'WARN'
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
        } catch { Write-AppLog ((T '恢复策略 ') + $n + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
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
        } catch { Write-AppLog ((T '恢复策略 ') + $n + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
    }
}

function Clear-PauseSettings {
    foreach ($n in $script:PauseNames) {
        try { Remove-ItemProperty -Path $script:UxSettings -Name $n -ErrorAction SilentlyContinue } catch { }
    }
}

function Get-OverallState {
    param($Discovery = $null)
    $fullyDisabled = 0
    $startLockPresent = 0
    $aclLocked = 0
    $running = 0
    $serviceNames = @(Get-UpdateServiceTargets -Discovery $Discovery)
    foreach ($n in $serviceNames) {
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
    $tasks = Get-TaskSnapshot -Discovery $Discovery
    $tasksComplete = [bool]$script:LastTaskSnapshotComplete
    $taskLocked = (@($tasks | Where-Object { $_.State -ne 'Disabled' }).Count -eq 0)
    if ($fullyDisabled -eq $serviceNames.Count -and $running -eq 0 -and $aclLocked -eq $serviceNames.Count -and $fullPolicyOn -and $tasksComplete -and $taskLocked) { return 'Locked' }
    # During an explicit update session, NoAutoUpdate is intentionally enabled and
    # services/policies are temporarily released, so keep the Unlocked state used by
    # the update flow. Outside update mode, NoAutoUpdate left behind means the system
    # is still partially locked and must not be reported as fully Unlocked.
    if ($startLockPresent -eq 0 -and $aclLocked -eq 0 -and -not $rootPolicyOn) {
        if (Test-UpdateModeActive) { return 'Unlocked' }
        if ($tasksComplete -and $p3 -ne 1) { return 'Unlocked' }
    }
    return 'Mixed'
}

function Get-LockSelfCheck {
    param($Discovery = $null)
    $issues = New-Object System.Collections.Generic.List[string]
    if (-not (Test-IsAdministrator)) { $issues.Add((T '当前进程未以管理员身份运行，无法完整检查或管理系统级配置')) }
    if ($script:DataDirResolutionWarning) { $issues.Add((T '数据目录引导异常: ') + $script:DataDirResolutionWarning) }
    elseif ($script:DataDirIsCustom -and -not (Test-Path -LiteralPath $script:DataDir -PathType Container)) { $issues.Add((T '自定义数据目录不可用: ') + $script:DataDir) }
    $state = Get-OverallState -Discovery $Discovery
    if (-not $script:LastTaskSnapshotComplete) { $issues.Add((T '无法完整枚举 Windows 更新任务，状态判定可能不可靠。')) }
    if ($state -ne 'Locked') { $issues.Add((T '总体状态不是已锁定: ') + $state) }
    $serviceNames = @(Get-UpdateServiceTargets -Discovery $Discovery)
    foreach ($n in $serviceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        if (-not $svc) { $issues.Add(($n + (T ': 服务不存在'))); continue }
        $regStart = Get-ServiceStartNumber -Name $n
        if ($svc.StartType -ne 'Disabled' -or $regStart -ne 4) { $issues.Add(($n + (T ': 启动类型未完全禁用'))) }
        if ($svc.Status -ne 'Stopped') { $issues.Add(($n + (T ': 服务当前在运行'))) }
        if (-not (Test-ServiceKeyAclLocked -Name $n)) { $issues.Add(($n + (T ': 服务键 ACL 未锁定'))) }
    }
    $tasks = Get-TaskSnapshot -Discovery $Discovery
    if (-not $script:LastTaskSnapshotComplete) {
        $taskEnumMessage = (T '无法完整枚举 Windows 更新任务，状态判定可能不可靠。')
        if (-not $issues.Contains($taskEnumMessage)) { $issues.Add($taskEnumMessage) }
    }
    $badTasks = @($tasks | Where-Object { $_.State -ne 'Disabled' }).Count
    if ($badTasks -gt 0) { $issues.Add(((T '有 ') + $badTasks + (T ' 个 Windows 更新任务未禁用'))) }
    if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name 'DisableWindowsUpdateAccess') -ne 1) { $issues.Add((T '策略 DisableWindowsUpdateAccess 未启用')) }
    if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name 'SetDisableUXWUAccess') -ne 1) { $issues.Add((T '策略 SetDisableUXWUAccess 未启用')) }
    if ((Get-PropertyOrNull -Path $script:PolicyAu -Name 'NoAutoUpdate') -ne 1) { $issues.Add((T '策略 NoAutoUpdate 未启用')) }
    if (-not (Test-Path -LiteralPath $script:BackupFile)) {
        $issues.Add((T '备份文件 backup.json 不存在'))
    } else {
        $backup = Read-Backup
        if (-not $backup) { $issues.Add((T '备份文件 backup.json 损坏或无法读取')) }
        elseif (-not (Test-BackupIntegrity -Backup $backup)) { $issues.Add((T '备份文件内容不完整，无法完整还原系统状态')) }
    }
    if (Test-UpdateModeActive) { $issues.Add((T '当前处于更新模式（更新会话进行中）')) }
    if (Test-ScheduledTaskExists -TaskName $script:AutoRelockTaskName) { $issues.Add((T '更新超时守护任务仍在计划中')) }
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
    if (-not $Path) { throw (T '路径为空。') }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    return $full
}

function ConvertTo-WindowsCommandLineArgument {
    param([AllowNull()][string]$Value)
    if ($null -eq $Value) { return '""' }
    if ($Value.Length -eq 0) { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append('"')
    $backslashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ([int]$ch -eq 92) { $backslashes++; continue }
        if ([int]$ch -eq 34) {
            if ($backslashes -gt 0) { [void]$builder.Append(('\' * ($backslashes * 2))) }
            [void]$builder.Append('\"')
            $backslashes = 0
            continue
        }
        if ($backslashes -gt 0) { [void]$builder.Append(('\' * $backslashes)); $backslashes = 0 }
        [void]$builder.Append($ch)
    }
    if ($backslashes -gt 0) { [void]$builder.Append(('\' * ($backslashes * 2))) }
    [void]$builder.Append('"')
    return $builder.ToString()
}

function ConvertTo-UpdateReminderTime {
    param([string]$Time)
    if ($Time -notmatch '^\s*(\d{1,2}):(\d{2})\s*$') { throw (T '提醒时间格式应为 HH:mm。') }
    $hour = [int]$Matches[1]
    $minute = [int]$Matches[2]
    if ($hour -lt 0 -or $hour -gt 23 -or $minute -lt 0 -or $minute -gt 59) { throw (T '提醒时间格式应为 HH:mm（00:00-23:59）。') }
    return ('{0:00}:{1:00}' -f $hour, $minute)
}

function Get-DefaultAppSettings {
    return [pscustomobject]@{
        Version = 1
        CloseToTray = $false
        ReminderDay = 1
        ReminderTime = '10:00'
        LogDir = $script:DataDir
        Theme = 'system'
        Language = 'system'
    }
}

function Read-AppSettings {
    $settings = Get-DefaultAppSettings
    if (-not (Test-Path -LiteralPath $script:SettingsFile)) { return $settings }
    if (-not (Test-AppTrustedPathOwner -Path $script:SettingsFile)) {
        Write-AppLog ((T '数据文件所有者不可信，已忽略: ') + $script:SettingsFile) 'WARN'
        return $settings
    }
    $raw = $null
    try {
        $raw = Get-Content -LiteralPath $script:SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        $bad = $script:SettingsFile + '.bad'
        try { Copy-Item -LiteralPath $script:SettingsFile -Destination $bad -Force } catch { }
        Write-AppLog ((T '读取设置失败，使用默认值；原文件备份到 ') + $bad + ': ' + $_.Exception.Message) 'WARN'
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
        if ($raw.PSObject.Properties['LogDir'] -and $raw.LogDir -is [string] -and -not [string]::IsNullOrWhiteSpace([string]$raw.LogDir)) {
            try {
                if (([string]$raw.LogDir) -match '^(?:[A-Za-z]:[\\/]|[\\/]{2})') { $settings.LogDir = Normalize-AppDirectoryPath -Path ([string]$raw.LogDir) }
            } catch { }
        }
        if ($raw.PSObject.Properties['Theme'] -and $raw.Theme) {
            $themeName = ([string]$raw.Theme).ToLowerInvariant()
            if ($script:AllowedThemeNames -contains $themeName) { $settings.Theme = $themeName }
        }
        if ($raw.PSObject.Properties['Language'] -and $raw.Language) {
            $languageName = Resolve-AppLanguageOption -Value ([string]$raw.Language)
            if ($languageName) { $settings.Language = $languageName }
        }
    }
    return $settings
}

function Write-AppSettingsNormalized {
    param($Settings)
    Initialize-AppData
    Remove-UpdateUnsafeDataFile -Path $script:SettingsFile
    $json = $Settings | ConvertTo-Json -Depth 5
    $temp = $script:SettingsFile + '.tmp-' + [guid]::NewGuid().ToString('N')
    $backupTemp = $script:SettingsFile + '.bak-' + [guid]::NewGuid().ToString('N')
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        [IO.File]::WriteAllText($temp, $json, $utf8)
        if (Test-Path -LiteralPath $script:SettingsFile) {
            [IO.File]::Replace($temp, $script:SettingsFile, $backupTemp)
        } else {
            [IO.File]::Move($temp, $script:SettingsFile)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $backupTemp) { Remove-Item -LiteralPath $backupTemp -Force -ErrorAction SilentlyContinue }
    }
}

function Save-AppSettings {
    param($Settings)
    $normalized = Get-DefaultAppSettings
    try {
        $existing = Read-AppSettings
        if ($existing -and $existing.LogDir) { $normalized.LogDir = $existing.LogDir }
        if ($existing -and $existing.Theme) { $normalized.Theme = $existing.Theme }
        if ($existing -and $existing.PSObject.Properties['Language'] -and $existing.Language) { $normalized.Language = [string]$existing.Language }
    } catch { }
    if ($Settings) {
        if ($Settings.PSObject.Properties['CloseToTray']) { $normalized.CloseToTray = [bool]$Settings.CloseToTray }
        if ($Settings.PSObject.Properties['ReminderDay']) {
            $day = 0
            if (-not [int]::TryParse([string]$Settings.ReminderDay, [ref]$day) -or $day -lt 1 -or $day -gt 28) { throw (T '每月提醒日期必须在 1-28 之间。') }
            $normalized.ReminderDay = $day
        }
        if ($Settings.PSObject.Properties['ReminderTime']) { $normalized.ReminderTime = ConvertTo-UpdateReminderTime -Time ([string]$Settings.ReminderTime) }
        if ($Settings.PSObject.Properties['LogDir'] -and $Settings.LogDir) { $normalized.LogDir = Normalize-AppDirectoryPath -Path ([string]$Settings.LogDir) }
        if ($Settings.PSObject.Properties['Theme'] -and $Settings.Theme) {
            $themeName = ([string]$Settings.Theme).ToLowerInvariant()
            if ($script:AllowedThemeNames -notcontains $themeName) { throw (T '主题设置无效。') }
            $normalized.Theme = $themeName
        }
        if ($Settings.PSObject.Properties['Language']) {
            $languageName = Resolve-AppLanguageOption -Value ([string]$Settings.Language)
            if (-not $languageName) { throw (T '语言设置无效。') }
            $normalized.Language = $languageName
        }
    }
    [void](Write-AppSettingsNormalized -Settings $normalized)
    return $normalized
}

function Save-AppSettingsPatch {
    param($Patch)
    if (-not (Enter-UpdateSettingsLock)) { throw (T '无法获取设置写入锁。') }
    try {
        Initialize-AppData
        $normalized = Read-AppSettings
        if ($Patch) {
            if ($Patch.PSObject.Properties['CloseToTray']) { $normalized.CloseToTray = [bool]$Patch.CloseToTray }
            if ($Patch.PSObject.Properties['ReminderDay']) {
                $day = 0
                if (-not [int]::TryParse([string]$Patch.ReminderDay, [ref]$day) -or $day -lt 1 -or $day -gt 28) { throw (T '每月提醒日期必须在 1-28 之间。') }
                $normalized.ReminderDay = $day
            }
            if ($Patch.PSObject.Properties['ReminderTime']) { $normalized.ReminderTime = ConvertTo-UpdateReminderTime -Time ([string]$Patch.ReminderTime) }
            if ($Patch.PSObject.Properties['LogDir'] -and $Patch.LogDir) { $normalized.LogDir = Normalize-AppDirectoryPath -Path ([string]$Patch.LogDir) }
            if ($Patch.PSObject.Properties['Theme'] -and $Patch.Theme) {
                $themeName = ([string]$Patch.Theme).ToLowerInvariant()
                if ($script:AllowedThemeNames -notcontains $themeName) { throw (T '主题设置无效。') }
                $normalized.Theme = $themeName
            }
            if ($Patch.PSObject.Properties['Language']) {
                $languageName = Resolve-AppLanguageOption -Value ([string]$Patch.Language)
                if (-not $languageName) { throw (T '语言设置无效。') }
                $normalized.Language = $languageName
            }
        }
        [void](Write-AppSettingsNormalized -Settings $normalized)
        return $normalized
    } finally {
        Exit-UpdateSettingsLock
    }
}

function Move-UpdateLogFile {
    param([string]$FromDir, [string]$ToDir)
    $fromDirPath = Normalize-AppDirectoryPath -Path $FromDir
    $toDirPath = Normalize-AppDirectoryPath -Path $ToDir
    $from = Join-Path $fromDirPath 'update-lock.log'
    $to = Join-Path $toDirPath 'update-lock.log'
    if ($from.Equals($to, [System.StringComparison]::OrdinalIgnoreCase)) { return $to }
    if (-not (Test-Path -LiteralPath $toDirPath)) { New-Item -ItemType Directory -Force -Path $toDirPath | Out-Null }
    if (-not (Test-Path -LiteralPath $toDirPath -PathType Container)) { throw ((T '日志位置不是文件夹: ') + $toDirPath) }
    if (-not (Test-Path -LiteralPath $from -PathType Leaf)) { return $to }
    # Different directory paths can reach the same physical file through junctions,
    # mount points, or symbolic links. Never append/delete what is actually the same file.
    $sourceIdentity = Resolve-UpdatePhysicalPath -Path $from
    $targetIdentity = Resolve-UpdatePhysicalPath -Path $to
    if ($sourceIdentity -and $targetIdentity -and $sourceIdentity.Equals($targetIdentity, [System.StringComparison]::OrdinalIgnoreCase)) { return $to }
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
    if (-not (Enter-UpdateOperationLock -Kind 'log-directory')) { throw (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。') }
    try {
        if (Test-UpdateModeActive) { throw (T '当前处于更新会话中，无法更改程序数据目录或日志位置。') }
        return (Set-UpdateLogDirectoryInternal -NewDir $NewDir)
    } finally {
        Exit-UpdateOperationLock
    }
}

function Set-UpdateLogDirectoryInternal {
    param([string]$NewDir)
    $target = Normalize-AppDirectoryPath -Path $NewDir
    if (-not (Test-Path -LiteralPath $target)) { New-Item -ItemType Directory -Force -Path $target | Out-Null }
    if (-not (Test-Path -LiteralPath $target -PathType Container)) { throw ((T '日志保存位置不是文件夹: ') + $target) }
    $current = Read-AppSettings
    $oldDir = $current.LogDir
    if (-not $oldDir) { $oldDir = $script:DataDir }
    # Save only LogDir so a concurrent settings change in another window is not lost.
    # Save the setting first, then move the log. If the move fails,
    # restore the previous location so settings and log never stay out of sync.
    $saved = Save-AppSettingsPatch -Patch ([pscustomobject]@{ LogDir = $target })
    if ((-not $oldDir.Equals($target, [System.StringComparison]::OrdinalIgnoreCase))) {
        try {
            Move-UpdateLogFile -FromDir $oldDir -ToDir $target | Out-Null
        } catch {
            $moveError = $_.Exception.Message
            $rollbackNote = ''
            try {
                [void](Save-AppSettingsPatch -Patch ([pscustomobject]@{ LogDir = $oldDir }))
            } catch {
                $rollbackNote = (T '；回滚设置失败: ') + $_.Exception.Message
            }
            throw ((T '移动日志失败: ') + $moveError + $rollbackNote)
        }
    }
    $script:LogDir = $saved.LogDir
    $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
    return $saved
}

function Test-UpdatePathUnder {
    param([string]$Path, [string]$Root)
    if (-not $Path -or -not $Root) { return $false }
    try {
        $p = Resolve-UpdatePhysicalPath -Path $Path
        $r = Resolve-UpdatePhysicalPath -Path $Root
        if (-not $p -or -not $r) { return $false }
        if ($p.Length -gt 3) { $p = $p.TrimEnd('\') }
        if ($r.Length -gt 3) { $r = $r.TrimEnd('\') }
        if ($p.Equals($r, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
        $prefix = $r
        if (-not $prefix.EndsWith('\')) { $prefix += '\' }
        return $p.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
    } catch { return $false }
}

function Get-UpdateDataDirectoryInfo {
    return [pscustomobject]@{
        DataDir = $script:DataDir
        DefaultDataDir = $script:DefaultDataDir
        IsCustom = [bool]$script:DataDirIsCustom
        PointerFile = $script:DataDirPointerFile
        PointerExists = [bool](Test-Path -LiteralPath $script:DataDirPointerFile -PathType Leaf)
    }
}

function Write-UpdateDataDirectoryPointer {
    param([string]$DataDir)
    $target = Normalize-AppDirectoryPath -Path $DataDir
    $default = Normalize-AppDirectoryPath -Path $script:DefaultDataDir
    if ($target.Equals($default, [System.StringComparison]::OrdinalIgnoreCase)) {
        Remove-UpdateDataDirectoryPointer
        return
    }
    if (-not (Test-Path -LiteralPath $script:DefaultDataDir)) {
        New-Item -ItemType Directory -Force -Path $script:DefaultDataDir | Out-Null
    }
    $defaultForAcl = Normalize-AppDirectoryPath -Path $script:DefaultDataDir
    if (Test-IsAdministrator -and $script:DefaultDataDirAclHardenedFor -ne $defaultForAcl) {
        if (-not (Test-AppTrustedPathOwner -Path $defaultForAcl)) {
            throw ((T '程序数据目录所有者不可信，已停止使用: ') + $defaultForAcl)
        }
        try { Protect-UpdateDataDirectoryTree -Path $defaultForAcl }
        catch { throw ((T '无法应用程序数据目录安全 ACL: ') + $_.Exception.Message) }
        $script:DefaultDataDirAclHardenedFor = $defaultForAcl
    }
    Remove-UpdateUnsafeDataFile -Path $script:DataDirPointerFile
    $json = ([ordered]@{
        Version = 1
        DataDir = $target
        UpdatedAt = (Get-Date).ToString('o')
    } | ConvertTo-Json -Depth 3)
    $temp = $script:DataDirPointerFile + '.tmp-' + [guid]::NewGuid().ToString('N')
    $backupTemp = $script:DataDirPointerFile + '.bak-' + [guid]::NewGuid().ToString('N')
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        [IO.File]::WriteAllText($temp, $json, $utf8)
        if (Test-Path -LiteralPath $script:DataDirPointerFile) {
            [IO.File]::Replace($temp, $script:DataDirPointerFile, $backupTemp)
        } else {
            [IO.File]::Move($temp, $script:DataDirPointerFile)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $backupTemp) { Remove-Item -LiteralPath $backupTemp -Force -ErrorAction SilentlyContinue }
    }
}

function Remove-UpdateDataDirectoryPointer {
    if (Test-Path -LiteralPath $script:DataDirPointerFile -PathType Leaf) {
        Remove-Item -LiteralPath $script:DataDirPointerFile -Force -ErrorAction Stop
    }
}

function Set-UpdateDataDirectoryAcl {
    param([string]$Path)
    $target = Normalize-AppDirectoryPath -Path $Path
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
    $prop = [System.Security.AccessControl.PropagationFlags]::None
    $systemSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
    $adminSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $userSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-545')
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($systemSid, [System.Security.AccessControl.FileSystemRights]::FullControl, $inherit, $prop, [System.Security.AccessControl.AccessControlType]::Allow)))
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($adminSid, [System.Security.AccessControl.FileSystemRights]::FullControl, $inherit, $prop, [System.Security.AccessControl.AccessControlType]::Allow)))
    $userRights = [System.Security.AccessControl.FileSystemRights]::ReadAndExecute -bor [System.Security.AccessControl.FileSystemRights]::Synchronize
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($userSid, $userRights, $inherit, $prop, [System.Security.AccessControl.AccessControlType]::Allow)))
    $acl.SetOwner($adminSid)
    Set-Acl -LiteralPath $target -AclObject $acl -ErrorAction Stop
}

function Test-UpdateDirectoryHasReparsePoint {
    param([string]$Path)
    $root = Normalize-AppDirectoryPath -Path $Path
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { return $false }
    $rootItem = Get-Item -LiteralPath $root -Force -ErrorAction Stop
    if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $true }
    $pending = New-Object System.Collections.Generic.Stack[string]
    $pending.Push($root)
    while ($pending.Count -gt 0) {
        $current = $pending.Pop()
        foreach ($child in @(Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop)) {
            if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $true }
            if ($child.PSIsContainer) { $pending.Push($child.FullName) }
        }
    }
    return $false
}

function Protect-UpdateDataDirectoryTree {
    param([string]$Path)
    $root = Normalize-AppDirectoryPath -Path $Path
    if (Test-AppPathHasReparsePoint -Path $root) {
        throw ((T '程序数据目录包含符号链接或目录联接，已停止使用: ') + $root)
    }
    if (Test-UpdateDirectoryHasReparsePoint -Path $root) {
        throw ((T '程序数据目录包含符号链接或目录联接，已停止使用: ') + $root)
    }
    $pending = New-Object System.Collections.Generic.Stack[string]
    $pending.Push($root)
    while ($pending.Count -gt 0) {
        $current = $pending.Pop()
        Set-UpdateDataDirectoryAcl -Path $current
        foreach ($child in @(Get-ChildItem -LiteralPath $current -Directory -Force -ErrorAction SilentlyContinue)) {
            if (-not $child.PSIsContainer) { continue }
            if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            $pending.Push($child.FullName)
        }
    }
}

function Update-UpdateDataDirectoryRuntime {
    param([string]$DataDir, [string]$LogDir)
    $script:DataDirAclHardenedFor = ''
    $normalized = Normalize-AppDirectoryPath -Path $DataDir
    $script:DataDir = $normalized
    $script:DataDirIsCustom = -not $normalized.Equals((Normalize-AppDirectoryPath -Path $script:DefaultDataDir), [System.StringComparison]::OrdinalIgnoreCase)
    $script:BackupFile = Join-Path $script:DataDir 'backup.json'
    $script:SettingsFile = Join-Path $script:DataDir 'settings.json'
    $script:HelperCopy = Join-Path $script:DataDir 'SystemTaskAction.ps1'
    $script:TaskRequest = Join-Path $script:DataDir 'task-request.json'
    $script:TaskResult = Join-Path $script:DataDir 'task-result.json'
    $script:UpdateModeMarker = Join-Path $script:DataDir 'update-mode.json'
    $script:DiscoveryFile = Join-Path $script:DataDir 'discovery.json'
    $script:DiscoveryCache = $null
    $script:DiscoveryCacheStamp = $null
    $script:DiscoveryCacheLoaded = $false
    if ($LogDir) {
        $script:LogDir = Normalize-AppDirectoryPath -Path $LogDir
        $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
    }
}

function Set-UpdateDataDirectory {
    param([string]$NewDir)
    if (-not (Enter-UpdateOperationLock -Kind 'data-directory')) { throw (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。') }
    $settingsLockHeld = $false
    try {
        if (Test-UpdateModeActive) { throw (T '当前处于更新会话中，无法更改程序数据目录或日志位置。') }
        # Migration reads/writes settings and swaps the active data directory. Serialize it with
        # ordinary settings saves using the fixed order operation lock -> settings lock.
        if (-not (Enter-UpdateSettingsLock)) { throw (T '无法获取设置写入锁。') }
        $settingsLockHeld = $true
        return (Move-UpdateDataDirectoryInternal -NewDir $NewDir)
    } finally {
        if ($settingsLockHeld) { Exit-UpdateSettingsLock }
        Exit-UpdateOperationLock
    }
}

function Move-UpdateDataDirectoryInternal {
    param([string]$NewDir)
    if (-not (Test-IsAdministrator)) { throw (T '需要管理员权限才能更改程序数据目录。') }
    if ([string]::IsNullOrWhiteSpace($NewDir)) { throw (T '数据目录不能为空。') }
    $requested = $NewDir.Trim()
    if ($requested -notmatch '^[A-Za-z]:[\\/]') { throw (T '数据目录必须是本地固定磁盘上的绝对路径。') }
    $oldDataDir = Normalize-AppDirectoryPath -Path $script:DataDir
    $target = Normalize-AppDirectoryPath -Path $requested
    $defaultDir = Normalize-AppDirectoryPath -Path $script:DefaultDataDir
    $oldIsDefault = $oldDataDir.Equals($defaultDir, [System.StringComparison]::OrdinalIgnoreCase)
    $targetIsDefault = $target.Equals($defaultDir, [System.StringComparison]::OrdinalIgnoreCase)
    if ($target.Equals($oldDataDir, [System.StringComparison]::OrdinalIgnoreCase)) { throw (T '新目录与当前程序数据目录相同。') }
    if ($target.Length -gt 200) { throw (T '数据目录路径过长，请使用更短的本机路径。') }
    if (-not (Test-Path -LiteralPath $oldDataDir -PathType Container)) { throw ((T '当前程序数据目录不存在: ') + $oldDataDir) }
    if (Test-UpdateDirectoryHasReparsePoint -Path $oldDataDir) { throw ((T '程序数据目录包含符号链接或目录联接，无法安全迁移: ') + $oldDataDir) }
    if ((Test-UpdatePathUnder -Path $target -Root $oldDataDir) -or (Test-UpdatePathUnder -Path $oldDataDir -Root $target)) { throw (T '新目录不能位于当前数据目录内，也不能包含当前数据目录。') }
    $trustedWindowsRoot = ''
    $trustedProgramFiles = ''
    $trustedProgramFilesX86 = ''
    try { $trustedWindowsRoot = Split-Path -Parent ([Environment]::SystemDirectory) } catch { }
    try { $trustedProgramFiles = [Environment]::GetFolderPath('ProgramFiles') } catch { }
    try { $trustedProgramFilesX86 = [Environment]::GetFolderPath('ProgramFilesX86') } catch { }
    foreach ($forbidden in @($trustedWindowsRoot, $trustedProgramFiles, $trustedProgramFilesX86, $script:AppRoot)) {
        if ($forbidden -and (Test-UpdatePathUnder -Path $target -Root $forbidden)) { throw ((T '不能把数据目录放在系统或程序目录内: ') + $forbidden) }
    }
    # Migration must accept exactly the paths the pointer loader will later trust. Owner is
    # skipped here because the target is often a user-created empty folder; Set-UpdateDataDirectoryAcl
    # assigns it to Administrators before the pointer is written.
    if (-not $targetIsDefault -and -not (Test-AppDataPointerPathAllowed -Path $target -SkipOwnerCheck)) {
        throw ((T '目标文件夹不能作为程序数据目录: ') + $target)
    }
    $targetRoot = [IO.Path]::GetPathRoot($target)
    if (-not $targetRoot -or $targetRoot.Equals($target, [System.StringComparison]::OrdinalIgnoreCase)) { throw (T '不能把磁盘根目录本身作为数据目录，请选择一个文件夹。') }
    try {
        $targetDrive = New-Object System.IO.DriveInfo($targetRoot)
    } catch {
        throw ((T '无法读取目标磁盘信息: ') + $_.Exception.Message)
    }
    if ($targetDrive.DriveType -ne [System.IO.DriveType]::Fixed) { throw (T '数据目录只能放在本地固定磁盘上（不能是网络盘、移动盘或光盘）。') }
    if (@('NTFS', 'ReFS') -notcontains $targetDrive.DriveFormat) { throw ((T '目标磁盘文件系统必须是 NTFS 或 ReFS，当前为 ') + $targetDrive.DriveFormat) }
    $targetExists = Test-Path -LiteralPath $target
    $targetWasCreated = $false
    if ($targetExists) {
        $existingTarget = Get-Item -LiteralPath $target -Force -ErrorAction Stop
        if (-not $existingTarget.PSIsContainer) { throw ((T '目标路径不是文件夹: ') + $target) }
        if (($existingTarget.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw (T '目标文件夹不能是符号链接或目录联接。') }
        if (Test-UpdateDirectoryHasReparsePoint -Path $target) { throw (T '目标文件夹包含符号链接或目录联接。') }
        $entries = @(Get-ChildItem -LiteralPath $target -Force -ErrorAction Stop)
        if ($targetIsDefault) {
            $pointerLeaf = Split-Path -Leaf $script:DataDirPointerFile
            $unexpected = @($entries | Where-Object { -not ((-not $_.PSIsContainer) -and $_.Name.Equals($pointerLeaf, [System.StringComparison]::OrdinalIgnoreCase)) })
            if ($unexpected.Count -gt 0) { throw (T '默认数据目录中仍有其他文件，无法恢复默认数据目录；请先手动清理旧数据。') }
        } elseif ($entries.Count -gt 0) {
            throw (T '目标文件夹必须为空，请新建一个空文件夹后再选择。')
        }
    }
    $sourceItems = @(Get-ChildItem -LiteralPath $oldDataDir -Force -ErrorAction Stop)
    $sourceEntries = New-Object System.Collections.ArrayList
    foreach ($item in $sourceItems) {
        if ((-not $item.PSIsContainer) -and $item.FullName.Equals($script:DataDirPointerFile, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        [void]$sourceEntries.Add($item)
        if ($item.PSIsContainer) {
            foreach ($child in @(Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop)) { [void]$sourceEntries.Add($child) }
        }
    }
    if ($targetIsDefault -and -not $oldIsDefault) {
        $nameConflict = @($sourceItems | Where-Object { $_.Name.Equals((Split-Path -Leaf $script:DataDirPointerFile), [System.StringComparison]::OrdinalIgnoreCase) })
        if ($nameConflict.Count -gt 0) { throw (T '当前数据目录中有名为 data-dir.json 的文件或文件夹，与默认位置的引导指针文件冲突；请先重命名后再恢复默认目录。') }
    }
    $sourceBytes = [long]0
    foreach ($entry in $sourceEntries) { if (-not $entry.PSIsContainer) { $sourceBytes += [long]$entry.Length } }
    if ($targetDrive.AvailableFreeSpace -lt ($sourceBytes + 16MB)) { throw (T '目标磁盘剩余空间不足，无法完整复制数据目录。') }

    $currentSettings = Read-AppSettings
    $oldLogDir = $oldDataDir
    if ($currentSettings -and $currentSettings.LogDir) { $oldLogDir = Normalize-AppDirectoryPath -Path ([string]$currentSettings.LogDir) }
    $newLogDir = $oldLogDir
    if ($oldLogDir.Equals($oldDataDir, [System.StringComparison]::OrdinalIgnoreCase)) {
        $newLogDir = $target
    } elseif (Test-UpdatePathUnder -Path $oldLogDir -Root $oldDataDir) {
        $oldPrefix = $oldDataDir.TrimEnd('\') + '\'
        $suffix = $oldLogDir.Substring($oldPrefix.Length)
        $newLogDir = Normalize-AppDirectoryPath -Path (Join-Path $target $suffix)
    }
    $logMoved = -not $oldLogDir.Equals($newLogDir, [System.StringComparison]::OrdinalIgnoreCase)

    $launcherLocation = 'none'
    $launcherDetectionError = ''
    try { $launcherLocation = [string](Get-UpdateDesktopLauncherLocation) } catch { $launcherDetectionError = $_.Exception.Message }
    if (-not $launcherLocation) { $launcherLocation = 'none' }

    $pointerCommitted = $false
    try {
        if (-not $targetExists) {
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            $targetWasCreated = $true
            $targetExists = $true
        }
        if (-not $targetIsDefault) {
            Set-UpdateDataDirectoryAcl -Path $target
            $probe = Join-Path $target ('.write-probe-' + [guid]::NewGuid().ToString('N'))
            [IO.File]::WriteAllText($probe, 'ok', (New-Object System.Text.UTF8Encoding($false)))
            Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        }
        foreach ($item in $sourceItems) {
            if ((-not $item.PSIsContainer) -and $item.FullName.Equals($script:DataDirPointerFile, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
            Copy-Item -LiteralPath $item.FullName -Destination (Join-Path $target $item.Name) -Recurse -Force -ErrorAction Stop
        }
        foreach ($entry in $sourceEntries) {
            $relative = $entry.FullName.Substring($oldDataDir.Length).TrimStart('\')
            $dest = Join-Path $target $relative
            if ($entry.PSIsContainer) {
                if (-not (Test-Path -LiteralPath $dest -PathType Container)) { throw ((T '复制校验失败，缺少文件夹: ') + $relative) }
            } else {
                if (-not (Test-Path -LiteralPath $dest -PathType Leaf)) { throw ((T '复制校验失败，缺少文件: ') + $relative) }
                if (-not $entry.Name.Equals('update-lock.log', [System.StringComparison]::OrdinalIgnoreCase)) {
                    $destLength = (Get-Item -LiteralPath $dest -Force).Length
                    if ([long]$destLength -ne [long]$entry.Length) { throw ((T '复制校验失败，文件大小不一致: ') + $relative) }
                }
            }
        }
        foreach ($keyName in @('backup.json', 'settings.json', 'discovery.json')) {
            $sourceKey = Join-Path $oldDataDir $keyName
            if (Test-Path -LiteralPath $sourceKey -PathType Leaf) {
                $destKey = Join-Path $target $keyName
                if (-not (Test-Path -LiteralPath $destKey -PathType Leaf)) { throw ((T '复制校验失败，缺少关键文件: ') + $keyName) }
                $sourceHash = (Get-FileHash -LiteralPath $sourceKey -Algorithm SHA256).Hash
                $destHash = (Get-FileHash -LiteralPath $destKey -Algorithm SHA256).Hash
                if ($sourceHash -ne $destHash) { throw ((T '复制校验失败，关键文件哈希不一致: ') + $keyName) }
            }
        }
        $currentSettings.LogDir = $newLogDir
        $settingsJson = $currentSettings | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText((Join-Path $target 'settings.json'), $settingsJson, (New-Object System.Text.UTF8Encoding($false)))
        if ($targetIsDefault) {
            Remove-UpdateDataDirectoryPointer
        } else {
            Write-UpdateDataDirectoryPointer -DataDir $target
        }
        $pointerCommitted = $true
    } catch {
        if (-not $pointerCommitted) {
            try {
                if (Test-Path -LiteralPath $target -PathType Container) {
                    foreach ($entry in @(Get-ChildItem -LiteralPath $target -Force -ErrorAction SilentlyContinue)) {
                        if ($targetIsDefault -and $entry.FullName.Equals($script:DataDirPointerFile, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
                        Remove-Item -LiteralPath $entry.FullName -Recurse -Force -ErrorAction SilentlyContinue
                    }
                    if ($targetWasCreated) {
                        $remaining = @(Get-ChildItem -LiteralPath $target -Force -ErrorAction SilentlyContinue)
                        if ($remaining.Count -eq 0) { Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue }
                    }
                }
            } catch { }
        }
        throw
    }

    Update-UpdateDataDirectoryRuntime -DataDir $target -LogDir $newLogDir
    $launcherUpdated = $false
    $launcherError = $launcherDetectionError
    if (-not $launcherDetectionError -and ($launcherLocation -ne 'none')) {
        try {
            Set-UpdateDesktopLauncher -Location $launcherLocation
            $launcherUpdated = $true
        } catch {
            $launcherError = $_.Exception.Message
        }
    }
    $oldDataRemoved = $false
    $oldDataRetainedReason = ''
    if ($launcherDetectionError) {
        $oldDataRetainedReason = (T '无法检测桌面启动器: ') + $launcherDetectionError
    } elseif (($launcherLocation -ne 'none') -and -not $launcherUpdated) {
        $oldDataRetainedReason = (T '无法更新桌面启动器图标: ') + $launcherError
    } else {
        try {
            if ($oldIsDefault) {
                foreach ($entry in @(Get-ChildItem -LiteralPath $oldDataDir -Force -ErrorAction Stop)) {
                    if ($entry.FullName.Equals($script:DataDirPointerFile, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
                    Remove-Item -LiteralPath $entry.FullName -Recurse -Force -ErrorAction Stop
                }
            } else {
                Remove-Item -LiteralPath $oldDataDir -Recurse -Force -ErrorAction Stop
            }
            $oldDataRemoved = $true
        } catch {
            $oldDataRetainedReason = (T '旧数据目录清理失败: ') + $_.Exception.Message
        }
    }
    $result = [pscustomobject]@{
        OldDataDir = $oldDataDir
        NewDataDir = $target
        DefaultDataDir = $defaultDir
        IsCustom = -not $targetIsDefault
        LogDir = $newLogDir
        LogMoved = $logMoved
        LauncherLocation = $launcherLocation
        LauncherUpdated = $launcherUpdated
        LauncherError = $launcherError
        OldDataRemoved = $oldDataRemoved
        OldDataRetainedReason = $oldDataRetainedReason
        PointerFile = $script:DataDirPointerFile
        ChangedAt = (Get-Date).ToString('o')
    }
    if ($oldDataRetainedReason) {
        Write-AppLog ((T '数据目录已切换为 ') + $target + (T '，但旧数据目录未清理: ') + $oldDataRetainedReason) 'WARN'
    } else {
        Write-AppLog ((T '程序数据目录已更改: ') + $oldDataDir + ' -> ' + $target) 'OK'
    }
    return $result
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
        $bomLength = 0
        try {
            $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            try {
                $probe = New-Object byte[] 3
                if ($fs.Read($probe, 0, 3) -eq 3 -and $probe[0] -eq 0xEF -and $probe[1] -eq 0xBB -and $probe[2] -eq 0xBF) { $bomLength = 3 }
            } finally { $fs.Dispose() }
        } catch { }
        $earliest = $null
        $enc = New-Object System.Text.UTF8Encoding($false)
        $currentBucket = 'Info'
        $firstBucket = ''
        foreach ($line in [IO.File]::ReadLines($Path, [Text.Encoding]::UTF8)) {
            $text = [string]$line
            $lineBytes = [long]$enc.GetByteCount($text) + 2
            $timestampMatch = [regex]::Match($text, '^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})\] \[(INFO|OK|WARN|ERROR)\]')
            if ($timestampMatch.Success) {
                $level = $timestampMatch.Groups[2].Value
                if ($level -eq 'ERROR') { $currentBucket = 'Error'; $result.ErrorCount++ }
                elseif ($level -eq 'WARN') { $currentBucket = 'Warn'; $result.WarnCount++ }
                else { $currentBucket = 'Info'; $result.InfoCount++ }
                if (-not $firstBucket) { $firstBucket = $currentBucket }
                try {
                    $dt = [datetime]::ParseExact($timestampMatch.Groups[1].Value, 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
                    if (-not $earliest -or $dt -lt $earliest) { $earliest = $dt }
                } catch { }
            } else {
                if (-not $firstBucket) { $firstBucket = $currentBucket }
            }
            switch ($currentBucket) {
                'Error' { $result.ErrorBytes += $lineBytes }
                'Warn' { $result.WarnBytes += $lineBytes }
                default { $result.InfoBytes += $lineBytes }
            }
        }
        if ($bomLength -gt 0) {
            if (-not $firstBucket) { $firstBucket = 'Info' }
            switch ($firstBucket) {
                'Error' { $result.ErrorBytes += $bomLength }
                'Warn' { $result.WarnBytes += $bomLength }
                default { $result.InfoBytes += $bomLength }
            }
        }
        $classifiedBytes = [long]$result.InfoBytes + [long]$result.WarnBytes + [long]$result.ErrorBytes
        $difference = [long]$result.TotalBytes - $classifiedBytes
        if ($difference -ne 0) {
            if (-not $firstBucket) { $firstBucket = 'Info' }
            switch ($firstBucket) {
                'Error' { $result.ErrorBytes += $difference }
                'Warn' { $result.WarnBytes += $difference }
                default { $result.InfoBytes += $difference }
            }
        }
        $result.Earliest = $earliest
    } catch { $result.Error = [string]$_.Exception.Message }
    return $result
}

function Get-UpdateDesktopLauncherFolder {
    param([ValidateSet('currentUser', 'public')][string]$Location)
    if ($Location -eq 'public') {
        $folder = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)
    } else {
        $folder = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    }
    if (-not $folder) { throw ((T '无法确定桌面文件夹: ') + $Location) }
    return $folder
}

function Get-UpdateDesktopLauncherPath {
    param([ValidateSet('currentUser', 'public')][string]$Location)
    $folder = Get-UpdateDesktopLauncherFolder -Location $Location
    $preferred = Join-Path $folder 'WinUpdateLock.lnk'
    $legacy = Join-Path $folder 'Windows更新开关.lnk'
    # Keep an existing legacy Chinese-named launcher on locales where it works,
    # but create the ASCII name on fresh installs (WScript.Shell cannot save the
    # Chinese file name on non-Chinese ANSI code pages).
    if ((Test-Path -LiteralPath $legacy) -and -not (Test-Path -LiteralPath $preferred)) { return $legacy }
    return $preferred
}

function Get-UpdateLegacyDesktopLauncherPath {
    param([ValidateSet('currentUser', 'public')][string]$Location)
    return (Join-Path (Get-UpdateDesktopLauncherFolder -Location $Location) 'Windows更新开关.lnk')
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

function Test-UpdateDesktopLauncherAtLocationOwned {
    param([ValidateSet('currentUser', 'public')][string]$Location)
    foreach ($p in @((Get-UpdateDesktopLauncherPath -Location $Location), (Get-UpdateLegacyDesktopLauncherPath -Location $Location))) {
        if (Test-UpdateDesktopLauncherOwned -Path $p) { return $true }
    }
    return $false
}

function Get-UpdateDesktopLauncherLocation {
    if (Test-UpdateDesktopLauncherAtLocationOwned -Location 'currentUser') { return 'currentUser' }
    if (Test-UpdateDesktopLauncherAtLocationOwned -Location 'public') { return 'public' }
    return 'none'
}

function Set-UpdateDesktopLauncher {
    param([ValidateSet('none', 'currentUser', 'public')][string]$Location)
    $current = Get-UpdateDesktopLauncherPath -Location 'currentUser'
    $public = Get-UpdateDesktopLauncherPath -Location 'public'
    $currentLegacy = Get-UpdateLegacyDesktopLauncherPath -Location 'currentUser'
    $publicLegacy = Get-UpdateLegacyDesktopLauncherPath -Location 'public'
    $paths = @($current, $public, $currentLegacy, $publicLegacy) | Select-Object -Unique
    $targetPath = $current
    if ($Location -eq 'public') { $targetPath = $public }
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) {
            if (Test-UpdateDesktopLauncherOwned -Path $p) {
                Remove-Item -LiteralPath $p -Force -ErrorAction Stop
            } elseif ($Location -ne 'none' -and $p.Equals($targetPath, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw ((T '目标位置存在不是本程序创建的快捷方式: ') + $p)
            }
        }
    }
    if ($Location -eq 'none') {
        Write-AppLog (T '已移除桌面启动器。')
        return
    }
    $folder = Split-Path -Parent $targetPath
    if (-not (Test-Path -LiteralPath $folder)) { throw ((T '桌面目录不存在: ') + $folder) }
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($targetPath)
    $shortcut.TargetPath = $script:PowerShellExePath
    $shortcut.Arguments = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $script:AppRoot 'UpdateLock.GUI.ps1') + '"'
    $shortcut.WorkingDirectory = $script:AppRoot
    $sourceIcon = Join-Path $script:AppRoot 'assets\win-updatelock.ico'
    if (Test-Path -LiteralPath $sourceIcon) {
        Initialize-AppData
        $launcherIcon = Join-Path $script:DataDir 'win-updatelock.ico'
        Copy-Item -LiteralPath $sourceIcon -Destination $launcherIcon -Force -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $launcherIcon)) { throw (T '复制桌面启动器图标失败。') }
        $shortcut.IconLocation = ($launcherIcon + ',0')
    }
    $shortcut.Description = (T 'WinUpdateLock - 默认锁定 Windows 更新，想更新时点一下（图形界面）')
    $shortcut.Save()
    if (-not (Test-Path -LiteralPath $targetPath)) { throw (T '创建桌面启动器后未找到快捷方式文件。') }
    Write-AppLog ((T '已创建桌面启动器: ') + $targetPath)
}

function Invoke-UpdateFirstRunActions {
    param(
        [bool]$LockUpdate,
        [bool]$CreateDesktopShortcut,
        [bool]$EnableStartup
    )
    $result = [ordered]@{
        LockRequested = [bool]$LockUpdate
        Locked = $false
        LockState = ''
        LockError = ''
        DesktopRequested = [bool]$CreateDesktopShortcut
        DesktopCreated = $false
        DesktopPath = ''
        DesktopError = ''
        StartupRequested = [bool]$EnableStartup
        StartupEnabled = $false
        StartupError = ''
    }
    if ($CreateDesktopShortcut) {
        try {
            Set-UpdateDesktopLauncher -Location 'currentUser'
            $result.DesktopCreated = $true
            try { $result.DesktopPath = [string](Get-UpdateDesktopLauncherPath -Location 'currentUser') } catch { }
        } catch { $result.DesktopError = [string]$_.Exception.Message }
    }
    if ($EnableStartup) {
        try {
            Enable-UpdateStartup
            if (Test-UpdateStartupEnabled) { $result.StartupEnabled = $true }
            else { $result.StartupError = (T '登录启动任务未创建成功。') }
        } catch { $result.StartupError = [string]$_.Exception.Message }
    }
    if ($LockUpdate) {
        try { Invoke-Lock } catch { $result.LockError = [string]$_.Exception.Message }
    }
    try { $result.LockState = [string](Get-OverallState) } catch { $result.LockState = 'Unknown' }
    $result.Locked = ($result.LockState -eq 'Locked')
    if ($LockUpdate -and -not $result.Locked -and -not $result.LockError) {
        $result.LockError = (T '锁定后状态不是已锁定: ') + $result.LockState
    }
    return [pscustomobject]$result
}

function Test-UpdateStartupEnabled {
    return [bool](Test-ScheduledTaskExists -TaskName $script:StartupTaskName)
}

function Enable-UpdateStartup {
    $scriptFile = Join-Path $script:AppRoot 'UpdateLock.GUI.ps1'
    if (-not (Test-Path -LiteralPath $scriptFile)) { throw (T '找不到 UpdateLock.GUI.ps1。') }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $argLine = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $scriptFile + '" -Hidden'
    $action = New-ScheduledTaskAction -Execute $script:PowerShellExePath -Argument $argLine
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $script:StartupTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Write-AppLog (T '已开启登录 Windows 时启动到托盘。')
}

function Disable-UpdateStartup {
    $task = Get-ScheduledTask -TaskName $script:StartupTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $script:StartupTaskName -Confirm:$false -ErrorAction Stop
            Write-AppLog (T '已关闭登录 Windows 时启动。')
        } catch {
            throw ((T '关闭登录启动任务失败: ') + $_.Exception.Message)
        }
    }
}

function Test-UpdateReminderEnabled {
    return [bool](Test-ScheduledTaskExists -TaskName $script:ReminderTaskName)
}

function Enable-UpdateReminder {
    param([int]$DayOfMonth = 1, [string]$Time = '10:00')
    $scriptFile = Join-Path $script:AppRoot 'UpdateLock.Reminder.ps1'
    if (-not (Test-Path -LiteralPath $scriptFile)) { throw (T '找不到 UpdateLock.Reminder.ps1。') }
    if ($DayOfMonth -lt 1 -or $DayOfMonth -gt 28) { throw (T '每月提醒日期必须在 1-28 之间。') }
    $normalizedTime = ConvertTo-UpdateReminderTime -Time $Time
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $schArgs = @('/Create', '/TN', $script:ReminderTaskName, '/TR', ([IO.Path]::Combine([Environment]::SystemDirectory, 'cmd.exe') + ' /c exit'), '/SC', 'MONTHLY', '/D', [string]$DayOfMonth, '/ST', $normalizedTime, '/RL', 'HIGHEST', '/RU', $user, '/IT', '/F')
    $schtasksExe = [IO.Path]::Combine([Environment]::SystemDirectory, 'schtasks.exe')
    $out = & $schtasksExe @schArgs 2>&1
    if ($LASTEXITCODE -ne 0) { throw ((T '创建每月提醒计划任务失败: ') + ($out -join ' ')) }
    try {
        $argLine = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $scriptFile + '"'
        $action = New-ScheduledTaskAction -Execute $script:PowerShellExePath -Argument $argLine
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
        Set-ScheduledTask -TaskName $script:ReminderTaskName -Action $action -Settings $settings -ErrorAction Stop | Out-Null
    } catch {
        try { Unregister-ScheduledTask -TaskName $script:ReminderTaskName -Confirm:$false -ErrorAction SilentlyContinue } catch { }
        throw ((T '设置每月提醒计划任务失败: ') + $_.Exception.Message)
    }
    Write-AppLog ((T '已开启每月更新提醒（每月 ') + $DayOfMonth + (T ' 日 ') + $normalizedTime + (T '）。'))
}

function Disable-UpdateReminder {
    $task = Get-ScheduledTask -TaskName $script:ReminderTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $script:ReminderTaskName -Confirm:$false -ErrorAction Stop
            Write-AppLog (T '已关闭每月更新提醒。')
        } catch {
            throw ((T '关闭每月提醒计划任务失败: ') + $_.Exception.Message)
        }
    }
}

function Read-Backup {
    if (-not (Test-Path -LiteralPath $script:BackupFile)) { return $null }
    if (-not (Test-AppTrustedPathOwner -Path $script:BackupFile)) {
        Write-AppLog (T '备份文件所有者不可信，已忽略。') 'WARN'
        return $null
    }
    try {
        return (Get-Content -LiteralPath $script:BackupFile -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        Write-AppLog ((T '读取备份失败: ') + $_.Exception.Message) 'WARN'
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
    try {
        foreach ($prop in $Backup.Services.PSObject.Properties) {
            if (-not $Backup.Acl.PSObject.Properties[$prop.Name]) { return $false }
            $svcInfo = $prop.Value
            if (-not $svcInfo -or -not $svcInfo.PSObject.Properties['Start'] -or -not $svcInfo.PSObject.Properties['Running']) { return $false }
        }
    } catch { return $false }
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
    Remove-UpdateUnsafeDataFile -Path $script:BackupFile
    $json = $Snapshot | ConvertTo-Json -Depth 8
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $temp = $script:BackupFile + '.tmp-' + [guid]::NewGuid().ToString('N')
    $backupTemp = $script:BackupFile + '.bak-' + [guid]::NewGuid().ToString('N')
    try {
        [IO.File]::WriteAllText($temp, $json, $utf8)
        if (Test-Path -LiteralPath $script:BackupFile) {
            [IO.File]::Replace($temp, $script:BackupFile, $backupTemp)
        } else {
            [IO.File]::Move($temp, $script:BackupFile)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $backupTemp) { Remove-Item -LiteralPath $backupTemp -Force -ErrorAction SilentlyContinue }
    }
}

function Merge-UpdateTargetsIntoBackup {
    param($Backup, $Discovery = $null)
    if (-not $Backup) { return $false }
    $changed = $false
    foreach ($n in @(Get-UpdateServiceTargets -Discovery $Discovery)) {
        if (-not $Backup.Services.PSObject.Properties[$n]) {
            $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
            $start = Get-ServiceStartNumber -Name $n
            if ($null -eq $start) { $start = Get-ServiceDefaultStartNumber -Name $n }
            $Backup.Services | Add-Member -NotePropertyName $n -NotePropertyValue ([pscustomobject]@{ Start = [int]$start; Running = [bool]($svc -and $svc.Status -eq 'Running') }) -Force
            $changed = $true
        }
        if (-not $Backup.Acl.PSObject.Properties[$n]) {
            $sddl = $null
            try { $sddl = Get-ServiceKeyDaclSddl -Name $n } catch { $sddl = $null }
            $Backup.Acl | Add-Member -NotePropertyName $n -NotePropertyValue ([string]$sddl) -Force
            $changed = $true
        }
    }
    $taskList = New-Object System.Collections.Generic.List[object]
    $taskSeen = @{}
    foreach ($t in @($Backup.Tasks)) {
        if (-not $t) { continue }
        $path = [string]$t.TaskPath
        if ($path -and -not $path.EndsWith('\')) { $path += '\' }
        $name = [string]$t.TaskName
        if (-not $name) { continue }
        $key = ($path + $name).ToLowerInvariant()
        if ($taskSeen.ContainsKey($key)) { continue }
        $taskSeen[$key] = $true
        $taskList.Add([pscustomobject]@{ TaskPath = $path; TaskName = $name; State = [string]$t.State })
    }
    $currentTasks = Get-TaskSnapshot -Discovery $Discovery
    if ($currentTasks) {
        foreach ($t in $currentTasks) {
            if (-not $t) { continue }
            $path = [string]$t.TaskPath
            if ($path -and -not $path.EndsWith('\')) { $path += '\' }
            $name = [string]$t.TaskName
            if (-not $name) { continue }
            $key = ($path + $name).ToLowerInvariant()
            if ($taskSeen.ContainsKey($key)) { continue }
            $taskSeen[$key] = $true
            $taskList.Add([pscustomobject]@{ TaskPath = $path; TaskName = $name; State = [string]$t.State })
            $changed = $true
        }
    }
    if ($changed) {
        $Backup.Tasks = $taskList.ToArray()
        try { $Backup | Add-Member -NotePropertyName 'ExtendedAt' -NotePropertyValue ((Get-Date).ToString('o')) -Force } catch { }
        Save-Backup -Snapshot $Backup
    }
    return $changed
}

function Write-Get-Status {
    param($Discovery = $null)
    $state = Get-OverallState -Discovery $Discovery
    $stateText = switch ($state) {
        'Locked' { (T '已锁定（Windows 更新已停用）') }
        'Unlocked' { (T '未锁定（Windows 更新正常功能）') }
        default { (T '混合状态（部分锁定，建议重新执行上锁）') }
    }
    Write-AppLog ((T '当前状态: ') + $stateText)
    $serviceNames = @(Get-UpdateServiceTargets -Discovery $Discovery)
    foreach ($n in $serviceNames) {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        $regStart = Get-ServiceStartNumber -Name $n
        $aclLocked = Test-ServiceKeyAclLocked -Name $n
        Write-Host ("  " + $n + ": Status=" + $svc.Status + " StartType=" + $svc.StartType + " RegStart=" + $regStart + " AclLocked=" + $aclLocked)
    }
    $tasks = Get-TaskSnapshot -Discovery $Discovery
    $disabled = @($tasks | Where-Object { $_.State -eq 'Disabled' }).Count
    $enabled = @($tasks | Where-Object { $_.State -ne 'Disabled' }).Count
    Write-Host ((T '  更新计划任务: 共 ') + $tasks.Count + (T ' 项，可用/就绪=') + $enabled + (T '，禁用=') + $disabled)
    $polRoot = Get-ItemProperty -Path $script:PolicyRoot -ErrorAction SilentlyContinue
    $polAu = Get-ItemProperty -Path $script:PolicyAu -ErrorAction SilentlyContinue
    Write-Host ((T '  策略: DisableWindowsUpdateAccess=') + $polRoot.DisableWindowsUpdateAccess + " SetDisableUXWUAccess=" + $polRoot.SetDisableUXWUAccess + " NoAutoUpdate=" + $polAu.NoAutoUpdate)
    if (Test-UpdateModeActive) { Write-Host (T '  更新模式: 是（自动更新任务/策略保持关闭，更新结束后保留原备份）') }
    $backup = Read-Backup
    if ($backup) {
        Write-Host ((T '  备份: 存在（') + $backup.CreatedAt + (T '，服务启动值/任务状态/策略/DACL 已记录）'))
    } else {
        Write-Host (T '  备份: 不存在（解锁时将使用 Windows 默认值）')
    }
    Write-Host ((T '  日志: ') + $script:LogFile)
}

function Register-UpdateWatchdog {
    param([int]$Minutes = $script:UpdateWatchdogMinutes)
    if ($Minutes -lt 1) { $Minutes = 1 }
    $cli = Join-Path $PSScriptRoot 'UpdateLock.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $cli + '" -Action autolock -NoPause'
    $action = New-ScheduledTaskAction -Execute $script:PowerShellExePath -Argument $argLine -WorkingDirectory $PSScriptRoot
    # After the initial timeout, retry every five minutes for up to 24 hours. A one-shot
    # watchdog would be permanently lost if enumeration/owner/ACL checks made autolock fail.
    $trigger = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes($Minutes)) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Hours 24)
    $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $script:AutoRelockTaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Write-AppLog ((T '更新超时守护已设置: ') + $Minutes + (T ' 分钟后自动上锁。'))
}

function Remove-UpdateWatchdog {
    $task = Get-ScheduledTask -TaskName $script:AutoRelockTaskName -ErrorAction SilentlyContinue
    if ($task) {
        try {
            Unregister-ScheduledTask -TaskName $script:AutoRelockTaskName -Confirm:$false -ErrorAction Stop
            Write-AppLog (T '已取消更新超时守护。')
        } catch {
            Write-AppLog ((T '取消更新超时守护失败: ') + $_.Exception.Message) 'WARN'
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
        throw ((T '无法读取 CHANGELOG.md: ') + $_.Exception.Message)
    }
    $lines = $raw -split "\r?\n"
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match ('^##\s+v?' + [regex]::Escape($version) + '(?:\s|[（(]|$)')) { $start = $i; break }
    }
    if ($start -lt 0) { throw ((T 'CHANGELOG.md 中没有 v') + $version + (T ' 的更新内容。')) }
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^##\s+') { break }
        if ($line -match '^###\s+(.+)$') { $out.Add((T '【') + $Matches[1].Trim() + (T '】')); continue }
        if ($line -match '^####\s+(.+)$') { $out.Add((T '【') + $Matches[1].Trim() + (T '】')); continue }
        if ($line -match '^(\s*)-\s+(.+)$') { $out.Add($Matches[1] + '• ' + $Matches[2]); continue }
        $out.Add($line)
    }
    $result = ($out -join [Environment]::NewLine).Trim()
    if (-not $result) { throw ((T 'CHANGELOG.md 中的 v') + $version + (T ' 更新内容为空。')) }
    return $result
}

# --- Ed25519 C# source (lazy Add-Type) ---
$script:UpdateEd25519TypeSource = @'
using System;
using System.Numerics;
using System.Security.Cryptography;

namespace WulEd25519
{
    public static class Verifier
    {
        private static readonly BigInteger P = BigInteger.Pow(2, 255) - 19;
        private static readonly BigInteger Order = BigInteger.Pow(2, 252) + BigInteger.Parse("27742317777372353535851937790883648493");
        private static readonly BigInteger D = Mod(-121665 * Inv(121666));
        private static readonly BigInteger SqrtM1 = BigInteger.ModPow(2, (P - 1) / 4, P);

        private sealed class Point
        {
            public BigInteger X;
            public BigInteger Y;
            public BigInteger Z;
            public BigInteger T;
        }

        private static BigInteger Mod(BigInteger x)
        {
            x %= P;
            if (x < 0) x += P;
            return x;
        }

        private static BigInteger Inv(BigInteger x)
        {
            x = Mod(x);
            if (x.IsZero) return BigInteger.Zero;
            return BigInteger.ModPow(x, P - 2, P);
        }

        private static BigInteger FromLittle(byte[] b)
        {
            byte[] le = new byte[b.Length + 1];
            Array.Copy(b, le, b.Length);
            return new BigInteger(le);
        }

        private static Point Identity()
        {
            Point r = new Point();
            r.X = BigInteger.Zero; r.Y = BigInteger.One; r.Z = BigInteger.One; r.T = BigInteger.Zero;
            return r;
        }

        private static Point BasePoint()
        {
            Point r = new Point();
            r.X = BigInteger.Parse("15112221349535400772501151409588531511454012693041857206046113283949847762202");
            r.Y = BigInteger.Parse("46316835694926478169428394003475163141307993866256225615783033603165251855960");
            r.Z = BigInteger.One;
            r.T = Mod(r.X * r.Y);
            return r;
        }

        private static Point Add(Point p, Point q)
        {
            BigInteger a = Mod((p.Y - p.X) * (q.Y - q.X));
            BigInteger b = Mod((p.Y + p.X) * (q.Y + q.X));
            BigInteger c = Mod(p.T * 2 * D * q.T);
            BigInteger dd = Mod(p.Z * 2 * q.Z);
            BigInteger e = Mod(b - a);
            BigInteger f = Mod(dd - c);
            BigInteger g = Mod(dd + c);
            BigInteger h = Mod(b + a);
            Point r = new Point();
            r.X = Mod(e * f);
            r.Y = Mod(g * h);
            r.T = Mod(e * h);
            r.Z = Mod(f * g);
            return r;
        }

        private static Point Mul(BigInteger s, Point p)
        {
            Point r = Identity();
            Point q = p;
            while (s > 0)
            {
                if ((s & 1) == 1) r = Add(r, q);
                q = Add(q, q);
                s >>= 1;
            }
            return r;
        }

        private static bool Equal(Point p, Point q)
        {
            return Mod(p.X * q.Z - q.X * p.Z).IsZero && Mod(p.Y * q.Z - q.Y * p.Z).IsZero;
        }

        private static bool IsIdentity(Point p)
        {
            BigInteger z = Inv(p.Z);
            return Mod(p.X * z).IsZero && Mod(p.Y * z) == BigInteger.One;
        }

        private static bool IsSmallOrder(Point p)
        {
            return IsIdentity(Mul(new BigInteger(8), p));
        }

        private static bool Decode(byte[] bytes, out Point pt)
        {
            pt = null;
            if (bytes == null || bytes.Length != 32) return false;
            byte[] copy = (byte[])bytes.Clone();
            bool sign = (copy[31] & 0x80) != 0;
            copy[31] &= 0x7f;
            BigInteger y = FromLittle(copy);
            if (y >= P) return false;
            BigInteger y2 = Mod(y * y);
            BigInteger u = Mod(y2 - 1);
            BigInteger v = Mod(D * y2 + 1);
            if (v.IsZero) return false;
            BigInteger x2 = Mod(u * Inv(v));
            BigInteger x = BigInteger.ModPow(x2, (P + 3) / 8, P);
            if (Mod(x * x) != x2) x = Mod(x * SqrtM1);
            if (Mod(x * x) != x2) return false;
            if (x.IsZero && sign) return false;
            if (((x & 1) != 0) != sign) x = P - x;
            pt = new Point();
            pt.X = x; pt.Y = y; pt.Z = BigInteger.One; pt.T = Mod(x * y);
            return true;
        }

        public static bool Verify(byte[] publicKey, byte[] message, byte[] signature)
        {
            if (publicKey == null || publicKey.Length != 32) return false;
            if (signature == null || signature.Length != 64) return false;
            if (message == null) message = new byte[0];
            byte[] rBytes = new byte[32];
            byte[] sBytes = new byte[32];
            Array.Copy(signature, 0, rBytes, 0, 32);
            Array.Copy(signature, 32, sBytes, 0, 32);
            BigInteger s = FromLittle(sBytes);
            if (s >= Order) return false;
            Point a;
            Point rPoint;
            if (!Decode(publicKey, out a)) return false;
            if (!Decode(rBytes, out rPoint)) return false;
            if (IsSmallOrder(a) || IsSmallOrder(rPoint)) return false;
            byte[] input = new byte[64 + message.Length];
            Array.Copy(rBytes, 0, input, 0, 32);
            Array.Copy(publicKey, 0, input, 32, 32);
            Array.Copy(message, 0, input, 64, message.Length);
            byte[] hash;
            using (SHA512 sha = SHA512.Create())
            {
                hash = sha.ComputeHash(input);
            }
            BigInteger h = FromLittle(hash) % Order;
            Point lhs = Mul(s, BasePoint());
            Point rhs = Add(rPoint, Mul(h, a));
            return Equal(lhs, rhs);
        }
    }
}
'@

function Initialize-UpdateEd25519Verifier {
    if ('WulEd25519.Verifier' -as [type]) { return $true }
    Add-Type -ReferencedAssemblies 'System.Numerics' -TypeDefinition $script:UpdateEd25519TypeSource -ErrorAction Stop
    if (-not ('WulEd25519.Verifier' -as [type])) { throw 'Ed25519 verifier type unavailable' }
    return $true
}

function Test-UpdateEd25519Signature {
    param(
        [Parameter(Mandatory = $true)][string]$PublicKeyHex,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][AllowNull()][byte[]]$MessageBytes,
        [Parameter(Mandatory = $true)][string]$SignatureHex
    )
    try {
        if ($null -eq $MessageBytes) { $MessageBytes = New-Object byte[] 0 }
        $pubHex = [string]$PublicKeyHex
        $sigHex = [string]$SignatureHex
        if ($pubHex.Length -ne 64 -or $sigHex.Length -ne 128) { return $false }
        if ($pubHex -notmatch '^[0-9A-Fa-f]{64}\z' -or $sigHex -notmatch '^[0-9A-Fa-f]{128}\z') { return $false }
        [void](Initialize-UpdateEd25519Verifier)
        $pub = New-Object byte[] 32
        $sig = New-Object byte[] 64
        for ($i = 0; $i -lt 32; $i++) { $pub[$i] = [Convert]::ToByte($pubHex.Substring($i * 2, 2), 16) }
        for ($i = 0; $i -lt 64; $i++) { $sig[$i] = [Convert]::ToByte($sigHex.Substring($i * 2, 2), 16) }
        return [WulEd25519.Verifier]::Verify($pub, $MessageBytes, $sig)
    } catch { return $false }
}

function Get-UpdateSigningPublicKey {
    param([string]$KeyId)
    if ([string]::IsNullOrWhiteSpace($KeyId)) { return '' }
    foreach ($id in @($script:UpdateSigningPublicKeys.Keys)) {
        if ([string]$id -ceq $KeyId) { return [string]$script:UpdateSigningPublicKeys[$id] }
    }
    return ''
}

function Get-UpdateRemoteBytes {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [int]$MaxBytes = 1048576
    )
    if ($MaxBytes -lt 1) { $MaxBytes = 1 }
    $request = [System.Net.HttpWebRequest]::Create($Url)
    $request.Method = 'GET'
    $request.Timeout = 20000
    $request.ReadWriteTimeout = 20000
    $request.AllowAutoRedirect = $true
    $request.UserAgent = 'WinUpdateLock/' + $script:Version
    $response = $null
    try {
        $response = $request.GetResponse()
        if ($response.ContentLength -gt $MaxBytes) { throw (T '下载内容超过大小限制。') }
        $stream = $response.GetResponseStream()
        $memory = New-Object System.IO.MemoryStream
        try {
            $buffer = New-Object byte[] 16384
            while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                if (($memory.Length + $read) -gt $MaxBytes) { throw (T '下载内容超过大小限制。') }
                $memory.Write($buffer, 0, $read)
            }
            $bytes = $memory.ToArray()
            return ,$bytes
        } finally {
            $memory.Dispose()
            if ($stream) { $stream.Dispose() }
        }
    } finally {
        if ($response) { $response.Close() }
    }
}

function Get-AppReleaseCatalog {
    $url = 'https://api.github.com/repos/' + $script:AppRepositorySlug + '/releases?per_page=100'
    $headers = @{
        'User-Agent' = ('WinUpdateLock/' + $script:Version)
        'Accept' = 'application/vnd.github+json'
    }
    try {
        $response = Invoke-WebRequest -Uri $url -Headers $headers -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
    } catch {
        throw ((T '无法连接 GitHub 检查更新: ') + $_.Exception.Message)
    }
    try {
        $parsed = $response.Content | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw (T 'GitHub Release 数据格式无效。')
    }
    if ($null -eq $parsed) { throw (T 'GitHub Release 数据格式无效。') }
    return @($parsed)
}

function Select-LatestAppRelease {
    param([object[]]$Releases)
    $best = $null
    $bestCount = 0
    foreach ($release in @($Releases)) {
        if ($null -eq $release) { continue }
        $draft = $false
        $prerelease = $false
        $tagName = ''
        if ($release.PSObject.Properties['draft']) { $draft = [bool]$release.draft }
        if ($release.PSObject.Properties['prerelease']) { $prerelease = [bool]$release.prerelease }
        if ($release.PSObject.Properties['tag_name']) { $tagName = [string]$release.tag_name }
        if ($draft -or $prerelease) { continue }
        if ($tagName -cnotmatch '^v((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))\z') { continue }
        $versionText = $Matches[1]
        $ver = $null
        try { $ver = [version]$versionText } catch { continue }
        if ($null -eq $best -or $ver -gt $best.Version) {
            $best = [pscustomobject]@{ Version = $ver; VersionString = $versionText; Tag = $tagName; Release = $release }
            $bestCount = 1
        } elseif ($ver -eq $best.Version) {
            $bestCount++
        }
    }
    if ($null -eq $best) { throw (T '无法从 GitHub Release 中确定最新版本。') }
    if ($bestCount -gt 1) { throw ((T 'GitHub Release 中存在重复的版本: ') + $best.VersionString) }
    return $best
}

function ConvertTo-UpdateSignedManifest {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][byte[]]$ManifestBytes,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][byte[]]$SignatureBytes,
        [Parameter(Mandatory = $true)][string]$ExpectedVersion,
        [Parameter(Mandatory = $true)][string]$ExpectedTag,
        [long]$ExpectedAssetSize = -1
    )
    $utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
    if ($null -eq $SignatureBytes -or $SignatureBytes.Length -eq 0 -or $SignatureBytes.Length -gt 16384) {
        throw (T '更新清单签名文件无效。')
    }
    try { $signatureText = $utf8Strict.GetString($SignatureBytes) } catch { throw (T '更新清单签名文件无效。') }
    try { $envelope = $signatureText | ConvertFrom-Json -ErrorAction Stop } catch { throw (T '更新清单签名文件无效。') }
    if ($null -eq $envelope) { throw (T '更新清单签名文件无效。') }
    $envelopeNames = @($envelope.PSObject.Properties | ForEach-Object { [string]$_.Name })
    $requiredEnvelopeNames = @('format', 'algorithm', 'keyId', 'signature')
    if ($envelopeNames.Count -ne $requiredEnvelopeNames.Count) { throw (T '更新清单签名文件无效。') }
    foreach ($field in $requiredEnvelopeNames) {
        if ($envelopeNames -cnotcontains $field) { throw (T '更新清单签名文件无效。') }
    }
    if (($envelope.format -isnot [int]) -or ([int]$envelope.format -ne 1)) { throw (T '更新清单签名文件无效。') }
    if (($envelope.algorithm -isnot [string]) -or ([string]$envelope.algorithm -cne 'ed25519')) { throw (T '更新清单签名文件无效。') }
    if ($envelope.keyId -isnot [string]) { throw (T '更新清单签名文件无效。') }
    if ($envelope.signature -isnot [string]) { throw (T '更新清单签名文件无效。') }
    $keyId = [string]$envelope.keyId
    $signatureHex = [string]$envelope.signature
    if ($signatureHex -cnotmatch '^[0-9A-Fa-f]{128}\z') { throw (T '更新清单签名文件无效。') }
    $publicKeyHex = Get-UpdateSigningPublicKey -KeyId $keyId
    if (-not $publicKeyHex) { throw (T '更新清单使用了未知的签名密钥。') }
    try {
        [void](Initialize-UpdateEd25519Verifier)
    } catch {
        throw ((T '无法初始化更新签名校验组件: ') + $_.Exception.Message)
    }
    if (-not (Test-UpdateEd25519Signature -PublicKeyHex $publicKeyHex -MessageBytes $ManifestBytes -SignatureHex $signatureHex)) {
        throw (T '更新清单签名校验失败。')
    }
    if ($ManifestBytes.Length -eq 0 -or $ManifestBytes.Length -gt 65536) { throw (T '更新清单格式无效。') }
    try { $manifestText = $utf8Strict.GetString($ManifestBytes) } catch { throw (T '更新清单格式无效。') }
    try { $manifest = $manifestText | ConvertFrom-Json -ErrorAction Stop } catch { throw (T '更新清单格式无效。') }
    if ($null -eq $manifest) { throw (T '更新清单格式无效。') }
    $manifestNames = @($manifest.PSObject.Properties | ForEach-Object { [string]$_.Name })
    $requiredManifestNames = @('format', 'algorithm', 'repository', 'version', 'tag', 'assetName', 'assetUrl', 'assetSize', 'assetSha256')
    if ($manifestNames.Count -ne $requiredManifestNames.Count) { throw ((T '更新清单内容无效: ') + 'fields') }
    foreach ($field in $requiredManifestNames) {
        if ($manifestNames -cnotcontains $field) { throw ((T '更新清单内容无效: ') + $field) }
    }
    if (($manifest.format -isnot [int]) -or ([int]$manifest.format -ne 1)) { throw ((T '更新清单内容无效: ') + 'format') }
    if (($manifest.algorithm -isnot [string]) -or ([string]$manifest.algorithm -cne 'ed25519')) { throw ((T '更新清单内容无效: ') + 'algorithm') }
    foreach ($field in @('repository', 'version', 'tag', 'assetName', 'assetUrl', 'assetSha256')) {
        if ($manifest.$field -isnot [string]) { throw ((T '更新清单内容无效: ') + $field) }
    }
    $repository = [string]$manifest.repository
    $version = [string]$manifest.version
    $tag = [string]$manifest.tag
    $assetName = [string]$manifest.assetName
    $assetUrl = [string]$manifest.assetUrl
    $assetSha256 = [string]$manifest.assetSha256
    if ($repository -cne $script:AppRepositorySlug) { throw ((T '更新清单与发布版本不一致: ') + 'repository') }
    if ($version -cnotmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') { throw ((T '更新清单内容无效: ') + 'version') }
    if ($tag -cne ('v' + $version)) { throw ((T '更新清单与发布版本不一致: ') + 'tag') }
    if ($version -cne $ExpectedVersion -or $tag -cne $ExpectedTag) { throw ((T '更新清单与发布版本不一致: ') + 'version/tag') }
    if (($manifest.assetSize -isnot [int]) -and ($manifest.assetSize -isnot [long])) { throw ((T '更新清单内容无效: ') + 'assetSize') }
    $assetSize = [long]$manifest.assetSize
    if ($assetSize -le 0 -or $assetSize -gt 209715200) { throw ((T '更新清单内容无效: ') + 'assetSize') }
    if ($ExpectedAssetSize -ge 0 -and $assetSize -ne $ExpectedAssetSize) { throw ((T '更新清单与发布版本不一致: ') + 'assetSize') }
    if ($assetSha256 -cnotmatch '^[0-9A-F]{64}\z') { throw ((T '更新清单内容无效: ') + 'assetSha256') }
    $expectedAssetName = 'WinUpdateLock-v' + $version + '-portable.zip'
    if ($assetName -cne $expectedAssetName) { throw ((T '更新清单与发布版本不一致: ') + 'assetName') }
    $expectedAssetUrl = 'https://github.com/' + $script:AppRepositorySlug + '/releases/download/' + $tag + '/' + $expectedAssetName
    if ($assetUrl -cne $expectedAssetUrl) { throw ((T '更新清单与发布版本不一致: ') + 'assetUrl') }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $manifestSha256 = ([System.BitConverter]::ToString($sha.ComputeHash($ManifestBytes)) -replace '-', '').ToUpperInvariant()
    } finally { $sha.Dispose() }
    return [pscustomobject]@{
        Format = 1
        Algorithm = 'ed25519'
        Repository = $repository
        Version = $version
        Tag = $tag
        AssetName = $assetName
        AssetUrl = $assetUrl
        AssetSize = $assetSize
        AssetSha256 = $assetSha256
        KeyId = $keyId
        SignatureVerified = $true
        ManifestSha256 = $manifestSha256
    }
}

function Read-UpdateSignedManifest {
    param([Parameter(Mandatory = $true)]$Release)
    if ($null -eq $Release) { throw (T 'GitHub Release 数据格式无效。') }
    if ($Release.PSObject.Properties['draft'] -and [bool]$Release.draft) { throw (T 'GitHub Release 数据格式无效。') }
    if ($Release.PSObject.Properties['prerelease'] -and [bool]$Release.prerelease) { throw (T 'GitHub Release 数据格式无效。') }
    $tag = ''
    if ($Release.PSObject.Properties['tag_name']) { $tag = [string]$Release.tag_name }
    if ($tag -cnotmatch '^v((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))\z') { throw (T 'GitHub Release 数据格式无效。') }
    $versionText = $Matches[1]
    $assets = @()
    if ($Release.PSObject.Properties['assets'] -and $null -ne $Release.assets) { $assets = @($Release.assets) }
    $expectedZipName = 'WinUpdateLock-v' + $versionText + '-portable.zip'
    $zipAssets = @($assets | Where-Object { $null -ne $_ -and $_.PSObject.Properties['name'] -and ([string]$_.name -ceq $expectedZipName) })
    $manifestAssets = @($assets | Where-Object { $null -ne $_ -and $_.PSObject.Properties['name'] -and ([string]$_.name -ceq $script:UpdateManifestAssetName) })
    $signatureAssets = @($assets | Where-Object { $null -ne $_ -and $_.PSObject.Properties['name'] -and ([string]$_.name -ceq $script:UpdateManifestSignatureAssetName) })
    if ($zipAssets.Count -ne 1 -or $manifestAssets.Count -ne 1 -or $signatureAssets.Count -ne 1) {
        throw ((T 'GitHub Release 缺少已签名的更新清单或安装包: ') + $tag)
    }
    $zipAsset = $zipAssets[0]
    $expectedZipUrl = 'https://github.com/' + $script:AppRepositorySlug + '/releases/download/' + $tag + '/' + $expectedZipName
    if (-not $zipAsset.PSObject.Properties['browser_download_url'] -or ([string]$zipAsset.browser_download_url -cne $expectedZipUrl)) {
        throw ((T 'GitHub Release 资产信息无效: ') + $expectedZipName)
    }
    if (-not $zipAsset.PSObject.Properties['state'] -or ([string]$zipAsset.state -cne 'uploaded')) {
        throw ((T 'GitHub Release 资产信息无效: ') + $expectedZipName)
    }
    if (-not (($zipAsset.size -is [int]) -or ($zipAsset.size -is [long]))) { throw ((T 'GitHub Release 资产信息无效: ') + $expectedZipName) }
    $zipSize = [long]$zipAsset.size
    if ($zipSize -le 0 -or $zipSize -gt 209715200) { throw ((T 'GitHub Release 资产信息无效: ') + $expectedZipName) }
    $manifestUrl = 'https://github.com/' + $script:AppRepositorySlug + '/releases/download/' + $tag + '/' + $script:UpdateManifestAssetName
    $signatureUrl = 'https://github.com/' + $script:AppRepositorySlug + '/releases/download/' + $tag + '/' + $script:UpdateManifestSignatureAssetName
    try {
        $manifestBytes = Get-UpdateRemoteBytes -Url $manifestUrl -MaxBytes 65536
    } catch {
        throw ((T '无法下载已签名的更新清单: ') + $_.Exception.Message)
    }
    try {
        $signatureBytes = Get-UpdateRemoteBytes -Url $signatureUrl -MaxBytes 16384
    } catch {
        throw ((T '无法下载更新清单签名文件: ') + $_.Exception.Message)
    }
    return (ConvertTo-UpdateSignedManifest -ManifestBytes $manifestBytes -SignatureBytes $signatureBytes -ExpectedVersion $versionText -ExpectedTag $tag -ExpectedAssetSize $zipSize)
}

function Get-AppUpdateInfo {
    $catalog = @(Get-AppReleaseCatalog)
    $best = Select-LatestAppRelease -Releases $catalog
    $current = [version]$script:Version
    $updateAvailable = ($best.Version -gt $current)
    $notes = ''
    $notesError = ''
    $signed = $null
    if ($updateAvailable) {
        $signed = Read-UpdateSignedManifest -Release $best.Release
        if (([string]$signed.Version -cne $best.VersionString) -or ([string]$signed.Tag -cne $best.Tag)) {
            throw ((T '更新清单与发布版本不一致: ') + 'release')
        }
        try { $notes = Get-AppReleaseNotes -Tag $best.Tag } catch { $notesError = [string]$_.Exception.Message }
    }
    return [pscustomobject]@{
        CurrentVersion = $script:Version
        LatestVersion = $best.VersionString
        LatestTag = $best.Tag
        UpdateAvailable = $updateAvailable
        Repository = $script:AppRepositorySlug
        RepositoryUrl = $script:AppRepositoryUrl
        Notes = $notes
        NotesError = $notesError
        SignatureVerified = [bool]($null -ne $signed)
        SigningKeyId = $(if ($signed) { [string]$signed.KeyId } else { '' })
        ManifestSha256 = $(if ($signed) { [string]$signed.ManifestSha256 } else { '' })
        AssetName = $(if ($signed) { [string]$signed.AssetName } else { '' })
        AssetUrl = $(if ($signed) { [string]$signed.AssetUrl } else { '' })
        AssetSize = $(if ($signed) { [long]$signed.AssetSize } else { [long]0 })
        AssetSha256 = $(if ($signed) { [string]$signed.AssetSha256 } else { '' })
    }
}

function Expand-UpdateArchiveSafely {
    param([string]$ZipPath, [string]$Destination)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $destFull = [IO.Path]::GetFullPath($Destination)
    if ($destFull.Length -gt 3) { $destFull = $destFull.TrimEnd('\') }
    if (-not (Test-Path -LiteralPath $destFull)) { New-Item -ItemType Directory -Path $destFull -Force -ErrorAction Stop | Out-Null }
    $destPrefix = $destFull + '\'
    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $count = 0
        $total = [long]0
        foreach ($entry in $zip.Entries) {
            $count++
            if ($count -gt 600) { throw (T '软件更新压缩包文件过多。') }
            $name = [string]$entry.FullName
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            if ($name -match '^[A-Za-z]:' -or $name.StartsWith('/') -or $name.StartsWith('\')) {
                throw ((T '软件更新压缩包包含不安全路径: ') + $name)
            }
            $segments = $name -split '[\\/]'
            if ($segments -contains '..') { throw ((T '软件更新压缩包包含不安全路径: ') + $name) }
            $rel = $name.Replace('/', '\')
            $dest = [IO.Path]::GetFullPath((Join-Path $destFull $rel))
            if (-not $dest.StartsWith($destPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw ((T '软件更新压缩包包含不安全路径: ') + $name)
            }
            if ($name.EndsWith('/') -or $name.EndsWith('\')) {
                if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest -Force -ErrorAction Stop | Out-Null }
                continue
            }
            $total += [long]$entry.Length
            if ($total -gt 209715200) { throw (T '软件更新压缩包过大。') }
            $parentDir = Split-Path -Parent $dest
            if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) { New-Item -ItemType Directory -Path $parentDir -Force -ErrorAction Stop | Out-Null }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dest, $true)
        }
    } finally {
        $zip.Dispose()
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
            Message = ((T '当前已是最新版本 ') + $info.CurrentVersion)
        }
    }
    if (-not (Test-IsAdministrator)) { throw (T '需要管理员权限才能安装软件更新。') }
    if (Test-UpdateModeActive) {
        throw (T '当前正在 Windows 更新会话中，请先完成或取消更新，再安装软件更新。')
    }
    if ($info.SignatureVerified -ne $true) {
        throw (T '软件更新清单未通过签名验证，已拒绝安装。')
    }
    if (-not (Get-UpdateSigningPublicKey -KeyId ([string]$info.SigningKeyId))) {
        throw (T '软件更新清单使用了未知的签名密钥，已拒绝安装。')
    }
    $signedZipName = 'WinUpdateLock-v' + [string]$info.LatestVersion + '-portable.zip'
    $signedZipUrl = 'https://github.com/' + $script:AppRepositorySlug + '/releases/download/' + [string]$info.LatestTag + '/' + $signedZipName
    $signedAssetSize = [long]0
    if (
        ([string]$info.LatestVersion -cnotmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\z') -or
        ([string]$info.Repository -cne $script:AppRepositorySlug) -or
        ([string]$info.LatestTag -cne ('v' + [string]$info.LatestVersion)) -or
        ([string]$info.AssetName -cne $signedZipName) -or
        ([string]$info.AssetUrl -cne $signedZipUrl) -or
        ([string]$info.AssetSha256 -cnotmatch '^[0-9A-F]{64}\z') -or
        (-not [long]::TryParse([string]$info.AssetSize, [ref]$signedAssetSize)) -or
        ($signedAssetSize -le 0) -or
        ($signedAssetSize -gt 209715200)
    ) {
        throw (T '软件更新安装信息与签名清单不一致，已拒绝安装。')
    }
    Initialize-AppData
    $tempRoot = Join-Path (Join-Path $script:DataDir 'app-update-temp') ([guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempRoot -Force -ErrorAction Stop | Out-Null
    $backupDir = ''
    try {
        $zipPath = Join-Path $tempRoot 'release.zip'
        $extractDir = Join-Path $tempRoot 'extract'
        $zipUrl = $signedZipUrl
        Write-AppLog ((T '更新清单签名校验通过（Ed25519，密钥: ') + [string]$info.SigningKeyId + (T '）。'))
        Write-AppLog (((T '开始下载软件更新 ') + $info.LatestTag + '...') + ' (signed release asset)')
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 180 -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
            throw ((T '无法下载软件更新包: ') + $signedZipName)
        }
        $downloadedSize = [long](Get-Item -LiteralPath $zipPath -Force).Length
        if ($downloadedSize -ne $signedAssetSize) {
            throw ((T '绿色包文件大小与签名清单不一致: ') + $signedZipName)
        }
        $actualZipHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($actualZipHash -cne [string]$info.AssetSha256) {
            throw ((T '绿色包文件哈希校验失败: ') + $signedZipName)
        }
        Expand-UpdateArchiveSafely -ZipPath $zipPath -Destination $extractDir
        if (Test-UpdateDirectoryHasReparsePoint -Path $extractDir) { throw (T '软件更新压缩包包含符号链接或目录联接。') }
        $candidate = Get-ChildItem -LiteralPath $extractDir -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'UpdateLock.Core.ps1') } | Select-Object -First 1
        if (-not $candidate) { throw (T '下载包中没有找到 UpdateLock.Core.ps1。') }
        $newRoot = $candidate.FullName
        $newVersionText = Read-UpdateRuntimeVersionFile -RuntimeRoot $newRoot
        if (-not $newVersionText) { throw (T '无法读取下载包的版本号。') }
        if ([version]$newVersionText -ne [version]$info.LatestVersion) {
            throw ((T '下载包版本 ') + $newVersionText + (T ' 与标签 ') + $info.LatestVersion + (T ' 不一致。'))
        }
        $payload = Get-UpdateRuntimePayload -PackageRoot $newRoot -ExpectedVersion $newVersionText
        $oldRoot = [IO.Path]::GetFullPath($script:AppRoot)
        if ($oldRoot.Length -gt 3) { $oldRoot = $oldRoot.TrimEnd('\') }
        $backupName = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $script:Version
        $backupRoot = Join-Path $script:DataDir 'app-backups'
        $backupDir = Join-Path $backupRoot $backupName
        $suffix = 1
        while (Test-Path -LiteralPath $backupDir) { $backupDir = Join-Path $backupRoot ($backupName + '-' + $suffix); $suffix++ }
        try {
            New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop | Out-Null
            foreach ($item in Get-ChildItem -LiteralPath $oldRoot -Force) {
                if ($item.Name -eq '.git') { continue }
                Copy-Item -LiteralPath $item.FullName -Destination $backupDir -Recurse -Force -ErrorAction Stop
            }
            Write-AppLog ((T '已备份当前程序文件到 ') + $backupDir)
        } catch {
            throw ((T '无法备份当前程序文件: ') + $_.Exception.Message)
        }
        $oldIsRuntime = Test-UpdateAppRootIsRuntime
        $applyError = ''
        try {
            if ($oldIsRuntime) {
                $expectedPaths = @{}
                foreach ($entry in @($payload.Files)) { $expectedPaths[([string]$entry.Path).Replace('/', '\').ToLowerInvariant()] = $true }
                foreach ($item in @(Get-ChildItem -LiteralPath $oldRoot -File -Recurse -Force -ErrorAction SilentlyContinue)) {
                    if ($item.Extension -ine '.ps1' -and $item.Extension -ine '.cmd') { continue }
                    $rel = $item.FullName.Substring($oldRoot.Length + 1).Replace('/', '\')
                    if (-not $expectedPaths.ContainsKey($rel.ToLowerInvariant())) {
                        try { Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop } catch { }
                    }
                }
            }
            foreach ($entry in @($payload.Files)) {
                $rel = ([string]$entry.Path).Replace('/', '\')
                if (-not (Test-UpdateRuntimeRelativePathAllowed -RelativePath $rel)) { throw ((T '绿色包中的文件路径不安全: ') + $rel) }
                $dest = Join-Path $oldRoot $rel
                if (-not (Test-UpdatePathUnder -Path $dest -Root $oldRoot)) { throw ((T '绿色包中的文件路径不安全: ') + $rel) }
                $parentDir = Split-Path -Parent $dest
                if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) { New-Item -ItemType Directory -Path $parentDir -Force -ErrorAction Stop | Out-Null }
                Copy-Item -LiteralPath $entry.FullName -Destination $dest -Force -ErrorAction Stop
            }
            if ($oldIsRuntime) {
                Set-UpdateRuntimeTreeAcl -Path $oldRoot
                $after = Get-UpdateRuntimeInstalledInfo -RuntimeRoot $oldRoot
                if (-not $after.Healthy -or $after.Version -ne $newVersionText) {
                    $reason = $after.Reason
                    if (-not $reason) { $reason = 'version=' + $after.Version }
                    throw ((T '更新后的受保护运行目录校验失败: ') + $reason)
                }
            }
        } catch {
            $applyError = [string]$_.Exception.Message
            $rollbackError = ''
            try {
                foreach ($item in @(Get-ChildItem -LiteralPath $oldRoot -Force -ErrorAction Stop)) {
                    if ($item.Name -eq '.git') { continue }
                    try { Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop } catch { }
                }
                foreach ($item in @(Get-ChildItem -LiteralPath $backupDir -Force -ErrorAction Stop)) {
                    Copy-Item -LiteralPath $item.FullName -Destination $oldRoot -Recurse -Force -ErrorAction Stop
                }
                if ($oldIsRuntime) { Set-UpdateRuntimeTreeAcl -Path $oldRoot }
            } catch { $rollbackError = [string]$_.Exception.Message }
            if ($rollbackError) {
                throw ((T '更新文件时出错，尝试回滚: ') + $applyError + '; ' + (T '回滚失败: ') + $rollbackError + ' (' + $backupDir + ')')
            }
            throw ((T '更新文件时出错，尝试回滚: ') + $applyError)
        }
        Write-AppLog ((T '软件更新已安装: ') + $info.LatestVersion + (T '（需要重新打开程序）'))
        return [pscustomobject]@{
            Installed = $true
            CurrentVersion = $info.CurrentVersion
            NewVersion = $info.LatestVersion
            LatestTag = $info.LatestTag
            BackupDir = $backupDir
            Message = ((T '已更新到 ') + $info.LatestVersion)
            Source = 'release-asset-signed'
            SigningKeyId = [string]$info.SigningKeyId
            SignatureVerified = $true
            ManifestSha256 = [string]$info.ManifestSha256
        }
    } finally {
        try { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
}

function Test-UpdateModeActive {
    if (-not (Test-Path -LiteralPath $script:UpdateModeMarker)) { return $false }
    return (Test-AppTrustedPathOwner -Path $script:UpdateModeMarker)
}

function Set-UpdateModeActive {
    Initialize-AppData
    if (Test-Path -LiteralPath $script:UpdateModeMarker) {
        try { Remove-Item -LiteralPath $script:UpdateModeMarker -Force -ErrorAction Stop } catch { }
    }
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
    $discovery = $null
    try { $discovery = Get-UpdateDiscovery } catch { Write-AppLog ((T '更新模式自动查找更新组件失败: ') + $_.Exception.Message) 'WARN' }
    Write-UpdateDiscoveryNotice -Discovery $discovery -Prefix (T '更新模式前：')
    $serviceTargets = @(Get-UpdateServiceTargets -Discovery $discovery)
    $state = Get-OverallState -Discovery $discovery
    if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
    $alreadyInMode = Test-UpdateModeActive
    $discoveryComplete = Test-UpdateDiscoveryComplete -Discovery $discovery
    Write-AppLog (T '进入更新模式（自动更新任务/策略保持关闭）...')

    $preserveExistingBaseline = $false
    if (-not $alreadyInMode -and $state -eq 'Unlocked' -and -not $discoveryComplete) {
        $candidateBackup = Read-Backup
        $candidateValid = $false
        if ($candidateBackup) { try { $candidateValid = Test-BackupIntegrity -Backup $candidateBackup } catch { $candidateValid = $false } }
        if ($candidateValid) {
            $preserveExistingBaseline = $true
            Write-AppLog (T '自动查找不完整；按当前可见目标运行更新模式，保留现有有效备份，不用不完整扫描覆盖它。') 'WARN'
        } else {
            Write-AppLog (T '自动查找不完整且没有有效备份；将按当前可见目标建立更新前备份（可能不完整）。') 'WARN'
        }
    }

    if (-not $alreadyInMode -and $state -eq 'Unlocked' -and -not $preserveExistingBaseline) {
        $baseline = [ordered]@{
            Version = 1
            CreatedAt = (Get-Date).ToString('o')
            Computer = $env:COMPUTERNAME
            Services = [ordered]@{}
            Acl = [ordered]@{}
            Tasks = @()
            Policies = (Get-PolicySnapshot)
        }
        foreach ($n in $serviceTargets) {
            $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
            $start = Get-ServiceStartNumber -Name $n
            if ($null -eq $start) { $start = Get-ServiceDefaultStartNumber -Name $n }
            $baseline.Services[$n] = [ordered]@{ Start = [int]$start; Running = [bool]($svc -and $svc.Status -eq 'Running') }
            $baseline.Acl[$n] = Get-ServiceKeyDaclSddl -Name $n
        }
        $baseline.Tasks = Get-TaskSnapshot -Discovery $discovery
        if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
        Save-Backup -Snapshot $baseline
        Write-AppLog (T '已保存更新前的正常状态备份。')
    }

    if (-not $alreadyInMode -and ($state -ne 'Unlocked' -or $preserveExistingBaseline)) {
        $existingBackup = Read-Backup
        $existingBackupValid = $false
        if ($existingBackup) { try { $existingBackupValid = Test-BackupIntegrity -Backup $existingBackup } catch { $existingBackupValid = $false } }
        if ($existingBackupValid) {
            try {
                if (Merge-UpdateTargetsIntoBackup -Backup $existingBackup -Discovery $discovery) {
                    Write-AppLog (T '更新模式：已把自动发现的更新服务/任务补充进现有备份。')
                }
            } catch { Write-AppLog ((T '更新模式补充备份目标失败: ') + $_.Exception.Message) 'WARN' }
        } else {
            Write-AppLog (T '更新模式：现有备份缺失或不可用，无法补充自动发现的目标；不会用更新模式中的状态覆盖备份。') 'WARN'
        }
    }

    if (-not $alreadyInMode) { Set-UpdateModeActive }

    Set-UpdateModePolicy

    if ($state -ne 'Unlocked') {
        $backup = Read-Backup
        if ($backup) {
            $backupValidForRestore = $false
            try { $backupValidForRestore = Test-BackupIntegrity -Backup $backup } catch { $backupValidForRestore = $false }
            if (-not $backupValidForRestore) {
                Write-AppLog (T '更新模式：备份无效，已忽略其中的服务 ACL/启动类型；按 Windows 默认值恢复更新服务。') 'WARN'
                $backup = $null
            }
        }
        $restoreServiceNames = @(Get-UpdateRestoreServiceNames -Backup $backup -Discovery $discovery)
        foreach ($n in $restoreServiceNames) {
            $sddl = $null
            if ($backup -and $backup.Acl) {
                $p = $backup.Acl.PSObject.Properties[$n]
                if ($p) { $sddl = [string]$p.Value }
            }
            try { Restore-ServiceKeyAcl -Name $n -Sddl $sddl }
            catch { Write-AppLog ((T '更新模式恢复 ') + $n + (T ' 的 ACL 失败: ') + $_.Exception.Message) 'ERROR' }
        }
        foreach ($n in $restoreServiceNames) {
            $start = Get-ServiceDefaultStartNumber -Name $n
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
        catch { Write-AppLog ((T '更新模式启动服务 ') + $n + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
    }

    # Disable after starting the update services: Windows may re-enable a couple of update tasks when they start.
    $tasks = Get-TaskSnapshot -Discovery $discovery
    if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
    $enabledTasks = @($tasks | Where-Object { $_.State -ne 'Disabled' })
    if ($enabledTasks.Count -gt 0) {
        $requests = @($tasks | ForEach-Object { [ordered]@{ TaskPath = [string]$_.TaskPath; TaskName = [string]$_.TaskName; State = 'Disabled' } })
        try {
            $result = Invoke-SystemTaskAction -TaskStates $requests
            if ($result -and -not $result.Success) { Write-AppLog (T '更新模式：部分更新任务禁用失败。') 'WARN' }
        } catch { Write-AppLog ((T '更新模式禁用更新任务失败: ') + $_.Exception.Message) 'ERROR' }
    }

    Write-AppLog (T '更新模式已开启：Windows 更新可手动查询/安装，自动更新保持关闭。')
}

function Invoke-WatchdogEmergencyLock {
    # Safety-net path used when the timeout watchdog cannot take the operation mutex
    # (or the normal lock fails). It never touches backups or the shared SYSTEM task
    # helper: locking the baseline services, policies and service-key ACLs is enough to
    # block Windows Update, and avoids racing a stuck operation for the helper task.
    Initialize-AppData
    Write-AppLog (T '超时守护：执行应急上锁（服务、策略和服务键 ACL）。') 'WARN'
    $serviceTargets = @(Get-UpdateServiceTargets -Discovery $null)
    if ($serviceTargets.Count -eq 0) { $serviceTargets = @($script:ServiceNames) }
    foreach ($n in $serviceTargets) {
        try {
            $svc = Get-Service -Name $n -ErrorAction Stop
            if ($svc.Status -ne 'Stopped') { Stop-Service -Name $n -Force -ErrorAction Stop }
        } catch { Write-AppLog ((T '停止服务 ') + $n + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
    }
    foreach ($n in $serviceTargets) { Set-ServiceStartNumber -Name $n -Start 4 }
    Set-PolicyLock
    foreach ($n in $serviceTargets) {
        try { Set-ServiceKeyLockedAcl -Name $n }
        catch { Write-AppLog ((T '锁定 ') + $n + (T ' 的 ACL 失败: ') + $_.Exception.Message) 'ERROR' }
    }
    foreach ($n in $serviceTargets) {
        try { Stop-Service -Name $n -Force -ErrorAction SilentlyContinue } catch { }
    }
    $failed = New-Object System.Collections.Generic.List[string]
    foreach ($n in $serviceTargets) {
        if ((Get-ServiceStartNumber -Name $n) -ne 4) { $failed.Add($n + (T ': 启动类型未完全禁用')) }
        if (-not (Test-ServiceKeyAclLocked -Name $n)) { $failed.Add($n + (T ': 服务键 ACL 未锁定')) }
        $svc = $null
        try { $svc = Get-Service -Name $n -ErrorAction Stop } catch { $svc = $null }
        if (-not $svc) {
            $failed.Add($n + (T ': 服务不存在'))
        } else {
            if ($svc.StartType -ne 'Disabled') { $failed.Add($n + (T ': 启动类型未完全禁用')) }
            if ($svc.Status -ne 'Stopped') { $failed.Add($n + (T ': 服务当前在运行')) }
        }
    }
    if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name 'DisableWindowsUpdateAccess') -ne 1) { $failed.Add((T '策略 DisableWindowsUpdateAccess 未启用')) }
    if ((Get-PropertyOrNull -Path $script:PolicyRoot -Name 'SetDisableUXWUAccess') -ne 1) { $failed.Add((T '策略 SetDisableUXWUAccess 未启用')) }
    if ((Get-PropertyOrNull -Path $script:PolicyAu -Name 'NoAutoUpdate') -ne 1) { $failed.Add((T '策略 NoAutoUpdate 未启用')) }
    if ($failed.Count -gt 0) {
        $message = (T '超时守护应急上锁未完成，等待重试: ') + ($failed -join [Environment]::NewLine)
        Write-AppLog $message 'ERROR'
        throw $message
    }
    Write-AppLog (T '超时守护应急上锁完成（服务、策略和服务键 ACL 已锁定；更新任务未处理）。') 'OK'
    Remove-UpdateWatchdog
    Clear-UpdateModeMarker
}

function Invoke-Lock {
    Initialize-AppData
    $discovery = $null
    try { $discovery = Get-UpdateDiscovery } catch { Write-AppLog ((T '锁定前自动查找更新组件失败: ') + $_.Exception.Message) 'WARN' }
    Write-UpdateDiscoveryNotice -Discovery $discovery -Prefix (T '锁定前：')
    $serviceTargets = @(Get-UpdateServiceTargets -Discovery $discovery)
    $state = Get-OverallState -Discovery $discovery
    $discoveryComplete = Test-UpdateDiscoveryComplete -Discovery $discovery
    if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
    if ($state -eq 'Locked') {
        $currentBackup = Read-Backup
        if (-not $currentBackup -or -not (Test-BackupIntegrity -Backup $currentBackup)) {
            Write-AppLog (T 'Windows 更新已经处于锁定状态，但 backup.json 缺失、损坏或不完整。请先使用“永久解锁”恢复系统默认，再重新锁定以建立可信备份。') 'WARN'
        } else {
            if (-not (Test-UpdateModeActive)) {
                try {
                    if (Merge-UpdateTargetsIntoBackup -Backup $currentBackup -Discovery $discovery) {
                        Write-AppLog (T '已把自动发现的更新服务/任务补充进现有备份。')
                    }
                } catch { Write-AppLog ((T '补充备份目标失败: ') + $_.Exception.Message) 'WARN' }
            }
            Write-AppLog (T 'Windows 更新已经处于锁定状态。')
        }
        Remove-UpdateWatchdog
        Clear-UpdateModeMarker
        Write-Get-Status -Discovery $discovery
        return
    }
    Write-AppLog (T '开始锁定 Windows 更新...')
    $backupPathExists = Test-Path -LiteralPath $script:BackupFile
    $backupValid = $false
    $existingBackup = $null
    if ($backupPathExists) {
        $existingBackup = Read-Backup
        $backupValid = Test-BackupIntegrity -Backup $existingBackup
    }
    $createNewBackup = $false
    if (Test-UpdateModeActive) {
        Write-AppLog (T '从更新模式重新锁定：保留进入更新模式前的备份。')
        if (-not $backupValid) { Write-AppLog (T '现有备份缺失或不可用；不会用更新模式中的状态覆盖它，请稍后运行锁状态自检。') 'WARN' }
    } elseif ($state -eq 'Unlocked') {
        if (-not $discoveryComplete -and $backupValid) {
            Write-AppLog (T '自动查找不完整；当前未锁定，保留现有有效备份，不用不完整扫描覆盖它。') 'WARN'
        } else {
            if (-not $discoveryComplete) { Write-AppLog (T '自动查找不完整且没有有效备份；将按当前可见目标建立新备份（可能不完整）。') 'WARN' }
            $createNewBackup = $true
        }
    } elseif ($state -eq 'Mixed') {
        if ($backupValid) {
            Write-AppLog (T '从部分锁定状态重新锁定：保留现有备份，避免覆盖最初保存的系统状态。')
        } elseif ($backupPathExists) {
            Write-AppLog (T '从部分锁定状态重新锁定：现有备份无法读取或不完整，已保留原文件以等待修复。') 'WARN'
        } else {
            Write-AppLog (T '当前是部分锁定状态且没有可用备份；不会把半锁定状态保存为基线。请先永久解锁再重新锁定，以建立新的备份。') 'WARN'
        }
    }
    if ($backupValid -and -not $createNewBackup -and -not (Test-UpdateModeActive)) {
        try {
            if (Merge-UpdateTargetsIntoBackup -Backup $existingBackup -Discovery $discovery) {
                Write-AppLog (T '已把自动发现的更新服务/任务补充进现有备份。')
            }
        } catch { Write-AppLog ((T '补充备份目标失败: ') + $_.Exception.Message) 'WARN' }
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
        foreach ($n in $serviceTargets) {
            $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
            $start = Get-ServiceStartNumber -Name $n
            if ($null -eq $start) { $start = Get-ServiceDefaultStartNumber -Name $n }
            $snapshot.Services[$n] = [ordered]@{ Start = [int]$start; Running = [bool]($svc -and $svc.Status -eq 'Running') }
            $snapshot.Acl[$n] = Get-ServiceKeyDaclSddl -Name $n
        }
        $snapshot.Tasks = Get-TaskSnapshot -Discovery $discovery
        if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
        Save-Backup -Snapshot $snapshot
        Write-AppLog ((T '已备份当前状态到 ') + $script:BackupFile)
    }
    foreach ($n in $serviceTargets) {
        try {
            $svc = Get-Service -Name $n -ErrorAction Stop
            if ($svc.Status -ne 'Stopped') { Stop-Service -Name $n -Force -ErrorAction Stop }
        } catch { Write-AppLog ((T '停止服务 ') + $n + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
    }
    foreach ($n in $serviceTargets) {
        Set-ServiceStartNumber -Name $n -Start 4
    }
    Set-PolicyLock
    foreach ($n in $serviceTargets) {
        try { Set-ServiceKeyLockedAcl -Name $n }
        catch { Write-AppLog ((T '锁定 ') + $n + (T ' 的 ACL 失败: ') + $_.Exception.Message) 'ERROR' }
    }
    $allTasks = Get-TaskSnapshot -Discovery $discovery
    if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
    if ($allTasks.Count -gt 0) {
        $requests = @($allTasks | ForEach-Object { [ordered]@{ TaskPath = $_.TaskPath; TaskName = $_.TaskName; State = 'Disabled' } })
        try {
            $result = Invoke-SystemTaskAction -TaskStates $requests
            if ($result -and -not $result.Success) {
                Write-AppLog (T '部分更新任务禁用失败，详见上方警告。') 'WARN'
            }
        } catch { Write-AppLog ((T '禁用更新任务失败: ') + $_.Exception.Message) 'ERROR' }
    }
    foreach ($n in $serviceTargets) {
        try { Stop-Service -Name $n -Force -ErrorAction SilentlyContinue } catch { }
    }
    # Task helpers, ACL writes and service stops are best-effort and log warnings on failure.
    # Do not declare success (or delete the timeout watchdog) unless the observed state is fully
    # locked; otherwise autolock can fall back to the emergency lock or keep retrying.
    $finalState = 'Unknown'
    try { $finalState = [string](Get-OverallState -Discovery $discovery) } catch { Write-AppLog ((T '锁定后状态校验失败: ') + $_.Exception.Message) 'ERROR' }
    if ($finalState -ne 'Locked') {
        $message = (T '重新上锁失败（当前状态: ') + $finalState + (T '）。')
        Write-AppLog $message 'ERROR'
        try { Write-Get-Status -Discovery $discovery } catch { }
        throw $message
    }
    Write-AppLog (T '锁定完成。') 'OK'
    Remove-UpdateWatchdog
    Clear-UpdateModeMarker
    Write-Get-Status -Discovery $discovery
}

function Invoke-Unlock {
    Initialize-AppData
    Write-AppLog (T '开始解锁 Windows 更新...')
    $backup = Read-Backup
    if ($backup) {
        $backupValidForRestore = $false
        try { $backupValidForRestore = Test-BackupIntegrity -Backup $backup } catch { $backupValidForRestore = $false }
        if (-not $backupValidForRestore) {
            Write-AppLog (T '备份无效，已忽略其中的服务 ACL/启动类型和策略；按 Windows 默认值恢复。') 'WARN'
            $backup = $null
        }
    }
    if (-not $backup) {
        Write-AppLog (T '没有找到有效备份，将按 Windows 默认值恢复。') 'WARN'
    }
    # The no-backup/empty-task fallback will attempt to set every enumerated update task to
    # Ready. Take that snapshot before mutating services or policies so an incomplete
    # enumeration cannot leave a half-restored system.
    $fallbackUnlockTasks = $null
    if (-not ($backup -and $backup.Tasks)) {
        $fallbackUnlockTasks = Get-TaskSnapshot
        if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
    }
    $serviceNames = @(Get-UpdateRestoreServiceNames -Backup $backup)
    $restoreRows = New-Object System.Collections.Generic.List[object]
    foreach ($n in $serviceNames) {
        $isBaseline = ($script:ServiceNames -contains $n)
        $svcEntry = $null
        $aclSddl = $null
        if ($backup -and $backup.Services) {
            $p = $backup.Services.PSObject.Properties[$n]
            if ($p) { $svcEntry = $p.Value }
        }
        if ($backup -and $backup.Acl) {
            $p2 = $backup.Acl.PSObject.Properties[$n]
            if ($p2) { $aclSddl = [string]$p2.Value }
        }
        $wasLocked = $false
        try { $wasLocked = (((Get-ServiceStartNumber -Name $n) -eq 4) -or (Test-ServiceKeyAclLocked -Name $n)) } catch { $wasLocked = $false }
        $hasBackup = [bool]($null -ne $svcEntry)
        if ((-not $isBaseline) -and (-not $hasBackup) -and (-not $wasLocked)) { continue }
        $restoreRows.Add([pscustomobject]@{
            Name = $n
            IsBaseline = $isBaseline
            HasBackup = $hasBackup
            BackupEntry = $svcEntry
            AclSddl = $aclSddl
            WasLocked = $wasLocked
        })
    }
    foreach ($row in $restoreRows) {
        try { Restore-ServiceKeyAcl -Name $row.Name -Sddl $row.AclSddl }
        catch { Write-AppLog ((T '恢复 ') + $row.Name + (T ' 的 ACL 失败: ') + $_.Exception.Message) 'ERROR' }
    }
    foreach ($row in $restoreRows) {
        $start = Get-ServiceDefaultStartNumber -Name $row.Name
        if ($row.HasBackup -and $row.BackupEntry -and $row.BackupEntry.PSObject.Properties['Start']) {
            $start = [int]$row.BackupEntry.Start
        }
        Set-ServiceStartNumber -Name $row.Name -Start $start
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
            catch { Write-AppLog ((T '恢复更新任务失败: ') + $_.Exception.Message) 'ERROR' }
        }
    } else {
        $current = $fallbackUnlockTasks
        if ($null -eq $current) {
            $current = Get-TaskSnapshot
            if (-not $script:LastTaskSnapshotComplete) { throw (T '无法完整枚举 Windows 更新任务，操作已停止；请运行诊断与修复。') }
        }
        $requests = @($current | ForEach-Object { [ordered]@{ TaskPath = $_.TaskPath; TaskName = $_.TaskName; State = 'Ready' } })
        if ($requests.Count -gt 0) {
            try { [void](Invoke-SystemTaskAction -TaskStates $requests) }
            catch { Write-AppLog ((T '恢复更新任务失败: ') + $_.Exception.Message) 'ERROR' }
        }
    }
    foreach ($row in $restoreRows) {
        if (-not $row.HasBackup) { continue }
        $running = $false
        if ($row.BackupEntry -and $row.BackupEntry.PSObject.Properties['Running']) { $running = [bool]$row.BackupEntry.Running }
        if ($row.Name -ne 'WaaSMedicSvc' -and $running) {
            try { Start-Service -Name $row.Name -ErrorAction Stop }
            catch { Write-AppLog ((T '启动服务 ') + $row.Name + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
        }
    }
    if (-not $backup) {
        foreach ($n in @('UsoSvc', 'wuauserv')) {
            try { Start-Service -Name $n -ErrorAction Stop }
            catch { Write-AppLog ((T '启动服务 ') + $n + (T ' 失败: ') + $_.Exception.Message) 'WARN' }
        }
    }
    Remove-UpdateWatchdog
    Clear-UpdateModeMarker
    Write-AppLog (T '解锁完成，Windows 更新已恢复正常。') 'OK'
    Write-Get-Status
}

function Test-UpdateRestoreComplete {
    $issues = New-Object System.Collections.Generic.List[string]
    $backup = Read-Backup
    $backupValid = $false
    if ($backup) {
        try { $backupValid = Test-BackupIntegrity -Backup $backup } catch { $backupValid = $false }
    }
    if (-not $backupValid) { $backup = $null }

    try {
        foreach ($n in @(Get-UpdateRestoreServiceNames -Backup $backup)) {
            $isBaseline = ($script:ServiceNames -contains $n)
            $hasBackupEntry = [bool]($backupValid -and $backup.Services -and $backup.Services.PSObject.Properties[$n])
            $currentStart = Get-ServiceStartNumber -Name $n
            if ($null -eq $currentStart) {
                # A non-baseline service removed by Windows after the backup was taken cannot be
                # restored and is not a leftover lock. Baseline services are required for WU.
                if ($isBaseline) { $issues.Add((T '更新服务启动类型未恢复: ') + $n) }
                continue
            }
            $aclLocked = $false
            try { $aclLocked = [bool](Test-ServiceKeyAclLocked -Name $n) } catch { $aclLocked = $true }
            if (-not $isBaseline -and -not $hasBackupEntry) {
                # This extra service is outside the restored backup. Only flag a leftover
                # lock; an ordinary non-default start type that was never locked is not ours.
                if ($aclLocked) { $issues.Add((T '更新服务键 ACL 未恢复: ') + $n) }
                if ($currentStart -eq 4) { $issues.Add((T '更新服务启动类型未恢复: ') + $n) }
                continue
            }
            $expectedStart = Get-ServiceDefaultStartNumber -Name $n
            if ($hasBackupEntry) {
                $entry = $backup.Services.PSObject.Properties[$n].Value
                if ($entry -and $entry.PSObject.Properties['Start']) { $expectedStart = [int]$entry.Start }
            }
            if ($null -eq $currentStart -or [int]$currentStart -ne [int]$expectedStart) {
                $issues.Add((T '更新服务启动类型未恢复: ') + $n)
            }
            if ($aclLocked) {
                $issues.Add((T '更新服务键 ACL 未恢复: ') + $n)
            }
        }
    } catch {
        $issues.Add((T '更新服务状态校验失败: ') + $_.Exception.Message)
    }

    try {
        $currentPolicies = Get-PolicySnapshot
        foreach ($group in @('Root', 'Au')) {
            $names = @()
            if ($group -eq 'Root') { $names = @($script:PolicyRootNames) } else { $names = @($script:PolicyAuNames) }
            foreach ($name in $names) {
                $expected = $null
                if ($backupValid -and $backup.Policies) {
                    $groupProp = $backup.Policies.PSObject.Properties[$group]
                    if ($groupProp -and $groupProp.Value) {
                        $valueProp = $groupProp.Value.PSObject.Properties[$name]
                        if ($valueProp) { $expected = $valueProp.Value }
                    }
                }
                $actual = $null
                if ($group -eq 'Root') {
                    if ($currentPolicies -and $currentPolicies.Root) { $actual = $currentPolicies.Root[$name] }
                } else {
                    if ($currentPolicies -and $currentPolicies.Au) { $actual = $currentPolicies.Au[$name] }
                }
                $expectedText = ''
                if ($null -ne $expected) { $expectedText = [string]$expected }
                $actualText = ''
                if ($null -ne $actual) { $actualText = [string]$actual }
                if ($expectedText -ne $actualText) {
                    $issues.Add((T 'Windows 更新策略未恢复: ') + $name)
                }
            }
        }
    } catch {
        $issues.Add((T 'Windows 更新策略校验失败: ') + $_.Exception.Message)
    }

    try {
        $currentTasks = Get-TaskSnapshot
        if (-not $script:LastTaskSnapshotComplete) {
            $issues.Add((T '无法完整枚举 Windows 更新任务，无法确认恢复完整。'))
        }
        $currentIndex = @{}
        foreach ($task in $currentTasks) {
            if (-not $task) { continue }
            $key = (([string]$task.TaskPath).TrimEnd('\') + '\' + ([string]$task.TaskName)).ToLowerInvariant()
            $currentIndex[$key] = $task
        }
        $expectedTasks = @()
        if ($backupValid -and $backup.Tasks) {
            foreach ($task in @($backup.Tasks)) {
                if ($task -and $task.PSObject.Properties['TaskPath'] -and $task.PSObject.Properties['TaskName']) { $expectedTasks += $task }
            }
        }
        if ($expectedTasks.Count -gt 0) {
            foreach ($task in $expectedTasks) {
                $key = (([string]$task.TaskPath).TrimEnd('\') + '\' + ([string]$task.TaskName)).ToLowerInvariant()
                if (-not $currentIndex.ContainsKey($key)) {
                    # Windows feature updates may remove/rename update tasks. A task that no longer
                    # exists cannot be restored by this tool and must not block uninstall forever.
                    continue
                }
                # Only fail when a task that was enabled in the backup is still disabled. Extra
                # disabled tasks introduced by Windows are not evidence of a failed restore.
                if ([string]$task.State -ne 'Disabled' -and [string]$currentIndex[$key].State -eq 'Disabled') {
                    $issues.Add((T '更新任务仍处于禁用状态: ') + [string]$task.TaskPath + [string]$task.TaskName)
                }
            }
        } else {
            # Without a usable backup task baseline, Invoke-Unlock uses the fallback that asks
            # for every currently enumerated update task to be Ready. Any task still Disabled is
            # therefore an unhandled leftover, not harmless Windows drift.
            foreach ($task in $currentTasks) {
                if (-not $task -or [string]$task.State -ne 'Disabled') { continue }
                $issues.Add((T '更新任务仍处于禁用状态: ') + [string]$task.TaskPath + [string]$task.TaskName)
            }
        }
    } catch {
        $issues.Add((T '更新任务状态校验失败: ') + $_.Exception.Message)
    }

    try {
        if (Test-Path -LiteralPath $script:UpdateModeMarker) {
            $issues.Add((T '更新模式标记仍存在。'))
        }
    } catch { }
    try {
        if (Get-ScheduledTask -TaskName $script:AutoRelockTaskName -ErrorAction SilentlyContinue) {
            $issues.Add((T '更新超时守护任务仍存在。'))
        }
    } catch { }

    return [pscustomobject]@{
        Success = ($issues.Count -eq 0)
        Issues = @($issues.ToArray())
        BackupValid = $backupValid
    }
}

function Get-UpdateDiagnostics {
    $discovery = $null
    $discoveryError = ''
    try { $discovery = Get-UpdateDiscovery } catch { $discoveryError = [string]$_.Exception.Message }
    $check = Get-LockSelfCheck -Discovery $discovery
    $isAdmin = Test-IsAdministrator
    $updateMode = Test-UpdateModeActive
    $discoveryReady = $false
    if ($discovery) {
        $completeFlag = $false
        $savedFlag = $false
        if ($discovery.PSObject.Properties['Complete']) { $completeFlag = [bool]$discovery.Complete }
        if ($discovery.PSObject.Properties['Saved']) { $savedFlag = [bool]$discovery.Saved }
        $discoveryReady = [bool]($completeFlag -and $savedFlag)
    }
    $backup = Read-Backup
    $backupValid = $false
    if ($backup) { try { $backupValid = Test-BackupIntegrity -Backup $backup } catch { $backupValid = $false } }
    $state = $check.State
    $repairable = $false
    $repairMode = 'None'
    $blockedReason = ''
    if (-not $isAdmin) {
        $blockedReason = (T '需要管理员权限才能完整诊断和修复系统级配置。')
    } elseif ($updateMode) {
        $blockedReason = (T '当前处于更新模式，请先完成或取消更新。')
    } elseif (-not $discovery) {
        $blockedReason = (T '自动查找失败，无法确认全部 Windows 更新组件，已禁用自动修复。')
        if ($discoveryError) { $blockedReason += ' ' + $discoveryError }
    } elseif (-not [bool]$discovery.Complete) {
        $blockedReason = (T '自动查找不完整，无法确认全部 Windows 更新组件；请检查服务注册表、策略树和任务计划程序访问权限后重新查找。')
    } elseif (-not $discoveryReady) {
        $blockedReason = (T '自动查找结果未能保存到 discovery.json，无法确认后续目标；请检查 ProgramData 目录权限后重新查找。')
    } elseif ($check.Healthy) {
        $blockedReason = (T '未发现需要修复的问题。')
    } else {
        $repairable = $true
        if (($state -eq 'Locked') -or ($state -eq 'Mixed')) {
            if ($backupValid) { $repairMode = 'Reapply' } else { $repairMode = 'Rebuild' }
        } else {
            $repairMode = 'Relock'
        }
    }
    $extraServices = @()
    $extraTasks = @()
    $extraPolicies = @()
    if ($discovery) {
        if ($discovery.PSObject.Properties['Services'] -and $discovery.Services) { $extraServices = @($discovery.Services | Where-Object { -not $_.IsBaseline }) }
        if ($discovery.PSObject.Properties['Tasks'] -and $discovery.Tasks) { $extraTasks = @($discovery.Tasks | Where-Object { -not $_.IsBaseline }) }
        if ($discovery.PSObject.Properties['Policies'] -and $discovery.Policies) { $extraPolicies = @($discovery.Policies | Where-Object { -not $_.IsBaseline }) }
    }
    return [pscustomobject]@{
        CheckedAt = (Get-Date).ToString('o')
        IsAdmin = [bool]$isAdmin
        UpdateMode = [bool]$updateMode
        State = $state
        SelfCheck = $check
        Discovery = $discovery
        DiscoveryError = $discoveryError
        BackupValid = [bool]$backupValid
        DiscoveryReady = [bool]$discoveryReady
        Repairable = [bool]$repairable
        RepairMode = $repairMode
        RepairBlockedReason = $blockedReason
        ExtraServices = $extraServices
        ExtraTasks = $extraTasks
        ExtraPolicies = $extraPolicies
    }
}

function Invoke-UpdateRepair {
    $actions = New-Object System.Collections.Generic.List[string]
    $before = $null
    $after = $null
    $mode = 'None'
    $errorText = ''
    try {
        if (-not (Test-IsAdministrator)) { throw (T '需要管理员权限才能修复系统级配置。') }
        if (Test-UpdateModeActive) { throw (T '当前处于更新模式，请先完成或取消更新，再尝试修复。') }
        $discovery = $null
        $discoveryError = ''
        try { $discovery = Get-UpdateDiscovery } catch { $discoveryError = [string]$_.Exception.Message }
        if (-not $discovery) {
            $msg = (T '自动查找失败，无法确认全部 Windows 更新组件，已停止自动修复。')
            if ($discoveryError) { $msg += ' ' + $discoveryError }
            throw $msg
        }
        if (-not [bool]$discovery.Complete) { throw (T '自动查找不完整，无法确认全部 Windows 更新组件，已停止自动修复。请检查服务注册表、策略树和任务计划程序访问权限后重试。') }
        if (-not ($discovery.PSObject.Properties['Saved'] -and [bool]$discovery.Saved)) { throw (T '自动查找结果未能保存到 discovery.json，已停止自动修复。请检查 ProgramData 目录权限后重试。') }
        $before = Get-LockSelfCheck -Discovery $discovery
        if ($before.Healthy) {
            return [pscustomobject]@{
                Success = $true
                Mode = 'None'
                StateBefore = $before.State
                StateAfter = $before.State
                Actions = @()
                RemainingIssues = @()
                Message = (T '未发现需要修复的问题。')
                SelfCheck = $before
            }
        }
        $backup = Read-Backup
        $backupValid = $false
        if ($backup) { try { $backupValid = Test-BackupIntegrity -Backup $backup } catch { $backupValid = $false } }
        $stateBefore = $before.State
        if (($stateBefore -eq 'Locked') -or ($stateBefore -eq 'Mixed')) {
            if ($backupValid) {
                $mode = 'Reapply'
                $actions.Add((T '重新应用 Windows 更新锁定'))
                Write-AppLog (T '开始自动修复：重新应用 Windows 更新锁定...')
                Invoke-Lock
            } else {
                $mode = 'Rebuild'
                $actions.Add((T '执行永久解锁并恢复 Windows 默认'))
                $actions.Add((T '重新锁定并建立新的备份'))
                Write-AppLog (T '开始自动修复：备份不可用，先永久解锁再重新锁定...')
                Invoke-Unlock
                Invoke-Lock
            }
        } else {
            $mode = 'Relock'
            $actions.Add((T '锁定 Windows 更新并建立备份'))
            Write-AppLog (T '开始自动修复：重新锁定 Windows 更新...')
            Invoke-Lock
        }
        $afterDiscovery = $null
        $afterDiscoveryError = ''
        try { $afterDiscovery = Get-UpdateDiscovery } catch { $afterDiscoveryError = [string]$_.Exception.Message; Write-AppLog ((T '修复后自动查找更新组件失败: ') + $afterDiscoveryError) 'WARN' }
        $after = Get-LockSelfCheck -Discovery $afterDiscovery
        $afterDiscoveryReady = $false
        if ($afterDiscovery) {
            $afterComplete = $false
            $afterSaved = $false
            if ($afterDiscovery.PSObject.Properties['Complete']) { $afterComplete = [bool]$afterDiscovery.Complete }
            if ($afterDiscovery.PSObject.Properties['Saved']) { $afterSaved = [bool]$afterDiscovery.Saved }
            $afterDiscoveryReady = [bool]($afterComplete -and $afterSaved)
        }
        $remainingIssues = @($after.Issues)
        if (-not $afterDiscoveryReady) { $remainingIssues = @($remainingIssues) + @((T '修复后的自动查找不完整或未能保存，无法确认全部更新组件')) }
        $success = [bool]($after.Healthy -and $afterDiscoveryReady)
        $message = (T '修复完成，当前锁定与备份状态正常。')
        if (-not $success) { $message = (T '修复后仍有问题，请查看剩余问题。') }
        return [pscustomobject]@{
            Success = $success
            Mode = $mode
            StateBefore = $stateBefore
            StateAfter = $after.State
            Actions = @($actions)
            RemainingIssues = @($remainingIssues)
            Message = $message
            SelfCheck = $after
        }
    } catch {
        $errorText = [string]$_.Exception.Message
        if (-not $after) { try { $after = Get-LockSelfCheck } catch { } }
        $remaining = @()
        if ($after) { $remaining = @($after.Issues) }
        if ($errorText) { $remaining = @($remaining) + @($errorText) }
        $stateBeforeValue = ''
        if ($before) { $stateBeforeValue = $before.State }
        $stateAfterValue = ''
        if ($after) { $stateAfterValue = $after.State }
        return [pscustomobject]@{
            Success = $false
            Mode = $mode
            StateBefore = $stateBeforeValue
            StateAfter = $stateAfterValue
            Actions = @($actions)
            RemainingIssues = @($remaining)
            Message = ((T '修复未完成: ') + $errorText)
            SelfCheck = $after
        }
    }
}

function Get-UpdateResultText {
    param($Code)
    switch ([int]$Code) {
        0 { return (T '未开始') }
        1 { return (T '进行中') }
        2 { return (T '成功') }
        3 { return (T '部分成功（有错误）') }
        4 { return (T '失败') }
        5 { return (T '已中止') }
        default { return ((T '代码 ') + $Code) }
    }
}

function Invoke-UpdateFlow {
    param([switch]$DryRunMode, [switch]$IncludeFeature)
    Write-AppLog (T '进入“我要更新”流程...')
    try {
        Register-UpdateWatchdog -Minutes $script:UpdateWatchdogMinutes
        Enter-UpdateMode
        Clear-PauseSettings
        try { Start-Service -Name 'wuauserv' -ErrorAction Stop } catch { Write-AppLog ((T '启动 wuauserv 失败: ') + $_.Exception.Message) 'WARN' }

        $session = New-Object -ComObject Microsoft.Update.Session
        $searcher = $session.CreateUpdateSearcher()
        Write-Host (T '正在向 Windows 更新查询可用更新...')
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
            Write-Host ((T '已隐藏 ') + $hiddenFeatures + (T ' 个功能更新/大版本升级（用 -IncludeFeatureUpdates 可显示）。'))
        }
        if ($items.Count -eq 0) {
            Write-AppLog (T '没有可用更新。')
            return
        }
        Write-Host ''
        Write-Host (T '可用更新:')
        for ($i = 0; $i -lt $items.Count; $i++) {
            $it = $items[$i]
            $kind = (T '软件')
            if ($it.Type -eq 2) {
                $kind = (T '驱动')
                if ($it.DriverClass) { $kind = $kind + '/' + $it.DriverClass }
            }
            $kbText = ''
            if ($it.KB) { $kbText = ' KB=' + $it.KB }
            Write-Host ("  [" + ($i + 1) + "] " + $it.Title + " | " + $kind + $kbText + " | " + $it.SizeMB + " MB")
        }
        Write-Host ''
        if ($DryRunMode) {
            Write-AppLog (T 'DryRun：只列出更新，不下载不安装。')
            return
        }
        $indices = $null
        while ($true) {
            $answer = Read-Host (T '输入要安装的编号（如 1,3）; a=全部; q/回车=取消')
            if ([string]::IsNullOrWhiteSpace($answer) -or $answer.Trim().ToLower() -eq 'q') {
                Write-AppLog (T '用户取消了本次更新。')
                return
            }
            if ($answer.Trim().ToLower() -eq 'a') {
                $indices = @(0..($items.Count - 1))
                break
            }
            $parts = $answer -split '[,\uFF0C\s]+' | Where-Object { $_ -ne '' }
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
            Write-Host (T '输入无效，请重试。')
        }
        if ((Get-OverallState) -ne 'Unlocked') {
            Write-AppLog (T '更新会话已超时并重新上锁，请重新运行更新流程。') 'WARN'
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
        Write-AppLog ((T '开始下载 ') + $collection.Count + (T ' 个更新（Windows 更新仍处于解锁状态）...'))
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $collection
        $downloadResult = $downloader.Download()
        Write-AppLog ((T '下载结果: ') + (Get-UpdateResultText $downloadResult.ResultCode) + (T ' (代码 ') + $downloadResult.ResultCode + ")")
        if ([int]$downloadResult.ResultCode -notin 2, 3) {
            Write-AppLog (T '下载没有成功，本次不安装。') 'ERROR'
            return
        }
        Write-AppLog (T '开始安装...')
        $installer = $session.CreateUpdateInstaller()
        $installer.Updates = $collection
        $installResult = $installer.Install()
        Write-AppLog ((T '安装结果: ') + (Get-UpdateResultText $installResult.ResultCode) + (T ' (代码 ') + $installResult.ResultCode + (T ')，需要重启: ') + $installResult.RebootRequired)
        for ($i = 0; $i -lt $collection.Count; $i++) {
            $ur = $installResult.GetUpdateResult($i)
            Write-Host ("  " + $collection.Item($i).Title + " -> " + (Get-UpdateResultText $ur.ResultCode) + (T '，需要重启=') + $ur.RebootRequired)
        }
        if ($installResult.RebootRequired) {
            Write-Host (T '系统需要重启才能完成安装；本工具会先重新上锁，重启后已暂存的更新会继续完成。')
        }
    } catch {
        Write-AppLog ((T '更新流程出错: ') + $_.Exception.Message) 'ERROR'
    } finally {
        if ((Get-OverallState) -ne 'Locked') {
            Write-AppLog (T '更新流程结束，正在重新上锁...')
            Invoke-Lock
        }
        Remove-UpdateWatchdog
    }
}

function Show-Help {
    Write-Host ('WinUpdateLock v' + $script:Version)
    Write-Host (T '默认永久锁定 Windows 更新；想更新时用“我要更新”，更新完自动再锁。')
    Write-Host ''
    Write-Host (T '用法:')
    Write-Host (T '  UpdateLock.GUI.cmd             打开图形界面（推荐）')
    Write-Host (T '  UpdateLock.cmd                 打开命令行菜单')
    Write-Host (T '  UpdateLock.ps1 -Action lock    上锁（自动备份原状态）')
    Write-Host (T '  UpdateLock.ps1 -Action unlock  永久解锁，恢复系统的正常更新')
    Write-Host (T '  UpdateLock.ps1 -Action update  临时解锁 -> 选择更新 -> 安装 -> 自动上锁')
    Write-Host (T '  UpdateLock.ps1 -Action status  查看状态')
    Write-Host (T '  UpdateLock.ps1 -Action selfcheck   自检 Windows 更新锁状态')
    Write-Host (T '  UpdateLock.ps1 -Action checkupdate  检查 WinUpdateLock 自身更新')
    Write-Host (T '  UpdateLock.ps1 -Action updateapp    下载并安装 WinUpdateLock 自身更新')
    Write-Host ''
    Write-Host (T '更新流程参数:')
    Write-Host (T '  -DryRun                 只列出更新，不下载不安装')
    Write-Host (T '  -IncludeFeatureUpdates  显示 Windows 大版本升级（默认隐藏）')
    Write-Host (T '  -NoPause                执行完不按回车等待')
    Write-Host ''
    Write-Host (T '更新超时保护: 选择阶段 30 分钟 / 安装阶段 120 分钟，到期自动重新上锁。')
    Write-Host (T '更新模式期间自动更新任务/策略保持关闭，只下载/安装你明确选择的更新。')
    Write-Host (T 'GUI 快捷键: F1 帮助, F5 刷新, F6 诊断与修复, F7 开启/关闭每月更新提醒, F8 设置, Ctrl+F 筛选最近操作日志, Ctrl+E 我要更新, Ctrl+L 锁定, Ctrl+U 永久解锁, Ctrl+Shift+U 检查软件更新。')
    Write-Host ''
    Write-Host (T '文件必须放在一起: UpdateLock.ps1, UpdateLock.Core.ps1, UpdateLock.Runtime.ps1, UpdateLock.GUI.ps1, UpdateLock.GUI.cmd, SystemTaskAction.ps1, UpdateLock.Reminder.ps1, UpdateLock.Localization.ps1, UpdateLock.cmd, Uninstall.ps1, Uninstall.cmd, assets\win-updatelock.ico, locales\en-US.json')
    Write-Host ((T '备份和日志在: ') + $script:DataDir)
    Write-Host (T '注意: 长期不安装安全更新有安全风险；Windows 大版本升级后建议重新检查状态。')
}

function Show-Menu {
    while ($true) {
        Write-Host ''
        Write-Host ('========== WinUpdateLock v' + $script:Version + ' ==========')
        Write-Host ((T '当前状态: ') + (Get-OverallState))
        Write-Host (T '  1) 锁定 Windows 更新（默认）')
        Write-Host (T '  2) 我要更新...（解锁 -> 选择更新 -> 安装后自动再锁）')
        Write-Host (T '  3) 永久解锁（恢复系统默认更新）')
        Write-Host (T '  4) 查看状态')
        Write-Host (T '  5) 帮助')
        Write-Host (T '  0) 退出')
        $choice = Read-Host (T '请输入 0-5')
        switch ($choice) {
            '1' {
                if (Enter-UpdateOperationLock -Kind 'menu-lock') {
                    try { Invoke-Lock } finally { Exit-UpdateOperationLock }
                } else { Write-Host (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。') }
            }
            '2' {
                if (Enter-UpdateOperationLock -Kind 'menu-update') {
                    try { Invoke-UpdateFlow -DryRunMode:$DryRun -IncludeFeature:$IncludeFeatureUpdates } finally { Exit-UpdateOperationLock }
                } else { Write-Host (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。') }
            }
            '3' {
                $confirm = Read-Host (T '确认永久解锁？系统将恢复自动更新。输入 y 确认')
                if ($confirm -match '^(y|yes)$') {
                    if (Enter-UpdateOperationLock -Kind 'menu-unlock') {
                        try { Invoke-Unlock } finally { Exit-UpdateOperationLock }
                    } else { Write-Host (T '另一个 Windows 会话正在执行 Windows 更新操作，请稍后再试。') }
                } else { Write-Host (T '已取消。') }
            }
            '4' { Write-Get-Status }
            '5' { Show-Help }
            '0' { return }
            default { Write-Host (T '无效输入。') }
        }
        if ($choice -ne '0') { Read-Host (T '按回车继续') | Out-Null }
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
    if ($InstallResult.PSObject.Properties['Missing']) {
        $missing = @($InstallResult.Missing)
        if ($missing.Count -gt 0) { return $false }
    }
    if ($InstallResult.PSObject.Properties['Details']) {
        $details = @($InstallResult.Details)
        foreach ($detail in $details) {
            if (-not $detail -or -not $detail.PSObject.Properties['Code']) { return $false }
            $detailCode = -1
            try { $detailCode = [int]$detail.Code } catch { }
            if ($detailCode -ne 2) { return $false }
        }
        if ($InstallResult.PSObject.Properties['Selected']) {
            $selected = @($InstallResult.Selected)
            if ($selected.Count -gt 0 -and $details.Count -ne $selected.Count) { return $false }
        }
    }
    return $true
}

function Get-UpdateAutoRestartArguments {
    $comment = (T 'WinUpdateLock: Windows 更新需要重启，60 秒后自动重启。可用 shutdown /a 取消。')
    return ('/r /t 60 /c ' + (ConvertTo-WindowsCommandLineArgument -Value $comment))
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
            $result.Error = (T '没有找到匹配的待安装更新。')
            return [pscustomobject]$result
        }
        $downloader = $session.CreateUpdateDownloader()
        $downloader.Updates = $coll
        $dr = $downloader.Download()
        $result.DownloadCode = [int]$dr.ResultCode
        $result.DownloadText = Get-UpdateResultText $dr.ResultCode
        if ([int]$dr.ResultCode -notin 2, 3) {
            $result.Error = (T '下载失败。')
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
    if ($initialSettings) {
        [void](Set-AppUiLanguageSetting -Setting ([string]$initialSettings.Language))
    }
    if ($initialSettings -and $initialSettings.LogDir) {
        $script:LogDir = $initialSettings.LogDir
        $script:LogFile = Join-Path $script:LogDir 'update-lock.log'
    }
} catch { }
try { $script:DataDirResolutionWarning = Resolve-DataDirResolutionWarningText } catch { }
if ($script:DataDirResolutionWarning) {
    try { Write-AppLog ((T '数据目录引导文件异常: ') + $script:DataDirResolutionWarning) 'WARN' } catch { }
}

# Runtime deployment/migration helpers (loaded last so all Core helpers are available).
. (Join-Path $script:AppRoot 'UpdateLock.Runtime.ps1')

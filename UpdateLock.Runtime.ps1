# WinUpdateLock runtime deployment and migration helpers.
# Runtime files live in a protected directory (Program Files by default), never in the
# user-writable green package or an old clone. Entry scripts deploy/upgrade the runtime
# before launching it.

$script:RuntimeRootOverride = ''
$script:RuntimeDeploymentMutex = $null

function Get-UpdateRuntimeRoot {
    $root = [string]$script:RuntimeRootOverride
    if (-not $root) {
        $base = ''
        try { $base = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles) } catch { $base = '' }
        $regBase = ''
        try {
            $reg = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion' -Name 'ProgramW6432Dir' -ErrorAction SilentlyContinue
            if ($reg -and $reg.ProgramW6432Dir) { $regBase = [string]$reg.ProgramW6432Dir }
        } catch { }
        if (-not $regBase) {
            try {
                $reg = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion' -Name 'ProgramFilesDir' -ErrorAction SilentlyContinue
                if ($reg -and $reg.ProgramFilesDir) { $regBase = [string]$reg.ProgramFilesDir }
            } catch { }
        }
        if ($regBase) { $base = $regBase }
        if (-not $base) { throw (T '无法确定 Program Files 目录。') }
        $baseFull = [IO.Path]::GetFullPath($base)
        if ($baseFull.Length -gt 3) { $baseFull = $baseFull.TrimEnd('\') }
        $baseRoot = [IO.Path]::GetPathRoot($baseFull)
        if ($baseFull -notmatch '^[A-Za-z]:\\' -or ($baseRoot -and $baseFull.Equals($baseRoot, [System.StringComparison]::OrdinalIgnoreCase))) {
            throw ((T '受保护运行目录路径不安全: ') + $baseFull)
        }
        if (-not (Test-Path -LiteralPath $baseFull -PathType Container)) {
            throw ((T '受保护运行目录路径不安全: ') + $baseFull)
        }
        if (Test-AppPathHasReparsePoint -Path $baseFull) {
            throw ((T '受保护运行目录路径不安全: ') + $baseFull)
        }
        $root = Join-Path $baseFull 'WinUpdateLock'
    }
    $full = [IO.Path]::GetFullPath($root)
    if ($full.Length -gt 3) { $full = $full.TrimEnd('\') }
    return $full
}

function Get-UpdateRuntimeFileHash {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    $ext = [IO.Path]::GetExtension($Path).ToLowerInvariant()
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        if (@('.ps1', '.cmd', '.json', '.md', '.txt') -contains $ext) {
            $bytes = [System.IO.File]::ReadAllBytes($Path)
            $normalized = New-Object System.IO.MemoryStream
            try {
                for ($i = 0; $i -lt $bytes.Length; $i++) {
                    $b = $bytes[$i]
                    if ($b -eq 13 -and ($i + 1) -lt $bytes.Length -and $bytes[$i + 1] -eq 10) { continue }
                    $normalized.WriteByte($b)
                }
                $hashBytes = $sha.ComputeHash($normalized.ToArray())
            } finally {
                $normalized.Dispose()
            }
        } else {
            $stream = [System.IO.File]::OpenRead($Path)
            try { $hashBytes = $sha.ComputeHash($stream) } finally { $stream.Dispose() }
        }
        return ([System.BitConverter]::ToString($hashBytes) -replace '-', '').ToUpperInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Test-UpdateAppRootIsRuntime {
    param([string]$AppRoot = $script:AppRoot)
    if (-not $AppRoot) { return $false }
    try {
        $appFull = [IO.Path]::GetFullPath($AppRoot)
        if ($appFull.Length -gt 3) { $appFull = $appFull.TrimEnd('\') }
        return $appFull.Equals((Get-UpdateRuntimeRoot), [System.StringComparison]::OrdinalIgnoreCase)
    } catch { return $false }
}

function Get-UpdateRuntimeRequiredFiles {
    return @(
        'UpdateLock.Core.ps1',
        'UpdateLock.GUI.ps1',
        'UpdateLock.ps1',
        'UpdateLock.Runtime.ps1',
        'UpdateLock.Localization.ps1',
        'UpdateLock.Reminder.ps1',
        'SystemTaskAction.ps1',
        'UpdateLock.cmd',
        'UpdateLock.GUI.cmd',
        'Uninstall.ps1',
        'Uninstall.cmd',
        'locales\en-US.json',
        'assets\win-updatelock.ico'
    )
}

function Test-UpdateRuntimeRelativePathAllowed {
    param([string]$RelativePath)
    if ([string]::IsNullOrWhiteSpace($RelativePath)) { return $false }
    $rel = ([string]$RelativePath).Replace('/', '\')
    if ($rel -match '^[A-Za-z]:' -or $rel.StartsWith('\')) { return $false }
    if ($rel -match '(^|\\)\.\.(\\|$)') { return $false }
    if ($rel -match '(^|\\)\.git(\\|$)') { return $false }
    if ($rel -match '^(UpdateLock(\.(Core|GUI|Runtime|Localization|Reminder))?\.ps1|SystemTaskAction\.ps1|Uninstall\.ps1)$') { return $true }
    if ($rel -match '^(UpdateLock(\.GUI)?\.cmd|Uninstall\.cmd)$') { return $true }
    if ($rel -match '^locales\\[A-Za-z0-9._-]+\.json$') { return $true }
    if ($rel -match '^assets\\[A-Za-z0-9._-]+\.(ico|png)$') { return $true }
    if ($rel -match '^docs\\(screenshot-[A-Za-z0-9._-]+\.png|RELEASE_NOTES[A-Za-z0-9._-]*\.md|TESTING\.md)$') { return $true }
    if ($rel -match '^docs\\vm-acceptance\\[A-Za-z0-9._-]+$') { return $true }
    if ($rel -match '^(README\.md|README\.en\.md|CHANGELOG\.md|LICENSE|release-manifest\.json)$') { return $true }
    if ($rel -eq '0-先看我.txt' -or $rel -eq '1-一键安装并启动.cmd') { return $true }
    return $false
}

function Get-UpdateRuntimePayloadFiles {
    $files = New-Object System.Collections.Generic.List[string]
    foreach ($rel in @(Get-UpdateRuntimeRequiredFiles)) { $files.Add($rel) }
    foreach ($rel in @(
        'README.md', 'README.en.md', 'CHANGELOG.md', 'LICENSE',
        'assets\win-updatelock-preview.png'
    )) {
        $files.Add($rel)
    }
    foreach ($rel in @('0-先看我.txt', '1-一键安装并启动.cmd')) {
        if (Test-Path -LiteralPath (Join-Path $script:AppRoot $rel) -PathType Leaf) { $files.Add($rel) }
    }
    try {
        if (Test-Path -LiteralPath (Join-Path $script:AppRoot 'docs') -PathType Container) {
            foreach ($item in @(Get-ChildItem -LiteralPath (Join-Path $script:AppRoot 'docs') -File -Force -ErrorAction SilentlyContinue | Sort-Object Name)) {
                if ($item.Name -match '^screenshot-[A-Za-z0-9._-]+\.png$' -or $item.Name -match '^RELEASE_NOTES[A-Za-z0-9._-]*\.md$' -or $item.Name -eq 'TESTING.md') {
                    $files.Add(('docs\' + $item.Name))
                }
            }
        }
        $acceptanceDir = Join-Path $script:AppRoot 'docs\vm-acceptance'
        if (Test-Path -LiteralPath $acceptanceDir -PathType Container) {
            foreach ($item in @(Get-ChildItem -LiteralPath $acceptanceDir -File -Force -ErrorAction SilentlyContinue | Sort-Object Name)) {
                if ($item.Name -match '^[A-Za-z0-9._-]+$') { $files.Add(('docs\vm-acceptance\' + $item.Name)) }
            }
        }
    } catch { }
    return $files.ToArray()
}

function Read-UpdateReleaseManifest {
    param([string]$PackageRoot)
    $path = Join-Path $PackageRoot 'release-manifest.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    try {
        $manifest = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        throw ((T '无法读取绿色包清单: ') + $_.Exception.Message)
    }
    if (-not $manifest -or -not $manifest.PSObject.Properties['Version'] -or -not $manifest.PSObject.Properties['Files']) {
        throw (T '绿色包清单文件无效。')
    }
    return $manifest
}

function Get-UpdateRuntimePayload {
    param([string]$PackageRoot, [string]$ExpectedVersion = '')
    $root = [IO.Path]::GetFullPath($PackageRoot)
    if ($root.Length -gt 3) { $root = $root.TrimEnd('\') }
    $manifest = Read-UpdateReleaseManifest -PackageRoot $root
    if (-not $manifest) {
        throw (T '绿色包缺少 release-manifest.json，无法校验完整性。')
    }
    $entries = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    $required = @{}
    foreach ($rel in @(Get-UpdateRuntimeRequiredFiles)) { $required[([string]$rel).Replace('/', '\').ToLowerInvariant()] = $true }
    $manifestVersion = [string]$manifest.Version
    $expected = $ExpectedVersion
    if (-not $expected) { $expected = [string]$script:Version }
    if ($manifestVersion -ne $expected) {
        throw ((T '绿色包清单版本与程序版本不一致: ') + $manifestVersion + ' != ' + $expected)
    }
    foreach ($file in @($manifest.Files)) {
        if (-not $file -or -not $file.PSObject.Properties['Path'] -or -not $file.PSObject.Properties['Sha256']) {
            throw (T '绿色包清单文件无效。')
        }
        $rel = ([string]$file.Path).Replace('/', '\')
        if (-not (Test-UpdateRuntimeRelativePathAllowed -RelativePath $rel)) {
            throw ((T '绿色包中的文件路径不安全: ') + $rel)
        }
        if ($rel -ieq 'release-manifest.json') { throw (T '绿色包清单文件无效。') }
        $key = $rel.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { throw ((T '绿色包清单包含重复文件: ') + $rel) }
        $seen[$key] = $true
        $full = Join-Path $root $rel
        if (-not (Test-UpdatePathUnder -Path $full -Root $root)) { throw ((T '绿色包中的文件路径不安全: ') + $rel) }
        if (Test-AppPathHasReparsePoint -Path $full) { throw ((T '绿色包中的文件路径不安全: ') + $rel) }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw ((T '绿色包缺少必需文件: ') + $rel) }
        $actualHash = Get-UpdateRuntimeFileHash -Path $full
        if (-not $actualHash.Equals([string]$file.Sha256, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw ((T '绿色包文件哈希校验失败: ') + $rel)
        }
        $entries.Add([pscustomobject]@{ Path = $rel; FullName = $full; Sha256 = $actualHash; Bytes = [long](Get-Item -LiteralPath $full -Force).Length })
    }
    foreach ($relKey in $required.Keys) {
        if (-not $seen.ContainsKey($relKey)) { throw ((T '绿色包缺少必需文件: ') + $relKey) }
    }
    $manifestPath = Join-Path $root 'release-manifest.json'
    if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        $entries.Add([pscustomobject]@{
            Path = 'release-manifest.json'
            FullName = $manifestPath
            Sha256 = Get-UpdateRuntimeFileHash -Path $manifestPath
            Bytes = [long](Get-Item -LiteralPath $manifestPath -Force).Length
        })
    }
    foreach ($entry in $entries) {
        if ($entry.Path -match '\.ps1$') {
            $tokens = $null
            $errors = $null
            [System.Management.Automation.Language.Parser]::ParseFile($entry.FullName, [ref]$tokens, [ref]$errors) | Out-Null
            if ($errors -and $errors.Count -gt 0) {
                throw ((T '绿色包中的脚本无法通过语法检查: ') + $entry.Path)
            }
        }
    }
    return [pscustomobject]@{ Files = $entries.ToArray(); ManifestPresent = $true }
}

function Test-UpdateRuntimeManifest {
    param([string]$Root)
    if (-not $Root -or -not (Test-Path -LiteralPath $Root -PathType Container)) { return $false }
    try {
        $manifest = Read-UpdateReleaseManifest -PackageRoot $Root
        if (-not $manifest) { return $false }
        $runtimeVersion = Read-UpdateRuntimeVersionFile -RuntimeRoot $Root
        if (-not $runtimeVersion -or ([string]$manifest.Version) -ne $runtimeVersion) { return $false }
        $seen = @{}
        foreach ($file in @($manifest.Files)) {
            if (-not $file -or -not $file.PSObject.Properties['Path'] -or -not $file.PSObject.Properties['Sha256']) { return $false }
            $rel = ([string]$file.Path).Replace('/', '\')
            if (-not (Test-UpdateRuntimeRelativePathAllowed -RelativePath $rel)) { return $false }
            if ($rel -ieq 'release-manifest.json') { return $false }
            $key = $rel.ToLowerInvariant()
            if ($seen.ContainsKey($key)) { return $false }
            $seen[$key] = $true
            $full = Join-Path $Root $rel
            if (-not (Test-UpdatePathUnder -Path $full -Root $Root)) { return $false }
            if (Test-AppPathHasReparsePoint -Path $full) { return $false }
            if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return $false }
            $actualHash = Get-UpdateRuntimeFileHash -Path $full
            if (-not $actualHash.Equals([string]$file.Sha256, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
        }
        foreach ($rel in @(Get-UpdateRuntimeRequiredFiles)) {
            if (-not $seen.ContainsKey(([string]$rel).Replace('/', '\').ToLowerInvariant())) { return $false }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $Root 'release-manifest.json') -PathType Leaf)) { return $false }
        $rootFull = [IO.Path]::GetFullPath($Root)
        if ($rootFull.Length -gt 3) { $rootFull = $rootFull.TrimEnd('\') }
        $rootPrefix = $rootFull + '\'
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($rootFull)
        while ($stack.Count -gt 0) {
            $current = $stack.Pop()
            foreach ($child in @(Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop)) {
                if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
                if ($child.PSIsContainer) { $stack.Push($child.FullName); continue }
                if (@('.ps1', '.psm1', '.cmd', '.bat', '.exe', '.dll', '.vbs', '.js', '.com', '.scr', '.msi') -contains $child.Extension.ToLowerInvariant()) {
                    $rel = $child.FullName.Substring($rootPrefix.Length).Replace('/', '\')
                    if (-not $seen.ContainsKey($rel.ToLowerInvariant())) { return $false }
                }
            }
        }
        return $true
    } catch { return $false }
}

function Read-UpdateRuntimeVersionFile {
    param([string]$RuntimeRoot, [string]$RelativePath = 'UpdateLock.Core.ps1')
    if (-not $RuntimeRoot -or -not $RelativePath) { return '' }
    $path = Join-Path $RuntimeRoot $RelativePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return '' }
    try {
        $text = Get-Content -LiteralPath $path -Raw -Encoding UTF8
        if ($text -match "Version\s*=\s*'([0-9]+\.[0-9]+\.[0-9]+)'") { return $Matches[1] }
    } catch { }
    return ''
}

function Get-UpdateRuntimeInstalledInfo {
    param([string]$RuntimeRoot = '')
    if (-not $RuntimeRoot) { $RuntimeRoot = Get-UpdateRuntimeRoot }
    $info = [ordered]@{
        Root = $RuntimeRoot
        Exists = $false
        IsReparse = $false
        Version = ''
        RequiredPresent = $false
        ManifestValid = $false
        OwnerTrusted = $false
        Protected = $false
        Healthy = $false
        Reason = ''
    }
    try {
        if (-not (Test-Path -LiteralPath $RuntimeRoot)) { $info.Reason = 'not-exists'; return [pscustomobject]$info }
        $info.Exists = $true
        if (Test-AppPathHasReparsePoint -Path $RuntimeRoot) { $info.IsReparse = $true; $info.Reason = 'reparse'; return [pscustomobject]$info }
        $info.Version = Read-UpdateRuntimeVersionFile -RuntimeRoot $RuntimeRoot
        if (-not $info.Version) { $info.Reason = 'version-unreadable'; return [pscustomobject]$info }
        $missing = $false
        foreach ($rel in @(Get-UpdateRuntimeRequiredFiles)) {
            if (-not (Test-Path -LiteralPath (Join-Path $RuntimeRoot $rel) -PathType Leaf)) { $missing = $true; break }
        }
        $info.RequiredPresent = -not $missing
        if ($missing) { $info.Reason = 'required-missing'; return [pscustomobject]$info }
        try { $info.ManifestValid = [bool](Test-UpdateRuntimeManifest -Root $RuntimeRoot) } catch { $info.ManifestValid = $false }
        if (-not $info.ManifestValid) { $info.Reason = 'manifest-invalid'; return [pscustomobject]$info }
        try { $info.OwnerTrusted = [bool](Test-AppTrustedPathOwner -Path $RuntimeRoot) } catch { $info.OwnerTrusted = $false }
        if (-not $info.OwnerTrusted) { $info.Reason = 'owner-untrusted'; return [pscustomobject]$info }
        try { $info.Protected = [bool](Test-UpdateRuntimeTreeProtected -Path $RuntimeRoot) } catch { $info.Protected = $false }
        if (-not $info.Protected) { $info.Reason = 'acl-unsafe'; return [pscustomobject]$info }
        $info.Healthy = $true
        $info.Reason = ''
    } catch {
        $info.Reason = 'check-failed: ' + $_.Exception.Message
    }
    return [pscustomobject]$info
}

function Test-UpdateRuntimeIsOurs {
    param([string]$RuntimeRoot)
    if (-not (Test-Path -LiteralPath $RuntimeRoot -PathType Container)) { return $false }
    try {
        $children = @(Get-ChildItem -LiteralPath $RuntimeRoot -Force -ErrorAction Stop)
        if ($children.Count -eq 0) { return $true }
        return (Test-Path -LiteralPath (Join-Path $RuntimeRoot 'UpdateLock.Core.ps1') -PathType Leaf)
    } catch { return $false }
}

function Test-UpdateRuntimeTreeProtected {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $false }
    $writeMask = [int]0x2 -bor [int]0x4 -bor [int]0x10 -bor [int]0x40 -bor [int]0x100 -bor [int]0x10000 -bor [int]0x40000 -bor [int]0x80000 -bor [int]0x10000000 -bor [int]0x40000000
    $allowedFull = @('S-1-5-18', 'S-1-5-32-544')
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($Path)
    while ($stack.Count -gt 0) {
        $current = $stack.Pop()
        $item = $null
        try { $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop } catch { return $false }
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
        $acl = $null
        try { $acl = Get-Acl -LiteralPath $current -ErrorAction Stop } catch { return $false }
        $ownerSid = ''
        try { $ownerSid = $acl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value } catch { $ownerSid = '' }
        if ($allowedFull -notcontains $ownerSid) { return $false }
        try {
            $rules = $acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])
            foreach ($rule in $rules) {
                if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) { continue }
                $sid = [string]$rule.IdentityReference.Value
                if ($allowedFull -contains $sid) { continue }
                if (([int]$rule.FileSystemRights -band $writeMask) -ne 0) { return $false }
            }
        } catch { return $false }
        if ($item.PSIsContainer) {
            foreach ($child in @(Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop)) {
                if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
                if ($child.PSIsContainer) { $stack.Push($child.FullName) }
                else {
                    # Validate files immediately.
                    $fileAcl = $null
                    try { $fileAcl = Get-Acl -LiteralPath $child.FullName -ErrorAction Stop } catch { return $false }
                    $fileOwner = ''
                    try { $fileOwner = $fileAcl.GetOwner([System.Security.Principal.SecurityIdentifier]).Value } catch { $fileOwner = '' }
                    if ($allowedFull -notcontains $fileOwner) { return $false }
                    try {
                        foreach ($rule in $fileAcl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])) {
                            if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) { continue }
                            $sid = [string]$rule.IdentityReference.Value
                            if ($allowedFull -contains $sid) { continue }
                            if (([int]$rule.FileSystemRights -band $writeMask) -ne 0) { return $false }
                        }
                    } catch { return $false }
                }
            }
        }
    }
    return $true
}

function Set-UpdateRuntimeTreeAcl {
    param([string]$Path)
    if (-not $Path) { throw (T '受保护运行目录路径不能为空。') }
    if (Test-AppPathHasReparsePoint -Path $Path) { throw ((T '受保护运行目录路径不安全: ') + $Path) }
    $target = [IO.Path]::GetFullPath($Path)
    if ($target.Length -gt 3) { $target = $target.TrimEnd('\') }
    $systemSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
    $adminSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $userSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-545')
    $allowWrite = @()
    try {
        $items = New-Object System.Collections.Generic.List[object]
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($target)
        while ($stack.Count -gt 0) {
            $current = $stack.Pop()
            $item = Get-Item -LiteralPath $current -Force -ErrorAction Stop
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ((T '受保护运行目录包含符号链接或目录联接: ') + $current) }
            $items.Add($item)
            if ($item.PSIsContainer) {
                foreach ($child in @(Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop)) {
                    if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ((T '受保护运行目录包含符号链接或目录联接: ') + $child.FullName) }
                    if ($child.PSIsContainer) { $stack.Push($child.FullName) }
                    else {
                        if (($child.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ((T '受保护运行目录包含符号链接或目录联接: ') + $child.FullName) }
                        $items.Add($child)
                    }
                }
            }
        }
        foreach ($item in $items) {
            $isDir = [bool]$item.PSIsContainer
            if ($isDir) {
                $acl = New-Object System.Security.AccessControl.DirectorySecurity
                $inherit = [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
            } else {
                $acl = New-Object System.Security.AccessControl.FileSecurity
                $inherit = [System.Security.AccessControl.InheritanceFlags]::None
            }
            $acl.SetAccessRuleProtection($true, $false)
            $prop = [System.Security.AccessControl.PropagationFlags]::None
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($systemSid, [System.Security.AccessControl.FileSystemRights]::FullControl, $inherit, $prop, [System.Security.AccessControl.AccessControlType]::Allow)))
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($adminSid, [System.Security.AccessControl.FileSystemRights]::FullControl, $inherit, $prop, [System.Security.AccessControl.AccessControlType]::Allow)))
            $userRights = [System.Security.AccessControl.FileSystemRights]::ReadAndExecute -bor [System.Security.AccessControl.FileSystemRights]::Synchronize
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($userSid, $userRights, $inherit, $prop, [System.Security.AccessControl.AccessControlType]::Allow)))
            $acl.SetOwner($adminSid)
            Set-Acl -LiteralPath $item.FullName -AclObject $acl -ErrorAction Stop
        }
    } catch {
        throw ((T '无法设置受保护运行目录权限: ') + $_.Exception.Message)
    }
}

function Get-UpdateRunningAppProcesses {
    param([string]$PackageRoot = '')
    $all = @()
    try { $all = @(Get-CimInstance Win32_Process -ErrorAction Stop) } catch {
        throw ((T '无法检查正在运行的 WinUpdateLock 进程: ') + $_.Exception.Message)
    }
    $byId = @{}
    foreach ($proc in $all) {
        try { $byId[[int]$proc.ProcessId] = $proc } catch { }
    }
    $exclude = @{}
    $exclude[[int]$PID] = $true
    $packageKey = ''
    if ($PackageRoot) {
        try { $packageKey = [IO.Path]::GetFullPath($PackageRoot).TrimEnd('\') } catch { $packageKey = [string]$PackageRoot }
    }
    $currentId = [int]$PID
    for ($i = 0; $i -lt 16; $i++) {
        $proc = $byId[$currentId]
        if (-not $proc) { break }
        $parentId = 0
        try { $parentId = [int]$proc.ParentProcessId } catch { $parentId = 0 }
        if ($parentId -le 0 -or $exclude.ContainsKey($parentId)) { break }
        $parentProc = $byId[$parentId]
        if ($parentProc -and $packageKey -and ([string]$parentProc.CommandLine).IndexOf($packageKey, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $exclude[$parentId] = $true
        }
        $currentId = $parentId
    }
    $psPattern = '(?i)-File\s+"?[^"\r\n]*\\(?:UpdateLock(?:\.(?:GUI|Reminder|Core|Runtime))?\.ps1|SystemTaskAction\.ps1|Uninstall\.ps1)(?:"|\s|$)'
    $cmdPattern = '(?i)(?:^|\s|")(?:[^"\r\n]*\\)?(?:UpdateLock(?:\.GUI)?\.cmd|Uninstall\.cmd)(?:"|\s|$)'
    $result = New-Object System.Collections.Generic.List[object]
    foreach ($proc in $all) {
        $name = ([string]$proc.Name).ToLowerInvariant()
        if (@('powershell.exe', 'pwsh.exe', 'cmd.exe') -notcontains $name) { continue }
        $procId = 0
        try { $procId = [int]$proc.ProcessId } catch { continue }
        if ($exclude.ContainsKey($procId)) { continue }
        $cmd = [string]$proc.CommandLine
        if (-not $cmd) { continue }
        if (($name -eq 'cmd.exe' -and ($cmd -match $cmdPattern)) -or (($name -eq 'powershell.exe' -or $name -eq 'pwsh.exe') -and ($cmd -match $psPattern))) {
            $result.Add([pscustomobject]@{ ProcessId = $procId; Name = $name; CommandLine = $cmd })
        }
    }
    return $result.ToArray()
}

function Test-UpdateShortcutReferencesApp {
    param([string]$TargetPath, [string]$Arguments)
    $combined = ([string]$TargetPath) + ' ' + ([string]$Arguments)
    return [bool]($combined -match '(?i)UpdateLock\.GUI\.(ps1|cmd)')
}

function Test-UpdateShortcutOwnedByApp {
    param([string]$ShortcutPath, [string]$TargetPath, [string]$Arguments, [string]$Description = '', [string]$IconLocation = '')
    if (-not (Test-UpdateShortcutReferencesApp -TargetPath $TargetPath -Arguments $Arguments)) { return $false }
    $leaf = ''
    try { $leaf = Split-Path -Leaf $ShortcutPath } catch { $leaf = '' }
    if ($leaf -match '(?i)^Windows更新开关\.lnk$' -or $leaf -match '(?i)^WinUpdateLock.*\.lnk$') { return $true }
    if ((Test-UpdateShortcutReferencesApp -TargetPath $Description -Arguments '')) { return $true }
    if (([string]$Description) -match '(?i)WinUpdateLock|Windows更新开关') { return $true }
    if (([string]$IconLocation) -match '(?i)win-updatelock\.ico') { return $true }
    return $false
}

function Get-UpdateShortcutFolders {
    $folders = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    $addFolder = {
        param([string]$Path)
        if (-not $Path) { return }
        try { $full = [IO.Path]::GetFullPath($Path).TrimEnd('\') } catch { return }
        $key = $full.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { return }
        if (Test-Path -LiteralPath $full -PathType Container) { $seen[$key] = $true; $folders.Add($full) }
    }
    try { & $addFolder ([Environment]::GetFolderPath('Desktop')) } catch { }
    try { & $addFolder ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)) } catch { }
    try { & $addFolder (Join-Path ([Environment]::GetFolderPath('StartMenu')) 'Programs') } catch { }
    try { & $addFolder ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonPrograms)) } catch { }
    try {
        $appData = [Environment]::GetFolderPath('ApplicationData')
        if ($appData) { & $addFolder (Join-Path $appData 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar') }
    } catch { }
    return $folders.ToArray()
}

function Test-UpdateTaskQueryMissingError {
    param([string]$Message)
    return [bool](([string]$Message) -match '(?i)No MSFT_ScheduledTask|not found|NotFound|不存在|找不到|0x80070490|无法找到')
}

function Get-UpdateTaskRuntimeSpec {
    param([string]$TaskName, [string]$RuntimeRoot)
    if ($TaskName -eq $script:StartupTaskName) {
        return [pscustomobject]@{
            ScriptName = 'UpdateLock.GUI.ps1'
            Pattern = '(?i)UpdateLock\.GUI\.(ps1|cmd)'
            Arguments = ('-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $RuntimeRoot 'UpdateLock.GUI.ps1') + '" -Hidden')
        }
    }
    if ($TaskName -eq $script:ReminderTaskName) {
        return [pscustomobject]@{
            ScriptName = 'UpdateLock.Reminder.ps1'
            Pattern = '(?i)UpdateLock\.Reminder\.ps1'
            Arguments = ('-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $RuntimeRoot 'UpdateLock.Reminder.ps1') + '"')
        }
    }
    if ($TaskName -eq $script:AutoRelockTaskName) {
        return [pscustomobject]@{
            ScriptName = 'UpdateLock.ps1'
            Pattern = '(?i)UpdateLock\.(ps1|cmd)'
            Arguments = ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $RuntimeRoot 'UpdateLock.ps1') + '" -Action autolock -NoPause')
        }
    }
    return $null
}

function Update-UpdateRuntimeTaskReferences {
    param([string]$RuntimeRoot)
    $result = [ordered]@{ Updated = 0; Warnings = @(); Errors = @() }
    $warnings = New-Object System.Collections.Generic.List[string]
    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($taskName in @($script:StartupTaskName, $script:ReminderTaskName, $script:AutoRelockTaskName)) {
        $spec = Get-UpdateTaskRuntimeSpec -TaskName $taskName -RuntimeRoot $RuntimeRoot
        if (-not $spec) { continue }
        $task = $null
        try {
            $task = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
        } catch {
            $msg = [string]$_.Exception.Message
            if (Test-UpdateTaskQueryMissingError -Message $msg) { continue }
            $errors.Add(((T '无法查询计划任务: ') + $taskName + ': ' + $msg))
            continue
        }
        if (-not $task) { continue }
        $actions = @($task.Actions)
        if ($actions.Count -eq 0) { continue }
        $matching = $false
        foreach ($action in $actions) {
            $combined = ([string]$action.Execute) + ' ' + ([string]$action.Arguments)
            if ($combined -match $spec.Pattern) { $matching = $true; break }
        }
        if (-not $matching) { continue }
        $runtimeScript = Join-Path $RuntimeRoot $spec.ScriptName
        $newActions = New-Object System.Collections.Generic.List[object]
        $changed = $false
        foreach ($action in $actions) {
            $combined = ([string]$action.Execute) + ' ' + ([string]$action.Arguments)
            if ($combined -match $spec.Pattern) {
                $sameExecute = ([string]$action.Execute).Equals($script:PowerShellExePath, [System.StringComparison]::OrdinalIgnoreCase)
                $sameArgs = ([string]$action.Arguments).IndexOf($runtimeScript, [System.StringComparison]::OrdinalIgnoreCase) -ge 0
                $sameWorkingDir = ([string]$action.WorkingDirectory).Equals($RuntimeRoot, [System.StringComparison]::OrdinalIgnoreCase)
                if ($sameExecute -and $sameArgs -and $sameWorkingDir) {
                    $newActions.Add($action)
                } else {
                    $newActions.Add((New-ScheduledTaskAction -Execute $script:PowerShellExePath -Argument $spec.Arguments -WorkingDirectory $RuntimeRoot))
                    $changed = $true
                }
            } else {
                $newActions.Add($action)
            }
        }
        if (-not $changed) { continue }
        try {
            Set-ScheduledTask -TaskName $taskName -Action $newActions.ToArray() -ErrorAction Stop | Out-Null
            $verified = Get-ScheduledTask -TaskName $taskName -ErrorAction Stop
            $runtimeOk = $false
            foreach ($vAction in @($verified.Actions)) {
                $vCombined = ([string]$vAction.Execute) + ' ' + ([string]$vAction.Arguments)
                if ($vCombined -match $spec.Pattern -and
                    ([string]$vAction.Arguments).IndexOf($runtimeScript, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -and
                    ([string]$vAction.Execute).Equals($script:PowerShellExePath, [System.StringComparison]::OrdinalIgnoreCase) -and
                    ([string]$vAction.WorkingDirectory).Equals($RuntimeRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $runtimeOk = $true
                    break
                }
            }
            if (-not $runtimeOk) { throw (T '迁移后计划任务动作仍未指向受保护运行目录。') }
            $result.Updated++
        } catch {
            $errMsg = [string]$_.Exception.Message
            try {
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
                $warnings.Add(((T '无法迁移计划任务，已删除旧任务；请在设置中重新启用: ') + $taskName + ' (' + $errMsg + ')'))
            } catch {
                $errors.Add(((T '无法迁移计划任务: ') + $taskName + ': ' + $errMsg + '; ' + (T '删除失败: ') + $_.Exception.Message))
            }
        }
    }
    $result.Warnings = @($warnings.ToArray())
    $result.Errors = @($errors.ToArray())
    return [pscustomobject]$result
}

function Update-UpdateRuntimeShortcutReferences {
    param([string]$RuntimeRoot)
    $result = [ordered]@{ Updated = 0; Warnings = @(); Errors = @() }
    $warnings = New-Object System.Collections.Generic.List[string]
    $errors = New-Object System.Collections.Generic.List[string]
    $folders = @(Get-UpdateShortcutFolders)
    $runtimeGui = Join-Path $RuntimeRoot 'UpdateLock.GUI.ps1'
    $runtimeArgs = '-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $runtimeGui + '"'
    $iconSource = Join-Path $RuntimeRoot 'assets\win-updatelock.ico'
    $iconTarget = ''
    if (Test-Path -LiteralPath $script:DataDir -PathType Container) {
        try {
            $candidateIcon = Join-Path $script:DataDir 'win-updatelock.ico'
            if (Test-Path -LiteralPath $iconSource -PathType Leaf) {
                Copy-Item -LiteralPath $iconSource -Destination $candidateIcon -Force -ErrorAction SilentlyContinue
            }
            if (Test-Path -LiteralPath $candidateIcon -PathType Leaf) { $iconTarget = $candidateIcon }
        } catch { }
    }
    if (-not $iconTarget -and (Test-Path -LiteralPath $iconSource -PathType Leaf)) { $iconTarget = $iconSource }
    $wsh = $null
    try { $wsh = New-Object -ComObject WScript.Shell } catch { $wsh = $null }
    if (-not $wsh) {
        $errors.Add((T '无法创建快捷方式处理对象。'))
        $result.Errors = @($errors.ToArray())
        return [pscustomobject]$result
    }
    foreach ($folder in $folders) {
        foreach ($lnk in @(Get-ChildItem -LiteralPath $folder -Filter '*.lnk' -Recurse -Force -ErrorAction SilentlyContinue)) {
            $owned = $false
            try {
                $sc = $wsh.CreateShortcut($lnk.FullName)
                $target = [string]$sc.TargetPath
                $argsText = [string]$sc.Arguments
                $description = [string]$sc.Description
                $iconLocation = [string]$sc.IconLocation
                $owned = Test-UpdateShortcutOwnedByApp -ShortcutPath $lnk.FullName -TargetPath $target -Arguments $argsText -Description $description -IconLocation $iconLocation
                if (-not $owned) { continue }
                if ($argsText.IndexOf($runtimeGui, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -and
                    $target.Equals($script:PowerShellExePath, [System.StringComparison]::OrdinalIgnoreCase) -and
                    ([string]$sc.WorkingDirectory).Equals($RuntimeRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                    continue
                }
                $sc.TargetPath = $script:PowerShellExePath
                $sc.Arguments = $runtimeArgs
                $sc.WorkingDirectory = $RuntimeRoot
                $sc.Description = (T 'WinUpdateLock - 默认锁定 Windows 更新，想更新时点一下（图形界面）')
                if ($iconTarget) { $sc.IconLocation = ($iconTarget + ',0') }
                $sc.Save()
                $verify = $wsh.CreateShortcut($lnk.FullName)
                if (([string]$verify.Arguments).IndexOf($runtimeGui, [System.StringComparison]::OrdinalIgnoreCase) -lt 0 -or
                    -not ([string]$verify.TargetPath).Equals($script:PowerShellExePath, [System.StringComparison]::OrdinalIgnoreCase)) {
                    throw (T '迁移后快捷方式仍未指向受保护运行目录。')
                }
                $result.Updated++
            } catch {
                $errMsg = [string]$_.Exception.Message
                if ($owned) {
                    try {
                        Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction Stop
                        $warnings.Add(((T '无法迁移快捷方式，已删除旧快捷方式: ') + $lnk.FullName + ' (' + $errMsg + ')'))
                    } catch {
                        $errors.Add(((T '无法迁移快捷方式: ') + $lnk.FullName + ': ' + $errMsg + '; ' + (T '删除失败: ') + $_.Exception.Message))
                    }
                } else {
                    $errors.Add(((T '无法迁移快捷方式: ') + $lnk.FullName + ': ' + $errMsg))
                }
            }
        }
    }
    $result.Warnings = @($warnings.ToArray())
    $result.Errors = @($errors.ToArray())
    return [pscustomobject]$result
}

function Sync-UpdateRuntimeReferences {
    param([string]$RuntimeRoot = '')
    if (-not $RuntimeRoot) { $RuntimeRoot = Get-UpdateRuntimeRoot }
    $taskResult = Update-UpdateRuntimeTaskReferences -RuntimeRoot $RuntimeRoot
    $shortcutResult = Update-UpdateRuntimeShortcutReferences -RuntimeRoot $RuntimeRoot
    $warnings = New-Object System.Collections.Generic.List[string]
    $errors = New-Object System.Collections.Generic.List[string]
    foreach ($err in @($taskResult.Warnings)) { if ($err) { $warnings.Add([string]$err) } }
    foreach ($err in @($shortcutResult.Warnings)) { if ($err) { $warnings.Add([string]$err) } }
    foreach ($err in @($taskResult.Errors)) { if ($err) { $errors.Add([string]$err) } }
    foreach ($err in @($shortcutResult.Errors)) { if ($err) { $errors.Add([string]$err) } }
    return [pscustomobject]@{
        TasksUpdated = [int]$taskResult.Updated
        ShortcutsUpdated = [int]$shortcutResult.Updated
        Warnings = @($warnings.ToArray())
        Errors = @($errors.ToArray())
    }
}

function Copy-UpdateRuntimePayloadFiles {
    param($Payload, [string]$DestinationRoot)
    if (-not (Test-Path -LiteralPath $DestinationRoot)) {
        New-Item -ItemType Directory -Path $DestinationRoot -Force -ErrorAction Stop | Out-Null
    }
    foreach ($entry in @($Payload.Files)) {
        $rel = ([string]$entry.Path).Replace('/', '\')
        if (-not (Test-UpdateRuntimeRelativePathAllowed -RelativePath $rel)) {
            throw ((T '绿色包中的文件路径不安全: ') + $rel)
        }
        $dest = Join-Path $DestinationRoot $rel
        if (-not (Test-UpdatePathUnder -Path $dest -Root $DestinationRoot)) {
            throw ((T '绿色包中的文件路径不安全: ') + $rel)
        }
        $parentDir = Split-Path -Parent $dest
        if ($parentDir) { New-Item -ItemType Directory -Path $parentDir -Force -ErrorAction Stop | Out-Null }
        Copy-Item -LiteralPath $entry.FullName -Destination $dest -Force -ErrorAction Stop
    }
}

function Enter-UpdateRuntimeDeploymentLock {
    param([int]$WaitMs = 20000)
    if ($script:RuntimeDeploymentMutex) { return $true }
    $mutex = New-Object System.Threading.Mutex($false, 'Global\WinUpdateLock-RuntimeDeploy-v1')
    $acquired = $false
    try {
        try { $acquired = $mutex.WaitOne([Math]::Max(0, [int]$WaitMs)) }
        catch [System.Threading.AbandonedMutexException] { $acquired = $true }
    } catch {
        try { $mutex.Dispose() } catch { }
        throw
    }
    if (-not $acquired) { try { $mutex.Dispose() } catch { }; return $false }
    $script:RuntimeDeploymentMutex = $mutex
    return $true
}

function Exit-UpdateRuntimeDeploymentLock {
    $mutex = $script:RuntimeDeploymentMutex
    $script:RuntimeDeploymentMutex = $null
    if ($mutex) {
        try { $mutex.ReleaseMutex() } catch { }
        try { $mutex.Dispose() } catch { }
    }
}

function Get-UpdateRuntimeMigrationMarker {
    return (Join-Path $script:DataDir 'runtime-migration-pending.json')
}

function Set-UpdateRuntimeMigrationPending {
    param([object[]]$Errors)
    try {
        $dir = $script:DataDir
        if ($dir -and -not (Test-Path -LiteralPath $dir -PathType Container)) {
            New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
        }
        $path = Get-UpdateRuntimeMigrationMarker
        $payload = [ordered]@{
            UpdatedAt = (Get-Date).ToString('o')
            Errors = @($Errors | ForEach-Object { [string]$_ })
        }
        $tmp = $path + '.tmp-' + [guid]::NewGuid().ToString('N')
        [System.IO.File]::WriteAllText($tmp, ($payload | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force -ErrorAction Stop }
        [System.IO.File]::Move($tmp, $path)
    } catch { }
}

function Clear-UpdateRuntimeMigrationPending {
    try {
        $path = Get-UpdateRuntimeMigrationMarker
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force -ErrorAction Stop }
    } catch { }
}

function Invoke-UpdateRuntimeMigration {
    param([string]$RuntimeRoot = '')
    if (-not $RuntimeRoot) { $RuntimeRoot = Get-UpdateRuntimeRoot }
    try {
        $migration = Sync-UpdateRuntimeReferences -RuntimeRoot $RuntimeRoot
        if ($migration.Errors -and @($migration.Errors).Count -gt 0) {
            Set-UpdateRuntimeMigrationPending -Errors @($migration.Errors)
        } else {
            Clear-UpdateRuntimeMigrationPending
        }
        return $migration
    } catch {
        $errors = @(((T '旧计划任务或快捷方式迁移失败: ') + $_.Exception.Message))
        Set-UpdateRuntimeMigrationPending -Errors $errors
        return [pscustomobject]@{ TasksUpdated = 0; ShortcutsUpdated = 0; Warnings = @(); Errors = $errors }
    }
}

function Invoke-UpdateRuntimeEntryPreparation {
    param([string]$EntryKind = 'CLI')
    if (-not (Test-UpdateAppRootIsRuntime)) {
        return (Invoke-UpdateRuntimeDeployment -PackageRoot $script:AppRoot -EntryKind $EntryKind)
    }
    $marker = Get-UpdateRuntimeMigrationMarker
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf)) { return $null }
    $lockHeld = $false
    try {
        if (-not (Enter-UpdateRuntimeDeploymentLock -WaitMs 20000)) {
            throw (T '另一个 WinUpdateLock 部署或迁移操作正在进行，请稍后再试。')
        }
        $lockHeld = $true
        $migration = Invoke-UpdateRuntimeMigration -RuntimeRoot $script:AppRoot
        return [pscustomobject]@{
            RuntimeRoot = $script:AppRoot
            PackageRoot = $script:AppRoot
            Deployed = $false
            UsedExisting = $true
            UsedNewerRuntime = $false
            PackageVersion = [string]$script:Version
            RuntimeVersion = [string]$script:Version
            BackupDir = ''
            MigratedTasks = [int]$migration.TasksUpdated
            MigratedShortcuts = [int]$migration.ShortcutsUpdated
            Warnings = @($migration.Warnings)
            Errors = @($migration.Errors)
            MigrationPending = [bool](@($migration.Errors).Count -gt 0)
        }
    } finally {
        if ($lockHeld) { Exit-UpdateRuntimeDeploymentLock }
    }
}

function Invoke-UpdateRuntimeDeployment {
    param([string]$PackageRoot = $script:AppRoot, [string]$EntryKind = 'CLI', [switch]$IgnoreActiveChecks)
    $packageFull = [IO.Path]::GetFullPath($PackageRoot)
    if ($packageFull.Length -gt 3) { $packageFull = $packageFull.TrimEnd('\') }
    $runtimeRoot = Get-UpdateRuntimeRoot
    $pkgVersionText = [string]$script:Version
    $pkgVersion = [version]$pkgVersionText
    $result = [ordered]@{
        RuntimeRoot = $runtimeRoot
        PackageRoot = $packageFull
        Deployed = $false
        UsedExisting = $false
        UsedNewerRuntime = $false
        PackageVersion = $pkgVersionText
        RuntimeVersion = ''
        BackupDir = ''
        MigratedTasks = 0
        MigratedShortcuts = 0
        Warnings = @()
        Errors = @()
        MigrationPending = $false
    }
    if (Test-UpdateAppRootIsRuntime -AppRoot $packageFull) {
        $result.UsedExisting = $true
        $result.RuntimeVersion = $pkgVersionText
        return [pscustomobject]$result
    }
    if (Test-AppPathHasReparsePoint -Path $runtimeRoot) { throw ((T '受保护运行目录路径不安全: ') + $runtimeRoot) }
    if (Test-Path -LiteralPath $runtimeRoot -PathType Leaf) { throw ((T '受保护运行目录路径不安全: ') + $runtimeRoot) }
    $parent = Split-Path -Parent $runtimeRoot
    if (-not $parent -or -not (Test-Path -LiteralPath $parent -PathType Container)) {
        throw ((T '无法创建受保护运行目录: ') + $runtimeRoot)
    }
    if (Test-AppPathHasReparsePoint -Path $parent) { throw ((T '受保护运行目录路径不安全: ') + $parent) }
    $installed = Get-UpdateRuntimeInstalledInfo -RuntimeRoot $runtimeRoot
    if ($installed.Exists -and -not (Test-UpdateRuntimeIsOurs -RuntimeRoot $runtimeRoot)) {
        throw ((T '受保护运行目录不是本程序的目录，已停止部署: ') + $runtimeRoot)
    }
    if ($installed.Exists -and (Test-UpdateDirectoryHasReparsePoint -Path $runtimeRoot)) {
        throw ((T '受保护运行目录包含符号链接或目录联接: ') + $runtimeRoot)
    }
    $deployNeeded = $false
    if (-not $installed.Exists) {
        $deployNeeded = $true
    } elseif (-not $installed.Healthy) {
        if ($installed.Version) {
            $existingVersion = $null
            try { $existingVersion = [version]$installed.Version } catch { $existingVersion = $null }
            if ($existingVersion -and $existingVersion -gt $pkgVersion) {
                throw ((T '已安装的受保护运行版本较新但不可用，请下载最新绿色包修复: ') + $installed.Version)
            }
        }
        $deployNeeded = $true
    } else {
        $existingVersion = [version]$installed.Version
        if ($existingVersion -gt $pkgVersion) {
            $result.UsedExisting = $true
            $result.UsedNewerRuntime = $true
            $result.RuntimeVersion = $installed.Version
        } elseif ($existingVersion -eq $pkgVersion) {
            $result.UsedExisting = $true
            $result.RuntimeVersion = $installed.Version
        } else {
            $deployNeeded = $true
        }
    }

    if ($deployNeeded -and -not (Test-IsAdministrator)) {
        throw (T '需要管理员权限才能部署受保护运行文件。')
    }
    $deployMutexHeld = $false
    $lockHeld = $false
    $stageDir = ''
    $oldDir = ''
    try {
        if (-not (Enter-UpdateRuntimeDeploymentLock -WaitMs 20000)) {
            throw (T '另一个 WinUpdateLock 部署或迁移操作正在进行，请稍后再试。')
        }
        $deployMutexHeld = $true
        if ($deployNeeded) {
            $payload = Get-UpdateRuntimePayload -PackageRoot $packageFull
            if (-not $IgnoreActiveChecks) {
                if (-not (Enter-UpdateOperationLock -Kind 'runtime-deploy' -WaitMs 0)) {
                    throw (T '另一个 WinUpdateLock 操作正在进行，请稍后再试。')
                }
                $lockHeld = $true
                if (Test-UpdateModeActive) {
                    throw (T '当前正在 Windows 更新会话中，请先完成或取消更新，再运行新版绿色包。')
                }
                $running = @(Get-UpdateRunningAppProcesses -PackageRoot $packageFull)
                if ($running.Count -gt 0) {
                    $pids = @($running | ForEach-Object { [string]$_.ProcessId }) -join ', '
                    throw ((T '请先退出正在运行的 WinUpdateLock（包括托盘图标和后台任务），然后再运行新版绿色包。') + ' (PID ' + $pids + ')')
                }
            } else {
                if (Enter-UpdateOperationLock -Kind 'runtime-autolock-deploy' -WaitMs 0) { $lockHeld = $true }
            }
            try { Initialize-AppData } catch {
                throw ((T '无法初始化程序数据目录: ') + $_.Exception.Message)
            }
            if (Test-Path -LiteralPath $runtimeRoot -PathType Container) {
                $backupName = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + $(if ($installed.Version) { $installed.Version } else { 'unknown' })
                $backupDir = Join-Path (Join-Path $script:DataDir 'app-backups') $backupName
                $suffix = 1
                while (Test-Path -LiteralPath $backupDir) {
                    $backupDir = Join-Path (Join-Path $script:DataDir 'app-backups') ($backupName + '-' + $suffix)
                    $suffix++
                }
                try {
                    New-Item -ItemType Directory -Path $backupDir -Force -ErrorAction Stop | Out-Null
                    foreach ($child in @(Get-ChildItem -LiteralPath $runtimeRoot -Force -ErrorAction Stop)) {
                        Copy-Item -LiteralPath $child.FullName -Destination $backupDir -Recurse -Force -ErrorAction Stop
                    }
                } catch {
                    throw ((T '无法备份当前受保护运行文件: ') + $_.Exception.Message)
                }
                $result.BackupDir = $backupDir
            }
            $stageDir = Join-Path $parent ('.WinUpdateLock-staging-' + [guid]::NewGuid().ToString('N'))
            try {
                New-Item -ItemType Directory -Path $stageDir -Force -ErrorAction Stop | Out-Null
                Set-UpdateRuntimeTreeAcl -Path $stageDir
            } catch {
                throw ((T '无法创建受保护运行目录: ') + $_.Exception.Message)
            }
            try {
                Copy-UpdateRuntimePayloadFiles -Payload $payload -DestinationRoot $stageDir
                Set-UpdateRuntimeTreeAcl -Path $stageDir
            } catch {
                throw ((T '无法复制运行文件: ') + $_.Exception.Message)
            }
            $stageInfo = Get-UpdateRuntimeInstalledInfo -RuntimeRoot $stageDir
            if (-not $stageInfo.Healthy -or $stageInfo.Version -ne $pkgVersionText) {
                $reason = $stageInfo.Reason
                if (-not $reason) { $reason = 'version=' + $stageInfo.Version }
                throw ((T '部署后的受保护运行目录校验失败: ') + $reason)
            }
            if (Test-Path -LiteralPath $runtimeRoot -PathType Container) {
                $oldDir = Join-Path $parent ('.WinUpdateLock-old-' + [guid]::NewGuid().ToString('N'))
                try { Move-Item -LiteralPath $runtimeRoot -Destination $oldDir -Force -ErrorAction Stop }
                catch { $oldDir = ''; throw ((T '无法替换受保护运行目录: ') + $_.Exception.Message) }
            }
            try {
                Move-Item -LiteralPath $stageDir -Destination $runtimeRoot -Force -ErrorAction Stop
            } catch {
                $moveError = [string]$_.Exception.Message
                $restoreNote = ''
                if ($oldDir -and (Test-Path -LiteralPath $oldDir -PathType Container)) {
                    try { Move-Item -LiteralPath $oldDir -Destination $runtimeRoot -Force -ErrorAction Stop }
                    catch { $restoreNote = '; ' + (T '恢复旧运行目录失败: ') + $_.Exception.Message + ' (' + $oldDir + ')' }
                }
                throw ((T '无法替换受保护运行目录: ') + $moveError + $restoreNote)
            }
            $afterInfo = Get-UpdateRuntimeInstalledInfo -RuntimeRoot $runtimeRoot
            if (-not $afterInfo.Healthy -or $afterInfo.Version -ne $pkgVersionText) {
                $reason = $afterInfo.Reason
                if (-not $reason) { $reason = 'version=' + $afterInfo.Version }
                $cleanupNote = ''
                try { Remove-Item -LiteralPath $runtimeRoot -Recurse -Force -ErrorAction Stop }
                catch { $cleanupNote = '; ' + (T '无法清理新的运行目录: ') + $_.Exception.Message }
                $restoreNote = ''
                if ($oldDir -and (Test-Path -LiteralPath $oldDir -PathType Container)) {
                    try { Move-Item -LiteralPath $oldDir -Destination $runtimeRoot -Force -ErrorAction Stop }
                    catch { $restoreNote = '; ' + (T '恢复旧运行目录失败: ') + $_.Exception.Message + ' (' + $oldDir + ')' }
                }
                throw ((T '部署后的受保护运行目录校验失败: ') + $reason + $cleanupNote + $restoreNote)
            }
            $result.RuntimeVersion = $afterInfo.Version
            if ($oldDir -and (Test-Path -LiteralPath $oldDir)) {
                try { Remove-Item -LiteralPath $oldDir -Recurse -Force -ErrorAction Stop }
                catch { $result.Warnings += ((T '旧运行目录清理失败: ') + $oldDir) }
            }
            $result.Deployed = $true
            $result.UsedExisting = $false
            $result.UsedNewerRuntime = $false
        } else {
            $result.UsedExisting = $true
        }
        $migration = Invoke-UpdateRuntimeMigration -RuntimeRoot $runtimeRoot
        $result.MigratedTasks = [int]$migration.TasksUpdated
        $result.MigratedShortcuts = [int]$migration.ShortcutsUpdated
        if ($migration.Warnings -and @($migration.Warnings).Count -gt 0) { $result.Warnings = @($result.Warnings) + @($migration.Warnings) }
        if ($migration.Errors -and @($migration.Errors).Count -gt 0) {
            $result.Errors = @($migration.Errors)
            $result.MigrationPending = $true
        } else {
            $result.MigrationPending = $false
        }
    } finally {
        if ($stageDir -and (Test-Path -LiteralPath $stageDir)) {
            try { Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue } catch { }
        }
        if ($lockHeld) { Exit-UpdateOperationLock }
        if ($deployMutexHeld) { Exit-UpdateRuntimeDeploymentLock }
    }
    return [pscustomobject]$result
}

function Get-UpdateRuntimeDeploymentNotices {
    param($Result)
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not $Result) { return @() }
    $hasErrors = [bool]($Result.Errors -and @($Result.Errors).Count -gt 0)
    if ($Result.Deployed) {
        if ($hasErrors) {
            $lines.Add(((T '已部署受保护运行文件到: ') + [string]$Result.RuntimeRoot))
            $lines.Add((T '旧任务或快捷方式迁移未完成。请先不要删除绿色包；关闭所有 WinUpdateLock 后重新运行绿色包。'))
        } else {
            $lines.Add(((T '已部署受保护运行文件到: ') + [string]$Result.RuntimeRoot))
            $lines.Add((T '绿色包目录现在可以移动或删除；之后可从受保护运行目录或已创建的桌面快捷方式打开。'))
        }
    } elseif ($Result.UsedNewerRuntime) {
        $lines.Add(((T '当前绿色包版本低于已安装的运行版本，将使用已安装的运行版本: v') + [string]$Result.RuntimeVersion))
    }
    if ($Result.MigratedTasks -gt 0 -or $Result.MigratedShortcuts -gt 0) {
        if (-not $hasErrors) { $lines.Add((T '已将旧的计划任务和桌面快捷方式迁移到受保护运行目录。')) }
    }
    if ($hasErrors) {
        $lines.Add(((T '旧计划任务或快捷方式迁移失败: ') + (@($Result.Errors) -join '; ')))
    }
    foreach ($warning in @($Result.Warnings)) {
        if ($warning) { $lines.Add([string]$warning) }
    }
    return $lines.ToArray()
}

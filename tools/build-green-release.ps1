#Requires -Version 5.1
<#
    Build and verify the WinUpdateLock green release archive.
    - Generates/refreshes release-manifest.json (canonical LF-normalized hashes for text files)
    - Builds dist\WinUpdateLock-v<version>-portable.zip with one top-level folder
    - Verifies archive entries, required files, manifest hashes, and whitelist
    - Writes a SHA-256 file for the archive
#>
[CmdletBinding()]
param(
    [string]$OutputDir = '',
    [switch]$NoArchive
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $repoRoot) { throw 'Cannot determine repository root.' }
if (-not $OutputDir) { $OutputDir = Join-Path $repoRoot 'dist' }
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
$script:AppRoot = $repoRoot
. (Join-Path $repoRoot 'UpdateLock.Runtime.ps1')

function Get-BuildVersion {
    $corePath = Join-Path $repoRoot 'UpdateLock.Core.ps1'
    $text = [IO.File]::ReadAllText($corePath, [Text.Encoding]::UTF8)
    if ($text -notmatch "Version\s*=\s*'([0-9]+\.[0-9]+\.[0-9]+)'") { throw 'Cannot read version from UpdateLock.Core.ps1.' }
    return $Matches[1]
}

function Get-BuildTextHash {
    param([byte[]]$Bytes)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes)) -replace '-', '').ToUpperInvariant() } finally { $sha.Dispose() }
}

function Get-BuildEntryCanonicalHash {
    param([string]$RelativePath, [byte[]]$Bytes)
    $ext = [IO.Path]::GetExtension($RelativePath).ToLowerInvariant()
    if (@('.ps1', '.cmd', '.json', '.md', '.txt') -contains $ext) {
        $ms = New-Object System.IO.MemoryStream
        try {
            for ($i = 0; $i -lt $Bytes.Length; $i++) {
                $b = $Bytes[$i]
                if ($b -eq 13 -and ($i + 1) -lt $Bytes.Length -and $Bytes[$i + 1] -eq 10) { continue }
                $ms.WriteByte($b)
            }
            return (Get-BuildTextHash -Bytes $ms.ToArray())
        } finally { $ms.Dispose() }
    }
    return (Get-BuildTextHash -Bytes $Bytes)
}

$version = Get-BuildVersion
$required = @(Get-UpdateRuntimeRequiredFiles)
$payloadPaths = New-Object System.Collections.Generic.List[string]
$seenPaths = @{}
foreach ($rel in @(Get-UpdateRuntimePayloadFiles)) {
    $norm = ([string]$rel).Replace('/', '\')
    $key = $norm.ToLowerInvariant()
    if ($seenPaths.ContainsKey($key)) { continue }
    if (-not (Test-UpdateRuntimeRelativePathAllowed -RelativePath $norm)) { throw ('Path is not allowed by the release whitelist: ' + $norm) }
    $seenPaths[$key] = $true
    $payloadPaths.Add($norm)
}
foreach ($rel in @('README.md', 'README.en.md', 'CHANGELOG.md', 'LICENSE', 'assets\win-updatelock-preview.png')) {
    if (-not $seenPaths.ContainsKey($rel.ToLowerInvariant())) { throw ('Required release file is missing from payload or disk: ' + $rel) }
}
foreach ($rel in $required) {
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot $rel) -PathType Leaf)) { throw ('Required runtime file is missing: ' + $rel) }
}
if (-not (Test-Path -LiteralPath (Join-Path $repoRoot 'README.en.md') -PathType Leaf)) { throw 'README.en.md is missing.' }

$sortedPayload = @($payloadPaths | Sort-Object)
$manifestFiles = New-Object System.Collections.Generic.List[object]
foreach ($rel in $sortedPayload) {
    $full = Join-Path $repoRoot $rel
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        if ($required -contains $rel) { throw ('Required runtime file is missing: ' + $rel) }
        continue
    }
    $bytes = [IO.File]::ReadAllBytes($full)
    $hash = Get-BuildEntryCanonicalHash -RelativePath $rel -Bytes $bytes
    $manifestFiles.Add([ordered]@{ Path = $rel; Sha256 = $hash })
}
$manifest = [ordered]@{
    Format = 1
    Version = $version
    Files = @($manifestFiles.ToArray())
}
$manifestPath = Join-Path $repoRoot 'release-manifest.json'
$manifestText = ($manifest | ConvertTo-Json -Depth 6)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($manifestPath, ($manifestText + [Environment]::NewLine), $utf8NoBom)
Write-Output ('manifest=' + $manifestPath + ' files=' + $manifestFiles.Count + ' version=' + $version)

# Verify every required file is represented in the manifest.
$manifestKeys = @{}
foreach ($item in $manifestFiles) { $manifestKeys[([string]$item.Path).ToLowerInvariant()] = $true }
foreach ($rel in $required) {
    if (-not $manifestKeys.ContainsKey(([string]$rel).ToLowerInvariant())) { throw ('Manifest is missing required file: ' + $rel) }
}

if ($NoArchive) { Write-Output 'NoArchive specified; manifest refreshed only.'; exit 0 }

if (-not (Test-Path -LiteralPath $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }
$folderName = 'WinUpdateLock-v' + $version
$zipName = 'WinUpdateLock-v' + $version + '-portable.zip'
$zipPath = Join-Path $OutputDir $zipName
$shaPath = $zipPath + '.sha256'
$stageRoot = Join-Path ([IO.Path]::GetTempPath()) ('wul-green-build-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$stageDir = Join-Path $stageRoot $folderName
try {
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    foreach ($rel in $sortedPayload) {
        $src = Join-Path $repoRoot $rel
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }
        $dest = Join-Path $stageDir $rel
        $parentDir = Split-Path -Parent $dest
        if ($parentDir) { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dest -Force -ErrorAction Stop
    }
    Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $stageDir 'release-manifest.json') -Force -ErrorAction Stop

    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force -ErrorAction Stop }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stageRoot, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

    $sha = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
    [IO.File]::WriteAllText($shaPath, ($sha + '  ' + $zipName + [Environment]::NewLine), $utf8NoBom)
    Write-Output ('zip=' + $zipPath)
    Write-Output ('sha256=' + $sha)
    Write-Output ('sizeBytes=' + (Get-Item -LiteralPath $zipPath).Length)

    # Verify archive structure and every manifest hash after extraction.
    $verifyRoot = Join-Path $stageRoot 'verify'
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $verifyRoot)
    $entries = @(Get-ChildItem -LiteralPath $verifyRoot -Recurse -File -Force)
    $topDirs = @(Get-ChildItem -LiteralPath $verifyRoot -Directory -Force)
    if ($topDirs.Count -ne 1 -or $topDirs[0].Name -ne $folderName) { throw 'Archive must contain exactly one top-level folder named ' + $folderName }
    $extractedPackage = Join-Path $verifyRoot $folderName
    $extractedManifest = Get-Content -LiteralPath (Join-Path $extractedPackage 'release-manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ([string]$extractedManifest.Version -ne $version) { throw 'Archive manifest version mismatch.' }
    $archiveSeen = @{}
    foreach ($entry in @($entries)) {
        $rel = $entry.FullName.Substring($extractedPackage.Length + 1).Replace('/', '\')
        $archiveSeen[$rel.ToLowerInvariant()] = $entry.FullName
    }
    foreach ($item in @($extractedManifest.Files)) {
        $rel = ([string]$item.Path).Replace('/', '\')
        if (-not $archiveSeen.ContainsKey($rel.ToLowerInvariant())) { throw ('Archive is missing manifest file: ' + $rel) }
        $hash = Get-UpdateRuntimeFileHash -Path $archiveSeen[$rel.ToLowerInvariant()]
        if (-not $hash.Equals([string]$item.Sha256, [System.StringComparison]::OrdinalIgnoreCase)) { throw ('Archive hash mismatch: ' + $rel) }
    }
    $expectedFiles = @{}
    foreach ($rel in $sortedPayload) { $expectedFiles[([string]$rel).ToLowerInvariant()] = $true }
    $expectedFiles['release-manifest.json'] = $true
    foreach ($key in $archiveSeen.Keys) {
        if (-not $expectedFiles.ContainsKey($key)) { throw ('Archive contains unexpected file: ' + $key) }
    }
    if ($archiveSeen.Count -ne $expectedFiles.Count) { throw ('Archive file count mismatch: expected ' + $expectedFiles.Count + ', got ' + $archiveSeen.Count) }
    foreach ($item in @($extractedManifest.Files)) {
        $rel = ([string]$item.Path).Replace('/', '\')
        if ($rel -match '^(\.git|tools|dist)(\\|$)') { throw ('Forbidden file in archive: ' + $rel) }
    }
    Write-Output ('verifiedFiles=' + $archiveSeen.Count)
    Write-Output 'BUILD_OK'
} finally {
    if (Test-Path -LiteralPath $stageRoot) { try { Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
}

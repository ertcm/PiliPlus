# Copyright (c) 2026 ertcm
# SPDX-License-Identifier: LicenseRef-MITNC-1.0 (see ../LICENSE-MITNC)
# Check the merged, signed universal TV package. Dependencies can silently
# introduce device requirements that aren't visible in our source manifest.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Apk,
    [string] $BuildTools,
    [string] $PreviousApk,
    [string] $Feed
)
$ErrorActionPreference = 'Stop'
if (!$BuildTools) {
    $sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { $env:ANDROID_SDK_ROOT }
    if (!$sdk) { throw 'Specify -BuildTools or configure ANDROID_HOME.' }
    $BuildTools = (Get-ChildItem -LiteralPath (Join-Path $sdk 'build-tools') -Directory |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1).FullName
    if (!$BuildTools) { throw 'No stable Android build-tools found.' }
}
$aapt = Join-Path $BuildTools $(if ($IsWindows) { 'aapt.exe' } else { 'aapt' })
$signer = Join-Path $BuildTools $(if ($IsWindows) { 'apksigner.bat' } else { 'apksigner' })
function Get-TvSigner([string]$Path) {
    $result = & $signer verify --print-certs $Path
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed for $Path" }
    # Build-tools 36 numbers signers. Version 37 labels each signing scheme.
    # Compare the certificate digests, independent of label or output order.
    $digests = foreach ($line in $result) {
        if ($line -match '^(?:Signer #\d+|V\d+(?:\.\d+)? Signer(?: #\d+)?:) certificate SHA-256 digest: ([0-9a-f]{64})$') {
            $Matches[1].ToLowerInvariant()
        }
    }
    $certs = @($digests | Sort-Object -Unique)
    if (!$certs.Count) { throw "Missing signer for $Path" }
    return ($certs -join '|')
}

$file = Get-Item -LiteralPath $Apk
$cert = Get-TvSigner $file.FullName
if ($PreviousApk -and (Get-TvSigner (Resolve-Path -LiteralPath $PreviousApk).Path) -ne $cert) {
    throw 'Signer differs from the supplied reference APK.'
}
$info = & $aapt dump badging $file.FullName
if ($LASTEXITCODE -ne 0) { throw 'Could not read APK metadata.' }
$meta = ($info | Where-Object { $_ -match '^package: ' })
if ($meta -notmatch "^package: name='com\.example\.piliplus\.tv' versionCode='(\d+)' versionName='([^']+)'") {
    throw 'Expected the PiliPlus TV release package.'
}
$code = [int]$Matches[1]
$version = $Matches[2]
if ($info -match '^application-debuggable' -or
    !($info -match "^leanback-launchable-activity: name='[^']+'") -or
    !($info -match "^application: .*banner='[^']+'")) {
    throw 'Expected a non-debuggable TV app, Leanback launcher and TV banner.'
}
$required = @($info -match "^\s*uses-(implied-)?feature: name='android\.hardware\." |
    Where-Object { $_ -notmatch "name='android\.hardware\.screen\.landscape'" })
if ($required.Count) { throw "Review required TV hardware: $($required -join ', ')" }
if ($info -match "^\s*uses-permission[^:]*: name='android\.permission\.(READ_MEDIA_\w+|WRITE_SETTINGS)'") {
    throw 'Unexpected media library or system settings permission.'
}

$zip = [IO.Compression.ZipFile]::OpenRead($file.FullName)
try {
    foreach ($abi in 'armeabi-v7a','arm64-v8a','x86_64') {
        foreach ($library in 'libflutter.so','libapp.so') {
            if (!$zip.GetEntry("lib/$abi/$library").Length) { throw "Missing $abi/$library" }
        }
    }
    $notice = $zip.GetEntry('assets/flutter_assets/NOTICES.Z')
    if (!$notice) { $notice = $zip.GetEntry('assets/flutter_assets/NOTICES') }
    if (!$notice) { throw 'Missing Flutter license bundle.' }
    $stream = $notice.Open()
    if ($notice.Name.EndsWith('.Z')) {
        $stream = [IO.Compression.GZipStream]::new($stream, [IO.Compression.CompressionMode]::Decompress)
    }
    $reader = [IO.StreamReader]::new($stream)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if (!$text.Contains('canvas_danmaku') -or !$text.Contains('Copyright (c) 2024 Predidit')) {
        throw 'Missing canvas_danmaku license notice.'
    }
} finally {
    $zip.Dispose()
}
$hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
if ($Feed) {
    $release = Get-Content -LiteralPath $Feed -Raw | ConvertFrom-Json
    if ($release.package -cne 'com.example.piliplus.tv' -or $release.versionCode -ne $code -or
        $release.versionName -cne $version -or $release.size -ne $file.Length -or $release.sha256 -ne $hash) {
        throw 'Update metadata does not match the APK.'
    }
}
[pscustomobject]@{ Apk = $file.Name; Version = $version; VersionCode = [int]$code; Bytes = $file.Length; SHA256 = $hash }

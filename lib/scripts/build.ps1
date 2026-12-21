param(
    [string]$Arg = ''
)

try {
    $versionName = $null

    $android = $Arg -eq 'android'
    if (!$android) { $versionCode = [int](git rev-list --count HEAD).Trim() }

    $commitHash = (git rev-parse HEAD).Trim()

    $updatedContent = foreach ($line in (Get-Content -Path 'pubspec.yaml' -Encoding UTF8)) {
        if ($line -match '^\s*version:\s*([\d\.]+)') {
            $versionName = $matches[1]
            if ($android) {
                # Keep the Dart metadata in sync with android/app/build.gradle.kts.
                if ($line -notmatch '^version:\s*(\d+)\.(\d+)\.(\d+)\s*$') {
                    throw 'Expected a major.minor.patch TV release version'
                }
                $major, $minor, $patch = [int]$matches[1], [int]$matches[2], [int]$matches[3]
                if ($major -lt 1 -or $major -gt 209 -or $minor -gt 99 -or $patch -gt 99999) {
                    throw 'TV version out of range'
                }
                $versionCode = $major * 10000000 + $minor * 100000 + $patch
                $line
            } else {
                "version: $versionName+$versionCode"
            }
        }
        else {
            $line
        }
    }

    if ($null -eq $versionName) {
        throw 'version not found'
    }

    if (!$android) {
        $updatedContent | Set-Content -Path 'pubspec.yaml' -Encoding UTF8
    }

    $buildTime = [int]([DateTimeOffset]::Now.ToUnixTimeSeconds())

    $data = @{
        'pili.name' = $versionName
        'pili.code' = $versionCode
        'pili.hash' = $commitHash
        'pili.time' = $buildTime
    }

    $data | ConvertTo-Json -Compress | Out-File 'pili_release.json' -Encoding UTF8

    if ($env:GITHUB_ENV) {
        $displayVersion = if ($android) { $versionName } else { "$versionName+$versionCode" }
        Add-Content -Path $env:GITHUB_ENV -Value "version=$displayVersion"
    }
}
catch {
    Write-Error "Prebuild Error: $($_.Exception.Message)"
    exit 1
}

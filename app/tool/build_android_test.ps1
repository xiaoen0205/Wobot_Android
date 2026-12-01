param(
    [string]$Configuration,
    [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
$appDirectory = Split-Path -Parent $PSScriptRoot
$repositoryDirectory = Split-Path -Parent $appDirectory
if (-not $Configuration) {
    $Configuration = Join-Path $repositoryDirectory '.local/android.json'
}
$Configuration = (Resolve-Path -LiteralPath $Configuration).Path
$configurationData = Get-Content -LiteralPath $Configuration -Raw | ConvertFrom-Json
$apiUri = $null
if (-not [Uri]::TryCreate($configurationData.API_BASE_URL, [UriKind]::Absolute, [ref]$apiUri) -or
    $apiUri.Scheme -ne 'https' -or $apiUri.UserInfo -or $apiUri.Query -or $apiUri.Fragment) {
    throw 'The local API_BASE_URL must be an absolute HTTPS URL without credentials, query or fragment.'
}

$firebasePath = Join-Path $appDirectory 'android/app/google-services.json'
$firebase = Get-Content -LiteralPath $firebasePath -Raw | ConvertFrom-Json
if ($firebase.project_info.project_id -eq 'wobot-ci-placeholder') {
    throw 'The CI placeholder cannot produce a usable test build.'
}
$client = @($firebase.client | Where-Object {
    $_.client_info.android_client_info.package_name -eq 'com.xiaoen0205.wobot'
})
if ($client.Count -ne 1 -or
    @($client[0].oauth_client | Where-Object { $_.client_type -eq 1 }).Count -eq 0 -or
    @($client[0].oauth_client | Where-Object { $_.client_type -eq 3 }).Count -eq 0) {
    throw 'The Android Firebase client must match the package and contain Android and web OAuth clients.'
}
if (-not (Test-Path -LiteralPath (Join-Path $appDirectory 'lib/firebase_options.dart')) -or
    -not (Test-Path -LiteralPath (Join-Path $repositoryDirectory '.local/android-debug.keystore'))) {
    throw 'Configure Firebase and the existing dedicated debug keystore before packaging.'
}

$versionLine = Get-Content -LiteralPath (Join-Path $appDirectory 'pubspec.yaml') |
    Where-Object { $_ -match '^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$' }
if (-not $versionLine -or $versionLine -notmatch '^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') {
    throw 'pubspec.yaml must define version as major.minor.patch+build.'
}
$buildName = $matches[1]
$buildNumber = $matches[2]
Get-Command flutter -ErrorAction Stop | Out-Null

Push-Location -LiteralPath $repositoryDirectory
try {
    $revision = (& git rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Cannot identify the source revision.' }
    $dirty = [bool](& git status --porcelain --untracked-files=normal)
} finally {
    Pop-Location
}
if ($ValidateOnly) {
    Write-Output "Configuration ready for Android development build $buildName ($buildNumber)."
    return
}

Push-Location -LiteralPath $appDirectory
try {
    & flutter build apk --debug --no-pub "--dart-define-from-file=$Configuration" `
        "--build-name=$buildName" "--build-number=$buildNumber"
    if ($LASTEXITCODE -ne 0) { throw 'Flutter could not build the Android APK.' }
} finally {
    Pop-Location
}

$outputDirectory = Join-Path $repositoryDirectory '.local/builds'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$timestamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$sourceLabel = $revision.Substring(0, 8)
if ($dirty) { $sourceLabel += '-dirty' }
$artifactName = "wobot-android-$buildName+$buildNumber-$sourceLabel-$timestamp-debug"
$artifact = Join-Path $outputDirectory "$artifactName.apk"
Copy-Item -LiteralPath (Join-Path $appDirectory 'build/app/outputs/flutter-apk/app-debug.apk') `
    -Destination $artifact -ErrorAction Stop
$hash = (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant()
$metadata = [ordered]@{
    version = $buildName
    build = [long]$buildNumber
    mode = 'debug'
    package = 'com.xiaoen0205.wobot'
    revision = $revision
    source_dirty = $dirty
    built_at_utc = $timestamp
    apk = "$artifactName.apk"
    sha256 = $hash
}
$metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $outputDirectory "$artifactName.json") -Encoding UTF8
"$hash  $artifactName.apk" | Set-Content -LiteralPath (Join-Path $outputDirectory "$artifactName.sha256") -Encoding ASCII
Write-Output "Android test APK: $artifact"

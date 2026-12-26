# Default to the lightweight TV remote suite. Use -Full to exercise the app,
# shared networking, accounts, disk storage and native channel stubs as well.
[CmdletBinding()]
param([switch]$Full)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ($Full) {
    if ($env:OS -ne 'Windows_NT') {
        Push-Location $root
        try {
            flutter test --reporter expanded
            if ($LASTEXITCODE -ne 0) { throw 'Flutter tests failed.' }
        } finally {
            Pop-Location
        }
        return
    }

    # The Android build uses cnativeapi. Flutter would also build a Windows
    # DLL for widget tests on a host without a configured desktop toolchain.
    # Keep this override in a separate pubspec, away from the shipping app.
    $project = Join-Path $root '.dart_tool/tv_full_test'
    New-Item -ItemType Directory -Force -Path $project | Out-Null
    foreach ($dir in 'lib', 'assets', 'test', 'third_party/canvas_danmaku') {
        robocopy (Join-Path $root $dir) (Join-Path $project $dir) /E /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XJ | Out-Null
        if ($LASTEXITCODE -gt 7) { throw "Could not copy $dir for testing." }
    }
    foreach ($file in 'pubspec.lock', 'analysis_options.yaml') {
        Copy-Item -LiteralPath (Join-Path $root $file) -Destination $project
    }
    $yaml = [IO.File]::ReadAllText((Join-Path $root 'pubspec.yaml'))
    if ($yaml -match '(?m)^hooks:') {
        throw 'pubspec.yaml defines build hooks. Merge the test-only cnativeapi override first.'
    }
    $yaml += @"

hooks:
  user_defines:
    cnativeapi:
      skip_platforms: [windows]
"@
    [IO.File]::WriteAllText((Join-Path $project 'pubspec.yaml'), $yaml)
    # Select from the real tree, so removed test files in an incremental
    # copy never get run by accident.
    $selectedTests = @(Get-ChildItem -LiteralPath (Join-Path $root 'test') -Recurse -File -Filter '*_test.dart' |
        Sort-Object FullName | ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') })
    if (!$selectedTests.Count) { throw 'No tests found.' }
    Push-Location $project
    try {
        flutter pub get --offline
        if ($LASTEXITCODE -ne 0) { throw 'Prepare the Flutter SDK and project dependencies first.' }
        flutter test --no-pub --reporter expanded @selectedTests
        if ($LASTEXITCODE -ne 0) { throw 'Full Flutter tests failed.' }
    } finally {
        Pop-Location
    }
    return
}

$project = Join-Path $root '.dart_tool/tv_remote_test'
$source = Join-Path $project 'lib/pages/tv'
$tests = Join-Path $project 'test'
New-Item -ItemType Directory -Force -Path $source,$tests | Out-Null
foreach ($name in 'interface_profile.dart', 'widgets.dart', 'text_input.dart', 'live_chat.dart', 'live_guide.dart', 'dynamic_editor.dart', 'library_panel.dart', 'series_logic.dart', 'search_filters.dart', 'search_board.dart', 'article_content.dart', 'playback_logic.dart', 'shot_window.dart', 'playback_menu.dart', 'tv_filters.dart', 'vtt.dart', 'update_manifest.dart', 'episode_panel.dart', 'comment_logic.dart', 'comment_editor.dart', 'segment_logic.dart', 'timeline.dart', 'shelf.dart', 'page_observer.dart',
    'buffering.dart', 'cdn_probe.dart', 'color_wheel.dart', 'comment_card.dart', 'emotes.dart', 'danmaku_panel.dart', 'danmaku_layer.dart', 'native_danmaku.dart',
    'detail_view.dart', 'pictures.dart', 'playback_corners.dart', 'update_page.dart') {
    Copy-Item -LiteralPath (Join-Path $root "lib/pages/tv/$name") -Destination $source
}
foreach ($relative in 'utils/parse_int.dart', 'utils/tv_preferences.dart', 'models/common/video/cdn_type.dart', 'models/common/search/video_search_type.dart', 'models/common/search/user_search_type.dart', 'models/common/search/article_search_type.dart', 'models/common/enum_with_label.dart', 'plugin/pl_player/models/bottom_progress_behavior.dart', 'common/widgets/pair.dart', 'models/common/sponsor_block/segment_type.dart', 'models/common/sponsor_block/action_type.dart', 'models/common/sponsor_block/post_segment_model.dart') {
    $target = Join-Path $project "lib/$relative"
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $root "lib/$relative") -Destination $target
}
foreach ($relative in 'http/tv_ipv4.dart', 'http/tv_network_diagnostics.dart', 'http/api.dart', 'http/constants.dart', 'services/tv_network_journal.dart') {
    $target = Join-Path $project "lib/$relative"
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $root "lib/$relative") -Destination $target
}
$testFiles = @('tv_remote_test.dart', 'tv_input_test.dart', 'tv_live_test.dart', 'tv_dynamic_test.dart', 'tv_library_test.dart', 'tv_search_test.dart', 'tv_adaptation_test.dart', 'tv_playback_test.dart', 'tv_comments_test.dart', 'tv_segments_test.dart', 'tv_timeline_test.dart', 'tv_polish_test.dart', 'tv_cdn_test.dart', 'tv_network_diagnostics_test.dart')
$testFiles += 'tv_danmaku_layer_test.dart', 'tv_danmaku_tracks_test.dart', 'tv_native_danmaku_test.dart'
foreach ($name in $testFiles) {
    Copy-Item -LiteralPath (Join-Path $root "test/$name") -Destination $tests
}
# Use the same renderer revision as the application, including its shared types.
$config = Join-Path $root '.dart_tool/package_config.json'
$packages = (Get-Content -LiteralPath $config -Raw | ConvertFrom-Json).packages
function Get-TvPackageRoot([string]$name) {
    $entry = $packages | Where-Object name -eq $name
    if (!$entry) { throw "Run flutter pub get in the main project to resolve $name first." }
    return ([Uri]::new([Uri]$config, $entry.rootUri)).LocalPath.Replace('\', '/').Replace("'", "''")
}
@"
name: PiliPlus
publish_to: none
environment:
  sdk: ^3.14.0
dependencies:
  flutter:
    sdk: flutter
  material_ui: 1.13.0
  html: ^0.15.4
  dio: ^5.9.1
  canvas_danmaku:
    path: '$(Get-TvPackageRoot "canvas_danmaku")'
dependency_overrides:
  piliplus_share:
    path: '$(Get-TvPackageRoot "piliplus_share")'
dev_dependencies:
  flutter_test:
    sdk: flutter
flutter:
  uses-material-design: true
"@ | Set-Content -LiteralPath (Join-Path $project 'pubspec.yaml') -Encoding utf8

Push-Location $project
try {
    flutter pub get --offline
    if ($LASTEXITCODE -ne 0) { throw 'Prepare the Flutter SDK and the main project dependencies first.' }
    $selectedTests = $testFiles | ForEach-Object { "test/$_" }
    flutter test --no-pub --reporter expanded @selectedTests
    if ($LASTEXITCODE -ne 0) { throw 'TV remote tests failed.' }
} finally {
    Pop-Location
}

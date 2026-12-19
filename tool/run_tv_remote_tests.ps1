# Run the remote tests without compiling the desktop-only native plugins.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = Join-Path $root '.dart_tool/tv_remote_test'
$source = Join-Path $project 'lib/pages/tv'
$tests = Join-Path $project 'test'
New-Item -ItemType Directory -Force -Path $source,$tests | Out-Null
foreach ($name in 'widgets.dart', 'live_chat.dart', 'live_guide.dart', 'dynamic_editor.dart', 'library_panel.dart', 'series_logic.dart', 'search_filters.dart', 'search_board.dart', 'article_content.dart', 'playback_logic.dart', 'tv_filters.dart', 'vtt.dart', 'update_manifest.dart', 'episode_panel.dart', 'comment_logic.dart', 'comment_editor.dart', 'segment_logic.dart', 'timeline.dart', 'shelf.dart', 'page_observer.dart',
    'buffering.dart', 'cdn_probe.dart', 'color_wheel.dart', 'comment_card.dart', 'emotes.dart', 'danmaku_panel.dart',
    'detail_view.dart', 'pictures.dart', 'playback_corners.dart', 'update_page.dart') {
    Copy-Item -LiteralPath (Join-Path $root "lib/pages/tv/$name") -Destination $source
}
foreach ($relative in 'utils/parse_int.dart', 'utils/tv_preferences.dart', 'models/common/search/video_search_type.dart', 'models/common/search/user_search_type.dart', 'models/common/search/article_search_type.dart', 'models/common/enum_with_label.dart', 'plugin/pl_player/models/bottom_progress_behavior.dart', 'common/widgets/pair.dart', 'models/common/sponsor_block/segment_type.dart', 'models/common/sponsor_block/action_type.dart', 'models/common/sponsor_block/post_segment_model.dart') {
    $target = Join-Path $project "lib/$relative"
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $root "lib/$relative") -Destination $target
}
foreach ($relative in 'http/tv_ipv4.dart', 'http/tv_network_diagnostics.dart', 'http/api.dart', 'http/constants.dart', 'services/tv_network_journal.dart') {
    $target = Join-Path $project "lib/$relative"
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $root "lib/$relative") -Destination $target
}
$testFiles = @('tv_remote_test.dart', 'tv_live_test.dart', 'tv_dynamic_test.dart', 'tv_library_test.dart', 'tv_search_test.dart', 'tv_adaptation_test.dart', 'tv_playback_test.dart', 'tv_comments_test.dart', 'tv_segments_test.dart', 'tv_timeline_test.dart', 'tv_polish_test.dart', 'tv_cdn_test.dart', 'tv_network_diagnostics_test.dart')
foreach ($name in $testFiles) {
    Copy-Item -LiteralPath (Join-Path $root "test/$name") -Destination $tests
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

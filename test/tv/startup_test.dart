import 'dart:io';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/startup.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-startup-');
    appSupportDirPath = scratch.path;
    tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    Hive.init(path.join(scratch.path, 'hive'));
    final settings = await Hive.openBox('setting');
    await settings.put('tv.engine', 0);
    final occupied = await Hive.openBox<String>('watchProgress');
    final failures = <String>[];
    await tvPrepare(
      '本地设置和账号',
      GStorage.init,
      recovery: (stage) async {
        failures.add(stage);
        if (failures.length > 1) fail('Retry did not recover');
        await occupied.close();
      },
    );
    expect(failures, ['本地设置和账号']);
  });
  tearDownAll(() async {
    await Hive.close();
    await scratch.delete(recursive: true);
  });
  test(
    'required boxes recover from a partial opening without erasing other data',
    () async {
      await GStorage.init();
      expect(GStorage.setting.get('tv.engine'), 0);
      expect(GStorage.watchProgress.isOpen, isTrue);
      var attempts = 0;
      final missing = TvMpvLibrary(() {
        ++attempts;
        throw StateError('unavailable');
      });
      expect(missing.useExo, isFalse);
      expect(attempts, 0);
      expect(missing.selectExo(), isTrue);
      expect(missing.selectExo(), isTrue);
      expect(missing.version, isNull);
      expect(missing.available, isFalse);
      expect(attempts, 1);
      expect(tvUsesExo, isFalse);
      expect(GStorage.setting.get('tv.engine'), 0);
      final ok = TvMpvLibrary(() {
        ++attempts;
        return 0x20006;
      });
      await GStorage.setting.put('tv.engine', 1);
      expect(ok.selectExo(), isTrue);
      expect(attempts, 1);
      await GStorage.setting.put('tv.engine', 0);
      expect(ok.selectExo(), isFalse);
      expect(ok.selectExo(), isFalse);
      expect(ok.version, '2.6');
      expect(attempts, 2);
    },
  );
  test('mpv software compatibility preserves the normal decoder and falls back when unavailable', () async {
    final settings = GStorage.setting;
    addTearDown(() async {
      await settings.deleteAll(['tv.engine', 'enableHA', 'hardwareDecoding']);
    });
    await settings.delete('tv.engine');
    final installed = TvMpvLibrary(() => 0x20006);
    expect(installed.selectExo(), isTrue);
    expect(installed.engineLabel, 'ExoPlayer');
    expect(installed.forceSoftware, isFalse);
    await settings.putAll({
      'tv.engine': tvSoftwareEngine,
      'enableHA': true,
      'hardwareDecoding': 'mediacodec-copy',
    });
    expect(tvLayoutData(settings.toMap())['tv.engine'], tvSoftwareEngine);
    expect(installed.selectExo(), isFalse);
    expect(installed.forceSoftware, isTrue);
    expect(installed.engineLabel, contains('兼容软解'));
    final missing = TvMpvLibrary(() => 0);
    expect(missing.selectExo(), isTrue);
    expect(missing.forceSoftware, isFalse);
    expect(missing.engineLabel, 'ExoPlayer');
    expect(tvPreferredEngine, tvSoftwareEngine);
    await settings.put('tv.engine', 0);
    expect(installed.selectExo(), isFalse);
    expect(installed.forceSoftware, isFalse);
    expect(Pref.enableHA, isTrue);
    expect(settings.get('hardwareDecoding'), 'mediacodec-copy');
    await settings.put('tv.engine', -1);
    expect(installed.selectExo(), isTrue);
    expect(tvPreferredEngine, tvDefaultEngine);
  });
  test('invalid TV preferences fall back safely, codec order and custom speeds survive', () async {
    await GStorage.setting.putAll({
      'btmProgressBehavior': 22,
      'subtitlePreferenceV2': -1,
      'customColor': -2,
      'uiScale': 0,
      'fontWeight': 99,
      'rcmdSource': '3',
      'tv.engine': 19,
      'subtitleFontWeight': -2,
      'subtitlePaddingB': -50,
      'danmakuFontScaleFS': -1,
      'danmakuFontScale': 0,
      'strokeWidth': double.nan,
      'subtitleStrokeWidth': -9,
      'danmakuOpacity': -1,
      'danmakuLineHeight': double.infinity,
      'preferCodecs': ['AV1', 'OLD', 'AVC', 'AV1'],
      'preferCodecsCellular': [],
      'appFontWeightV2': 90,
      'superResolutionType': -1,
      'schemeVariant': 300,
      'superChatType': 'invalid',
      'pgcSkipType': -7,
      'saveReply': 'unknown',
      'blockSettings': [500],
      'blockColor': ['bogus'],
      'CDNService': 'legacy.invalid',
      'themeMode': -1,
      'liveCdnUrl': 3,
      'cdnSpeedTest': 'yes',
      'disableAudioCDN': 0,
      'fastForBackwardDuration': 0,
      'defaultVideoQa': '1080p',
      'defaultAudioQa': -20,
      'liveQuality': 40001,
      'minDurationForRcmd': -9,
      'minLikeRatioForRecommend': 101,
      'minPlayForRcmd': '0',
      'audioNormalization': false,
      'enableShowDanmaku': 'off',
    });
    await GStorage.video.putAll({
      'speedsList': [1, 1.25, 1.25, null, 500, 'bad'],
      'playRepeat': 99,
      'cacheVideoFit': -13,
      'playSpeedDefault': 0,
    });
    expect(Pref.defaultCDNService.name, 'backupUrl');
    expect(Pref.liveCdnUrl, isNull);
    expect(Pref.cdnSpeedTest, isTrue);
    expect(Pref.disableAudioCDN, isFalse);
    expect(Pref.themeType.index, greaterThanOrEqualTo(0));
    expect(Pref.fastForBackwardDuration, 10);
    expect(Pref.defaultVideoQa, isPositive);
    expect(Pref.defaultAudioQa, isPositive);
    expect(Pref.liveQuality, isPositive);
    expect(Pref.minDurationForRcmd, 0);
    expect(Pref.minLikeRatioForRecommend, 0);
    expect(Pref.minPlayForRcmd, 0);
    expect(Pref.audioNormalization, '0');
    expect(Pref.enableShowDanmaku, isTrue);
    expect(Pref.speedList, [1.0, 1.25]);
    expect(Pref.cacheVideoFit, VideoFitType.contain.index);
    expect(Pref.playSpeedDefault, 1.0);
    expect(Pref.playRepeat.index, 0);
    expect(Pref.btmProgressBehavior.index, 0);
    expect(Pref.subtitlePreferenceV2.index, 0);
    expect(Pref.uiScale, 1);
    expect(Pref.customColor, greaterThanOrEqualTo(0));
    expect(Pref.danmakuOpacity, 1);
    expect(Pref.danmakuLineHeight, 1.6);
    expect(Pref.danmakuFontWeight, inInclusiveRange(0, 8));
    expect(Pref.subtitleFontWeight, 5);
    expect(Pref.subtitlePaddingB, 24);
    expect(Pref.subtitleStrokeWidth, 2);
    expect(Pref.danmakuFontScaleFS, isPositive);
    expect(Pref.danmakuFontScale, isPositive);
    expect(Pref.danmakuStrokeWidth.isFinite, isTrue);
    expect(
      tvLayoutData({
        'hardwareDecoding': 'mediacodec,auto-safe',
      })['hardwareDecoding'],
      'mediacodec,auto-safe',
    );
    expect(Pref.preferCodecs.map((e) => e.name), ['AV1', 'AVC']);
    expect(Pref.preferCodecsCellular, Pref.preferCodecs);
    expect(Pref.superResolutionType.index, 0);
    expect(Pref.superChatType.index, 0);
    expect(Pref.schemeVariant.name, 'material3Legacy');
    expect(Pref.pgcSkipType.index, 1);
    expect(Pref.appFontWeight, FontWeight.normal);
    expect(Pref.blockSettings.first.second.index, 1);
    expect(Pref.blockColor, isNotEmpty);
    expect(tvUsesExo, isTrue);
    expect(GStorage.reply, isNotNull);
    for (final fit in VideoFitType.values) {
      await GStorage.video.putAll(tvVideoData({'cacheVideoFit': fit.index}));
      expect(Pref.cacheVideoFit, fit.index);
    }
  });
  test(
    'every selectable video quality survives layout backup and restore',
    () async {
      for (final item in VideoQuality.values) {
        final original = {
          'tv.portraitQuality': item.code,
          'defaultVideoQa': item.code,
          'defaultVideoQaCellular': item.code,
        };
        final restored = tvLayoutData(original);
        expect(restored, original);
        await GStorage.setting.putAll(restored);
        expect(Pref.defaultVideoQa, item.code);
        expect(Pref.defaultVideoQaCellular, item.code);
      }
    },
  );
  testWidgets(
    'a TV can retry without a keyboard, multiple confirmations do not race',
    (tester) async {
      int attempts = 0;
      await tester.pumpWidget(
        TvStartupFailure(
          stage: '图片缓存',
          retry: () {
            attempts++;
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('图片缓存'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      expect(find.text('正在重试…'), findsOneWidget);
      expect(attempts, 1);
      expect(tester.takeException(), isNull);
    },
  );
}

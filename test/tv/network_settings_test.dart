import 'dart:io';

import 'package:PiliPlus/pages/tv/media3.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus.tv/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final opens = <Map>[];
  late Directory scratch;
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-network-');
    appSupportDirPath = tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') opens.add(call.arguments as Map);
      return null;
    });
  });
  tearDownAll(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await Hive.close();
    await scratch.delete(recursive: true);
  });

  test('only explicit media opt-in enables the proxy for ExoPlayer, retained until restart', () async {
    final settings = GStorage.setting;
    await settings.putAll({
      SettingBoxKey.enableSystemProxy: true,
      SettingBoxKey.systemProxyHost: '127.0.0.1',
      SettingBoxKey.systemProxyPort: '8136',
      'tv.engine': 0,
    });
    expect(tvConfiguredNetwork.media, isFalse);
    expect(tvConfiguredNetwork.proxy, (host: '127.0.0.1', port: 8136));
    await settings.put('tv.proxyMedia', true);
    expect(tvActiveNetwork.media, isTrue);
    expect(tvUsesExo, isTrue);
    expect(settings.get('tv.engine'), 0);
    await settings.put('tv.engine', tvSoftwareEngine);
    expect(tvMpv.selectExo(), isTrue);
    expect(tvMpv.forceSoftware, isFalse);
    expect(tvPreferredEngine, tvSoftwareEngine);
    final layout = tvLayoutData(settings.toMap());
    for (final key in [
      'tv.proxyMedia',
      SettingBoxKey.systemProxyHost,
      SettingBoxKey.systemProxyPort,
      SettingBoxKey.enableSystemProxy,
    ]) {
      expect(layout.containsKey(key), isFalse);
    }
    final player = TvMedia3('PiliPlusTest');
    addTearDown(player.dispose);
    await player.open(
      const Media('https://media.example.invalid/av'),
      play: false,
    );
    expect(opens.last['proxyHost'], '127.0.0.1');
    expect(opens.last['proxyPort'], 8136);
    await settings.putAll({
      SettingBoxKey.enableSystemProxy: false,
      'tv.ipv4': true,
    });
    expect(tvConfiguredNetwork.proxy, isNull);
    expect(tvConfiguredNetwork.media, isFalse);
    expect(tvConfiguredNetwork.ipv4, isTrue);
    await player.open(
      const Media('https://media.example.invalid/live', extras: {'live': '1'}),
    );
    expect(opens.last['proxyPort'], 8136);
    expect(opens.last['ipv4'], isFalse);
    await player.open(const Media('file:///demo/video.m4s'));
    expect(opens.last.containsKey('proxyHost'), isFalse);
    expect(opens.last.containsKey('proxyPort'), isFalse);
  });
}

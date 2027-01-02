import 'package:PiliPlus/grpc/reply_page_window.dart';
import 'package:PiliPlus/pages/blacklist/uid_list.dart';
import 'package:PiliPlus/pages/tv/update_manifest.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const package = 'com.example.piliplus.tv';
  final source = Uri.parse(tvGithubFeed);
  Map<String, dynamic> artifact(String abi, int code, int min) {
    final name = '2.4.$code';
    final file = 'PiliPlus-TV-$name${abi.isEmpty ? '' : '-$abi'}.apk';
    return {
      'package': package,
      'versionName': name,
      'versionCode': code,
      'apk':
          'https://github.com/ertcm/PiliPlus/releases/download/tv-v$name/$file',
      'sha256': 'a' * 64,
      'mirrors': [
        'https://gitee.com/ertcm/PiliPlus-TV/releases/download/tv-v$name/$file',
      ],
      if (abi.isNotEmpty) 'abis': [abi],
      'minSdk': min,
    };
  }

  test('single file legacy schema and same-hash alternate channel', () {
    final old = artifact('', 3, 24)..remove('minSdk');
    final r = tvSelectRelease(old, source, package, 24, ['armeabi-v7a']);
    expect(r.code, 3);
    expect(tvDownloadUrls(r, 4, '', official: true).single.host, 'gitee.com');
    expect(tvDownloadUrls(r, 4, '', official: false), isEmpty);
    expect(tvDownloadUrls(r, 2, '', official: true).single, r.apk);
    expect(r.matchesPackage({'code': 3, 'sha256': 'b' * 64}), isFalse);
    expect(r.matchesPackage({'code': 4, 'sha256': r.sha}), isFalse);
  });
  test('OS ABI order, older Android and other products', () {
    final data = artifact('', 3, 24)
      ..['variants'] = [
        artifact('armeabi-v7a', 4, 24),
        artifact('arm64-v8a', 4, 24),
        artifact('x86_64', 4, 26),
        artifact('x86_64', 7, 24)..['package'] = '$package.legacy',
      ];
    TvRelease pick(int sdk, List<String> abis) =>
        tvSelectRelease(data, source, package, sdk, abis);
    expect(pick(24, ['armeabi-v7a']).apk.path, endsWith('-armeabi-v7a.apk'));
    final arm = pick(24, ['arm64-v8a', 'armeabi-v7a']);
    expect(arm.apk.path, endsWith('-arm64-v8a.apk'));
    expect(
      tvDownloadUrls(arm, 4, '', official: true).single.pathSegments.last,
      arm.apk.pathSegments.last,
    );
    expect(pick(24, ['x86_64']).code, 3);
    expect(pick(26, ['x86_64']).code, 4);
    expect(() => pick(19, ['x86']), throwsFormatException);
  });
  test(
    'UID import rejects concatenation, overflow, duplicates and empty values',
    () {
      final result = parseBlockedUids(
        ' 001，1 3;0 4a6；-1、999999999999999999999\n23',
      );
      expect(result.ids, {1, 3, 23});
      expect(result.invalid, 4);
    },
  );
  test(
    'universal full APK wins same-version splits on all supported systems',
    () {
      for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
        final data = artifact('', 3, 24)..['variants'] = [artifact(abi, 3, 24)];
        expect(
          tvSelectRelease(data, source, package, 24, [
            abi,
          ]).apk.pathSegments.last,
          'PiliPlus-TV-2.4.3.apk',
        );
        data['abis'] = ['armeabi-v7a', 'arm64-v8a', 'x86_64'];
        expect(
          tvSelectRelease(data, source, package, 24, [
            abi,
          ]).apk.pathSegments.last,
          'PiliPlus-TV-2.4.3.apk',
        );
      }
    },
  );

  test('2.4.3 root remains available to older clients and Intel devices', () {
    final root = artifact('', 3, 24);
    final arm = artifact('', 4, 24)..['abis'] = ['arm64-v8a', 'armeabi-v7a'];
    root['variants'] = [arm];
    expect(TvRelease.from(root, source, package).code, 3);
    for (final abi in ['arm64-v8a', 'armeabi-v7a']) {
      expect(tvSelectRelease(root, source, package, 24, [abi]).code, 4);
    }
    expect(
      tvSelectRelease(root, source, package, 24, [
        'x86_64',
        'armeabi-v7a',
      ]).code,
      3,
    );
    expect(
      () => tvSelectRelease(arm, source, package, 24, ['x86_64']),
      throwsFormatException,
    );
    expect(
      () => tvSelectRelease(arm, source, '$package.legacy', 24, ['arm64-v8a']),
      throwsFormatException,
    );
  });
  test('cursor cycles, final page and budget', () {
    final w = ReplyPageWindow('a');
    expect(w.canAdvance('b', end: false), isTrue);
    expect(w.canAdvance('a', end: false), isFalse);
    expect(w.canAdvance('c', end: false), isTrue);
    expect(w.canAdvance('d', end: false), isFalse);
    expect(ReplyPageWindow(null).canAdvance('x', end: true), isFalse);
    expect(ReplyPageWindow(null).canAdvance('', end: false), isFalse);
  });
  test('append-only playback settings', () {
    expect(PlayRepeat.listOrder.index, 1);
    expect(PlayRepeat.autoPlayRelated.index, 4);
    expect(PlayRepeat.partsOnly.index, 5);
  });
  test('retain exact signed bytes and isolate Akamai audio and video', () {
    const path = '/upgcxcode/01/%2fvideo.m4s?x=%2f&x=a+b&sig=aa%3D';
    const host = 'https://upos-sz-mirrorcosov.bilivideo.com';
    const aka = 'https://upos-hz-mirrorakam.akamaized.net$path';
    expect(
      VideoUtils.getCdnUrl([
        '$host:4483$path',
      ], defaultCDNService: CDNService.backupUrl),
      '$host$path',
    );
    expect(
      VideoUtils.getCdnUrl([
        '$host:4483$path',
      ], defaultCDNService: CDNService.ali),
      endsWith(path),
    );
    expect(VideoUtils.boundedAkamai(aka, aka), isTrue);
    expect(VideoUtils.boundedAkamai(aka, null), isTrue);
    expect(VideoUtils.boundedAkamai(aka, host), isFalse);
    expect(VideoUtils.boundedAkamai(host, aka), isFalse);
  });
}

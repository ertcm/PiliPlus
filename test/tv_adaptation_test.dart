import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:PiliPlus/pages/tv/update_manifest.dart';
import 'package:PiliPlus/pages/tv/vtt.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'TV auto update checks once per local day and tolerates clock rollback',
    () {
      final now = DateTime(2026, 12, 16, 1);
      expect(tvCheckDue(now, 0), isTrue);
      expect(
        tvCheckDue(now, DateTime(2026, 12, 16).millisecondsSinceEpoch),
        isFalse,
      );
      expect(
        tvCheckDue(now, DateTime(2026, 12, 15, 23).millisecondsSinceEpoch),
        isTrue,
      );
      expect(
        tvCheckDue(now, DateTime(2026, 12, 17).millisecondsSinceEpoch),
        isTrue,
      );
    },
  );
  test('电视版默认更新源与项目地址保持在同一个 Fork 分支', () {
    expect(tvProjectUrl, 'https://github.com/ertcm/PiliPlus/tree/android-tv');
    expect(
      tvGithubFeed,
      'https://raw.githubusercontent.com/ertcm/PiliPlus/android-tv/tv.json',
    );
    for (final v in [null, '', '  ', 'http://example.org/feed']) {
      expect(tvUpdateSource(v, builtIn: ''), tvGithubFeed);
    }
    expect(
      tvUpdateSource('  https://example.org/tv.json ', builtIn: tvGithubFeed),
      'https://example.org/tv.json',
    );
    expect(
      tvUpdateSource('', builtIn: 'https://example.org/feed'),
      'https://example.org/feed',
    );
  });
  group('遥控器长按', () {
    test('倍率随时间升档，每次新按键从首档开始', () {
      const duration = 4 * 3600;
      final stages = [
        for (int i = 0; i <= 5; i++)
          tvAcceleratedSeek(duration, i * 1000, 10).factor,
      ];
      expect(stages, [1, 2, 4, 8, 16, 32]);
      expect(tvAcceleratedSeek(duration, 0, 10).distance, 10);
      expect(tvAcceleratedSeek(duration, 999, 10).distance, 40);
      expect(tvAcceleratedSeek(duration, 1000, 10).distance, 60);
      expect(
        tvAcceleratedSeek(duration, 10000, 10).distance,
        greaterThan(7200),
      );
      expect(tvAcceleratedSeek(duration, 0, 10).factor, 1);
    });
    test('快退、快进偏移不越界，短片限制最高倍率', () {
      for (final seconds in [0, 1, 20, 300, 3600, 14400, 86400]) {
        var last = 0;
        for (final t in [0, 101, 512, 800, 1301, 3567, 4270, 9000, 3000000]) {
          final offset = tvAcceleratedSeek(seconds, t, 5);
          expect(offset.distance, inInclusiveRange(last, seconds));
          last = offset.distance;
          if (seconds <= 300) expect(offset.factor, lessThanOrEqualTo(2));
        }
      }
      expect(tvAcceleratedSeek(300, 2000, 0).distance, 0);
    });
    test('按片长模式使用累计时间，消除按键间隔和舍入误差', () {
      expect(tvRelativeStep(10800, 10000, 30), 3600);
      expect(tvRelativeStep(10800, 20000, 30), 7200);
      expect(tvRelativeStep(10800, 100000, 30), 10800);
      expect(tvRelativeStep(120, 500, 0), 0);
    });
  });
  test('影视付费、会员、预告与限免分别处理', () {
    expect(tvPgcAccess({'badge': '大会员', 'title': '付费预告'}), (
      paid: false,
      preview: false,
    ));
    expect(
      tvPgcAccess({
        'rights': {'pay': 1},
        'is_preview': true,
      }),
      (paid: true, preview: true),
    );
    expect(
      tvPgcAccess({
        'badge_infos': [
          {'text': '付费'},
          {'text': '限时免费'},
        ],
      }).paid,
      isFalse,
    );
    expect(
      tvPgcAccess({
        'badge_info': {'text': '单片购买'},
      }).paid,
      isTrue,
    );
    expect(
      tvShowPgc(tvPgcAccess({'index_show': '即将开播'}), true, false),
      isFalse,
    );
    expect(tvShowPgc(tvPgcAccess({'is_paid': 1}), false, true), isFalse);
  });
  test('高赞图标只跟随规定的属性位，保留其它位', () {
    expect(tvDanmakuText('测试', 3, true), '测试');
    expect(tvDanmakuText('测试', 12, true), '👍 测试');
    expect(tvDanmakuText('测试', 4, false), '测试');
  });
  test('视频字幕支持跨小时、逗号、VTT 设置、多行和乱序', () {
    final cues = tvVttCues(
      'WEBVTT\r\n\r\n1\r\n01:12:34,500 --> 01:12:37,000\r\n<b>甲</b>\r\n乙\r\n\r\n00:02.3 --> 00:03.99 align:start\r\nA &amp; B\r\n\r\n00:20.000 --> 00:10.000\r\n无效',
    );
    expect(cues, [(2300, 3990, 'A & B'), (4354500, 4357000, '甲\n乙')]);
  });
  test('固定搜索按类型去重，删除时保留原有排序', () {
    expect(
      tvPinnedSearches([
        '1:词',
        '6:词',
        '6:词',
        '7:词:副标题',
        '8:无效',
        '0:',
        '2:  ',
        null,
      ]),
      [(1, '词'), (6, '词'), (7, '词:副标题')],
    );
    expect(tvRemovePage([55, 2, 54, 56, 3], 54), [54, 2, 55, 3]);
    expect(tvPinnedSearches(List.generate(60, (i) => '1:词$i')).length, 24);
  });
  test('配置迁移校验类型、范围、敏感项与设置域', () {
    final data = tvLayoutData({
      'tv.holdMode': 3,
      'tv.engine': 1,
      'tv.render': 1,
      'tv.online': true,
      'tv.ipv4': false,
      'tv.apiApp': true,
      'tv.holdCard': 5,
      'tv.pinnedSearches': ['2:动画', '0:无效'],
      'danmakuOpacity': 2,
      'tv.engineX': 0,
      'bufferSize': 32,
      'systemProxyHost': 'example.invalid',
      'tv.updateFeed': 'https://example.invalid/',
      'blockUserID': 'id',
      'searchHistory': ['a'],
      'subtitlePreferenceV2': 9,
      'hardwareDecoding': 'bad',
      'playRepeat': 2,
    });
    expect(data, {
      'tv.holdMode': 3,
      'tv.engine': 1,
      'tv.render': 1,
      'tv.online': true,
      'tv.ipv4': false,
      'tv.apiApp': true,
      'tv.holdCard': 5,
      'tv.pinnedSearches': ['2:动画'],
      'bufferSize': 32.0,
    });
    expect(data['bufferSize'], isA<double>());
    expect(
      tvVideoData({
        'playRepeat': 4,
        'cacheVideoFit': 7,
        'playSpeedDefault': 1.25,
        'speedsList': [1, 1, 1.5],
        'drafts': [],
      }),
      {
        'playRepeat': 4,
        'playSpeedDefault': 1.25,
        'speedsList': [1.0, 1.5],
      },
    );
  });
  test('完整诊断仅包含有效代码位置，不复制消息和请求参数', () {
    final record = {
      'error': 'StateError: private',
      'dateTime': '2026-12-16 12:20:00',
      'stackTrace': '#0 f (package:PiliPlus/pages/tv/player.dart:13:9)\n#1 f (package:flutter/widget.dart:55)\nhttps://example.invalid/a?private=1\nC:/private.txt',
    };
    final detailed = tvLogRecord(record, detailed: true);
    expect(detailed, contains('StateError'));
    expect(detailed, contains('flutter/widget.dart:55'));
    expect(detailed, isNot(contains('private')));
    expect(
      tvLogRecord(record, detailed: false),
      isNot(contains('flutter/widget')),
    );
  });
  test('只接受本电视包对应的 HTTPS 更新清单和 SHA-256', () {
    final source = Uri.parse('https://example.invalid/tv/release.json');
    const name = 'com.example.piliplus.tv';
    final valid = {
      'versionCode': 10,
      'versionName': 'next',
      'package': name,
      'apk': 'tv.apk',
      'sha256': 'a' * 64,
    };
    expect(TvRelease.from(valid, source, name).apk, source.resolve('tv.apk'));
    expect(TvRelease.from(valid, source, name).size, isNull);
    expect(
      TvRelease.from({...valid, 'size': 73975839}, source, name).size,
      73975839,
    );
    expect(TvRelease.from({...valid, 'size': -1}, source, name).size, isNull);
    for (final change in [
      {'apk': 'http://example.invalid/a.apk'},
      {'package': 'phone'},
      {'sha256': 'fail'},
      {'versionCode': '1'},
    ]) {
      expect(
        () => TvRelease.from({...valid, ...change}, source, name),
        throwsFormatException,
      );
    }
    expect(
      tvSecureUpdate(Uri.parse('https://user@example.invalid/a')),
      isFalse,
    );
  });
}

import 'dart:async';

import 'package:PiliPlus/pages/video/play_info_request.dart';
import 'package:PiliPlus/models_new/video/video_play_info/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_play_info/view_point.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('menu and startup share a single query, covered returns keep successful data', () async {
    final request = PlayInfoRequest();
    final barrier = Completer<bool>();
    var started = 0;
    Future<bool> load(CancelToken token) {
      started++;
      return barrier.future;
    }

    final startup = request.ensure(load);
    final manual = request.ensure(load);
    expect(identical(startup, manual), isTrue);
    barrier.complete(true);
    expect(await startup, isTrue);
    request.interrupt();
    expect(await request.ensure(load), isTrue);
    expect(started, 1);
    request.reset();
    expect(await request.ensure(load), isTrue);
    expect(started, 2);
  });

  test('return after coverage can retry, stale completion cannot detach a newer query', () async {
    final request = PlayInfoRequest();
    final one = Completer<bool>(), two = Completer<bool>();
    late CancelToken previous;
    final old = request.ensure((token) {
      previous = token;
      return one.future;
    });
    request.interrupt();
    expect(previous.isCancelled, isTrue);
    final current = request.ensure((_) => two.future);
    one.complete(true);
    expect(await old, isFalse);
    expect(identical(request.ensure((_) async => false), current), isTrue);
    two.complete(false);
    expect(await current, isFalse);
    expect(
      await request.ensure((_) => throw const FormatException('body')),
      isFalse,
    );
    expect(await request.ensure((_) async => true), isTrue);
  });

  test('malformed markers cannot discard valid chapters, subtitles or interaction metadata', () {
    final info = PlayInfoData.fromJson({
      'last_play_cid': '101',
      'view_points': [
        7,
        null,
        {'type': 1, 'from': 0, 'to': 4},
        {'type': 2, 'from': 10, 'to': 9},
        {'type': '2', 'from': '2', 'to': '5', 'content': 'part 2'},
        {'type': 2, 'from': -3, 'to': 1},
        {'type': 2, 'from': 0, 'to': 2, 'content': 'part 1'},
        {'type': 2, 'from': 2, 'to': 6, 'content': 'duplicate'},
        {'type': 2, 'from': {}, 'to': 8},
        {'type': 2, 'to': null},
      ],
      'interaction': {'history_node': false, 'graph_version': '33'},
      'subtitle': {
        'subtitles': [
          {'id': 10, 'lan': 'zh-CN', 'subtitle_url': '//example.invalid/track'},
        ],
      },
    });
    expect(info.subtitle!.subtitles!.single.id, 10);
    expect(info.viewPoints!.map((v) => v.content), ['part 1', 'part 2']);
    expect(info.viewPoints!.last.toSegment(10).end, .5);
    expect(info.lastPlayCid, 101);
    expect(info.interaction!.graphVersion, 33);
    expect(info.interaction!.historyNode, isNull);
    final empty = PlayInfoData.fromJson({
      'view_points': 1,
      'interaction': [],
      'subtitle': 'error',
    });
    expect(empty.viewPoints, isNull);
    expect(empty.subtitle, isNull);
    expect(empty.interaction, isNull);
  });

  test(
    'local scan only drops damaged tracks and unreadable chapter ranges',
    () {
      final subs = LocalSubtitle.fromCache([
        1,
        null,
        {'id': 1, 'lan': null},
        {'id': '-1', 'lan': 'ai-zh', 'type': '1', 'lan_doc': '中文（AI）'},
        {'id': -1, 'lan': 'en', 'type': 0},
        {'id_str': '2', 'lan': 'en', 'type': 0},
        {'id': 'bad', 'lan': 'ja'},
      ], 'cache');
      expect(subs!.map((s) => s.id), [-1, 2]);
      expect(subs.first.lanDoc, '中文（AI）');
      expect(subs.first.isAi, isTrue);
      expect(subs.last.lanDoc, 'en');
      expect(subs.first.path, contains('-1.'));
      final chapters = ViewPoint.fromCache([
        {},
        1,
        {'to': 4},
        {'type': 2, 'to': 8},
        {'from': 0, 'to': -1},
      ]);
      expect(chapters!.map((c) => c.from), [0, 4]);
      expect(chapters.map((c) => c.to), [4, 8]);
    },
  );
}

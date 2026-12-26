import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/models/user/danmaku_block.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/segment_cache.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart' show CancelToken;

const _length = DmUtils.segLength;

DanmakuElem _item(int ms, [String text = 'same', String sender = 'ok']) =>
    DanmakuElem(progress: ms, content: text, mode: 1, midHash: sender);
DanmakuSegment _segment(int index) => DanmakuSegment(
  [_item(_length * index + 33)],
  filters: RuleFilter.empty(),
  merge: false,
);

void main() {
  test(
    'overlay and picker share a request, prefetch only a valid neighbour',
    () async {
      final reads = <int>[];
      final cache = DanmakuSegments(33, (index, _) async {
        reads.add(index);
        return _segment(index);
      })..prime(0);
      for (int i = 0; i < 25; i++) {
        expect(cache.at(i, duration: _length * 2), isNull);
      }
      final value = await cache.load(0, manual: true);
      expect(
        cache.at(99, duration: _length * 2)!.single,
        same(value!.rows.single),
      );
      expect(cache.at(100, duration: _length * 2), isNull);
      cache.at(_length - 12001, duration: _length * 2);
      expect(reads, [0]);
      cache.at(_length - 12000, duration: _length * 2);
      await cache.load(1);
      expect(
        cache.at(_length, duration: _length * 2)!.single.progress,
        _length + 33,
      );
      cache.at(_length * 2 - 10, duration: _length * 2);
      expect(reads, [0, 1]);
    },
  );

  test(
    'a long seek evicts old segments without changing the list selection',
    () async {
      final reads = <int>[];
      final cache = DanmakuSegments(1, (index, _) async {
        reads.add(index);
        return _segment(index);
      });
      for (final n in [0, 1, 2, 1, 0, 400, 401, 400]) {
        cache.prime(n * _length);
        await cache.load(n);
      }
      expect(reads, [0, 1, 2, 0, 400, 401]);
      final distant = await cache.load(5, manual: true);
      expect(distant!.rows.single.progress, _length * 5 + 33);
      expect(cache.at(_length * 400, duration: _length * 600), isNotEmpty);
      cache.prime(_length * 5);
      await cache.load(5);
      expect(reads, [0, 1, 2, 0, 400, 401, 5, 5]);
    },
  );

  test('corrupt and unavailable segments back off and manual retry bypasses the delay', () async {
    int now = 0, attempt = 0;
    final cache = DanmakuSegments(7, (i, _) {
      attempt++;
      if (attempt == 1) throw const FormatException();
      return Future.value(attempt == 2 ? null : _segment(i));
    }, clock: () => now)..prime(0);
    expect(await cache.load(0), isNull);
    for (now = 1; now < 2000; now++) {
      cache.at(now, duration: _length);
    }
    expect(attempt, 1);
    expect(await cache.load(0), isNull);
    expect(attempt, 2);
    expect(cache.load(0), isNull);
    expect(await cache.load(0, manual: true), isNotNull);
    expect(attempt, 3);
  });

  test('fast skipping limits concurrency and late results cannot revive a disposed episode', () async {
    final pending = <Completer<DanmakuSegment?>>[];
    final cache = DanmakuSegments(7, (i, _) {
      final c = Completer<DanmakuSegment?>();
      pending.add(c);
      return c.future;
    })..prime(0);
    final old = cache.load(0);
    for (int i = 1; i < 99; i++) {
      cache.prime(i * _length);
    }
    expect(pending, hasLength(2));
    final manual = cache.load(80, manual: true);
    expect(pending, hasLength(3));
    cache.dispose();
    for (final c in pending) {
      c.complete(_segment(0));
    }
    expect(await old, isNull);
    expect(await manual, isNull);
    expect(cache.at(0, duration: _length), isNull);
    expect(cache.load(0, manual: true), isNull);
  });

  test(
    'distant seeks abort obsolete requests but preserve an open picker',
    () async {
      final calls = <int, CancelToken>{};
      final never = Completer<DanmakuSegment?>();
      final source = DanmakuSegments(44, (i, token) {
        calls[i] = token;
        return i == 12 ? Future.value(_segment(i)) : never.future;
      })..prime(0);
      final first = source.load(0)!;
      source.prime(_length);
      final manual = source.load(1, manual: true)!;
      source.prime(_length * 12);
      expect(calls[0]!.isCancelled, isTrue);
      expect(calls[1]!.isCancelled, isFalse);
      expect(await first.timeout(const Duration(seconds: 1)), isNull);
      expect(await source.load(12), isNotNull);
      expect(source.at(_length * 12, duration: _length * 22), isNotEmpty);
      source.dispose();
      expect(calls[1]!.isCancelled, isTrue);
      expect(await manual.timeout(const Duration(seconds: 1)), isNull);
      never.complete(_segment(0));
      expect(source.load(1, manual: true), isNull);
    },
  );

  testWidgets(
    'a stalled segment releases its slot, backs off and ignores late data',
    (tester) async {
      int now = 0;
      final calls = <CancelToken>[];
      final events = <(int, int, int?, bool)>[];
      final lateReply = Completer<DanmakuSegment?>();
      final cache = DanmakuSegments(
        9,
        (i, token) {
          calls.add(token);
          return calls.length == 1
              ? lateReply.future
              : Future.value(_segment(i));
        },
        clock: () => now,
        loadTimeout: const Duration(seconds: 10),
        onLoad: (i, ms, rows, timeout) => events.add((i, ms, rows, timeout)),
      )..prime(0);
      final first = cache.load(0)!;
      await tester.pump(const Duration(milliseconds: 9999));
      expect(calls.single.isCancelled, isFalse);
      now = 10000;
      await tester.pump(const Duration(milliseconds: 1));
      expect(await first, isNull);
      expect(calls.single.isCancelled, isTrue);
      expect(events, [(0, 10000, null, true)]);
      now = 11999;
      cache.prime(0);
      expect(calls, hasLength(1));
      now++;
      final fresh = await cache.load(0);
      expect(fresh, isNotNull);
      lateReply.complete(_segment(0));
      await tester.pump();
      expect(await cache.load(0), same(fresh));
      expect(events, [(0, 10000, null, true), (0, 0, 1, false)]);
      expect(calls, hasLength(2));
      cache.dispose();
    },
  );

  testWidgets(
    'seeking and disposal cancel deadlines without reporting errors',
    (tester) async {
      final tokens = <CancelToken>[];
      final reports = <int>[];
      final never = Completer<DanmakuSegment?>();
      final cache =
          DanmakuSegments(
              42,
              (i, token) {
                tokens.add(token);
                return never.future;
              },
              loadTimeout: const Duration(seconds: 10),
              onLoad: (i, ms, rows, timeout) => reports.add(i),
            )
            ..prime(0)
            ..prime(_length * 15);
      await tester.pump();
      cache.prime(0);
      await tester.pump();
      expect(tokens, hasLength(3));
      cache.dispose();
      await tester.pump(const Duration(seconds: 11));
      expect(tokens.every((t) => t.isCancelled), isTrue);
      expect(reports, isEmpty);
      never.complete(null);
    },
  );

  test('a blocked duplicate neither hides nor inflates an allowed one', () {
    final segment = DanmakuSegment(
      [
        _item(112, 'same', 'muted'),
        _item(200),
        _item(211, 'same', 'me'),
        _item(314),
        _item(221, 'blocked by word'),
        _item(224, 'blocked by word', 'me'),
        _item(-1),
        _item(400, ''),
      ],
      filters: RuleFilter(['word'], [], {'muted'}),
      merge: true,
      self: 'me',
    );
    expect(segment.buckets.keys, [2]);
    expect(segment.buckets[2]!.first.count, 2);
    expect(segment.buckets[2]!.map((e) => e.isSelf), [false, true, true]);
    expect(segment.rows.map((e) => e.progress), [200, 211, 314, 224]);
  });

  test(
    'empty and invalid account rules are isolated, valid rules still work',
    () {
      final data = DanmakuBlockDataModel.fromJson({
        'rule': [
          null,
          'wrong',
          {'id': 6, 'type': 0, 'filter': ''},
          {'id': 1, 'type': 1, 'filter': '['},
          {'id': 2, 'type': 1, 'filter': '//'},
          {'id': 3, 'type': 0, 'filter': 'word'},
          {'id': 4, 'type': 1, 'filter': r'/test[0-9]+/'},
          {'id': 5, 'type': 2, 'filter': 'hidden'},
        ],
      });
      final filters = RuleFilter.fromRuleTypeEntries([
        data.rule,
        data.rule1,
        data.rule2,
      ]);
      expect(filters.count, 3);
      expect(filters.remove(_item(1)), isFalse);
      expect(filters.remove(_item(2, 'word')), isTrue);
      expect(filters.remove(_item(3, 'TeSt123')), isTrue);
      expect(filters.remove(_item(4, 'message', 'hidden')), isTrue);
      expect(RuleFilter.cacheKey(12), isNot(RuleFilter.cacheKey(13)));
    },
  );

  test('offline archive keeps exact segment boundaries, UTF-8, unknown fields and state', () async {
    final dir = await Directory.systemTemp.createTemp('tv-cache-test');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/danmaku.proto');
    expect(await OfflineDanmaku.read(f.path), isNull);
    final bytes = DmSegMobileReply(
      state: 1,
      elems: [
        _item(_length, '新片段😀'),
        _item(_length - 1, '上段末尾'),
        _item(0, '开始'),
        _item(-1, '忽略'),
        for (int i = 0; i < 512; i++) _item(4 * _length + i, '内容 $i'),
      ],
    ).writeToBuffer();
    await f.writeAsBytes([0xf8, 0x07, 0x01, ...bytes]);
    final archive = (await OfflineDanmaku.read(f.path))!;
    expect((await archive.rows(0)).map((i) => i.content), ['上段末尾', '开始']);
    expect((await archive.rows(1)).single.content, '新片段😀');
    expect(await archive.rows(2), isEmpty);
    expect((await archive.rows(4)).last.content, '内容 511');
    expect(
      () => OfflineDanmaku.fromBytes(Uint8List.fromList([10, 6, 1])),
      throwsA(anything),
    );
  });
}

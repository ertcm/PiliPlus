import 'dart:async';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/segment_cache.dart';
import 'package:PiliPlus/pages/tv/danmaku_source.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sample = DmSegMobileReply(
    elems: [DanmakuElem(progress: 1212, content: '第一条')],
  );
  test('the same segment decodes with gzip, identity or no encoding', () async {
    final raw = sample.writeToBuffer();
    final compressed = Uint8List.fromList(gzip.encode(raw));
    for (final (bytes, encoding) in [
      (compressed, 'gzip'),
      (compressed, ' GZip '),
      (raw, 'identity'),
      (raw, ''),
    ]) {
      final result = await TvDanmakuSource.decodeWeb(bytes, encoding);
      expect(result?.elems.single.content, '第一条');
      expect(result?.elems.single.progress, 1212);
    }
  });

  test('brotli HTTP payload is decompressed before protobuf parsing', () async {
    // Brotli-encoded DmSegMobileReply with one row at 1212 ms.
    final bytes = Uint8List.fromList([
      11,
      5,
      128,
      10,
      9,
      16,
      188,
      9,
      58,
      4,
      116,
      101,
      115,
      116,
      3,
    ]);
    final result = await TvDanmakuSource.decodeWeb(bytes, 'br');
    expect(result?.elems.single.content, 'test');
    expect(result?.elems.single.progress, 1212);
  });

  test('failed decompression cannot cache an empty segment', () async {
    final broken = Uint8List.fromList([31, 139, 8, 0]);
    expect(await TvDanmakuSource.decodeWeb(broken, 'gzip'), isNull);
    expect(await TvDanmakuSource.decodeWeb(broken, 'br'), isNull);
    final valid = Uint8List.fromList(gzip.encode(sample.writeToBuffer()));
    for (final cut in [1, 4, 8]) {
      final partial = Uint8List.sublistView(valid, 0, valid.length - cut);
      expect(await TvDanmakuSource.decodeWeb(partial, 'gzip'), isNull);
    }
    expect(
      await TvDanmakuSource.decodeWeb(sample.writeToBuffer(), 'other'),
      isNull,
    );
    final empty = Uint8List.fromList(gzip.encode([]));
    expect((await TvDanmakuSource.decodeWeb(empty, 'gzip'))?.elems, isEmpty);
  });

  test('large compressed responses retain every row and its timing', () async {
    final raw = DmSegMobileReply(
      elems: List.generate(
        2500,
        (i) => DanmakuElem(progress: i * 100, content: '测试弹幕第$i条'),
      ),
    ).writeToBuffer();
    final compressed = Uint8List.fromList(gzip.encode(raw));
    expect(compressed.length, lessThan(65536));
    final result = await TvDanmakuSource.decodeWeb(compressed, 'gzip');
    expect(result?.elems, hasLength(2500));
    expect(result?.elems.last.progress, 249900);
    expect(result?.elems.last.content, '测试弹幕第2499条');
  });

  test('web segment preserves timestamps, valid empty and closed replies', () {
    final reply = TvDanmakuSource.parse(sample.writeToBuffer());
    expect(reply?.elems.single.content, '第一条');
    expect(reply?.elems.single.progress, 1212);
    expect(TvDanmakuSource.parse(Uint8List(0))?.elems, isEmpty);
    expect(
      TvDanmakuSource.parse(DmSegMobileReply(state: 1).writeToBuffer())?.state,
      1,
    );
    for (final data in [
      [0x0a, 0xff, 0xff],
      [0x78, 1],
      '{"code":-400}'.codeUnits,
      '<html>'.codeUnits,
    ]) {
      expect(TvDanmakuSource.parse(Uint8List.fromList(data)), isNull);
    }
  });

  testWidgets('only a stalled app request switches to the web transport once', (
    tester,
  ) async {
    final first = Completer<DmSegMobileReply?>();
    final root = CancelToken();
    late CancelToken child;
    late (bool, bool) cancellationAtSwitch;
    int calls = 0;
    final fetch = TvDanmakuSource.read(
      token: root,
      current: () => true,
      mobile: (token) {
        child = token;
        return first.future;
      },
      web: () async {
        calls++;
        cancellationAtSwitch = (child.isCancelled, root.isCancelled);
        return sample;
      },
    );
    await tester.pump(const Duration(milliseconds: 3999));
    expect(calls, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(await fetch, same(sample));
    expect(cancellationAtSwitch, (true, false));
    first.complete(DmSegMobileReply(state: 1));
    await tester.pump(const Duration(seconds: 10));
    expect(calls, 1);
  });

  test(
    'successful, closed, empty and refused replies never trigger fallback',
    () async {
      for (final data in [
        sample,
        DmSegMobileReply(state: 1),
        DmSegMobileReply(),
        null,
      ]) {
        final result = await TvDanmakuSource.read(
          token: CancelToken(),
          current: () => true,
          mobile: (_) async => data,
          web: () => fail('unnecessary request'),
        );
        expect(result, same(data));
      }
    },
  );

  testWidgets('web fallback shares the deadline and cannot overwrite a retry', (
    tester,
  ) async {
    final lateWeb = Completer<DmSegMobileReply?>();
    final mobile = Completer<DmSegMobileReply?>();
    final events = <bool>[];
    late CancelToken first;
    int calls = 0;
    int switches = 0;
    final cache = DanmakuSegments(
      123,
      (index, token) async {
        if (++calls == 1) {
          first = token;
          await TvDanmakuSource.read(
            token: token,
            current: () => true,
            mobile: (_) => mobile.future,
            web: () {
              switches++;
              return lateWeb.future;
            },
          );
        }
        return DanmakuSegment(
          sample.elems,
          filters: RuleFilter.empty(),
          merge: false,
        );
      },
      loadTimeout: const Duration(seconds: 10),
      onLoad: (_, _, _, expired) => events.add(expired),
    )..prime(0);
    final pending = cache.load(0)!;
    await tester.pump(const Duration(seconds: 4));
    expect(switches, 1);
    mobile.complete(sample);
    await tester.pump(const Duration(milliseconds: 5999));
    expect(events, isEmpty);
    expect(first.isCancelled, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(await pending, isNull);
    expect(first.isCancelled, isTrue);
    final retry = await cache.load(0, manual: true);
    expect(retry, isNotNull);
    lateWeb.complete(sample);
    await tester.pump();
    expect(await cache.load(0), same(retry));
    expect(events, [true, false]);
    cache.dispose();
  });

  testWidgets('a late web response cannot follow a seek or account change', (
    tester,
  ) async {
    for (final cancel in [false, true]) {
      final token = CancelToken();
      final web = Completer<DmSegMobileReply?>();
      bool current = true;
      int switches = 0;
      final result = TvDanmakuSource.read(
        token: token,
        current: () => current,
        mobile: (child) async {
          await child.whenCancel;
          return null;
        },
        web: () {
          switches++;
          return web.future;
        },
      );
      await tester.pump(const Duration(seconds: 4));
      expect(switches, 1);
      if (cancel) {
        token.cancel();
      } else {
        current = false;
      }
      web.complete(sample);
      await tester.pump();
      expect(await result, isNull);
    }
  });

  testWidgets('navigation or an account change prevents a late fallback', (
    tester,
  ) async {
    for (final cancel in [true, false]) {
      final first = Completer<DmSegMobileReply?>();
      final token = CancelToken();
      bool current = true;
      late CancelToken child;
      final result = TvDanmakuSource.read(
        token: token,
        current: () => current,
        mobile: (t) {
          child = t;
          return first.future;
        },
        web: () => fail('stale request'),
      );
      if (cancel) {
        token.cancel();
      } else {
        current = false;
      }
      await tester.pump(const Duration(seconds: 5));
      expect(await result, isNull);
      expect(child.isCancelled, isTrue);
      first.complete(sample);
    }
  });
}

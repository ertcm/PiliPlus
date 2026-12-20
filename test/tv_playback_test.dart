import 'dart:async';

import 'package:PiliPlus/pages/tv/episode_panel.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/shot_window.dart';
import 'package:PiliPlus/pages/tv/playback_menu.dart';
import 'package:PiliPlus/pages/tv/vtt.dart';
import 'package:PiliPlus/pages/tv/buffering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('reports serialize per user and part, keeping a newer seek back instead of a larger time', () async {
    final writes = TvHistoryWrites();
    final pending = Completer<void>();
    final sent = <(int, int, int)>[];
    Future<void> add(int uid, int part, int progress) => writes.enqueue(
      uid: uid,
      cid: part,
      allowed: () => true,
      report: () async {
        sent.add((uid, part, progress));
        if (progress == 100) await pending.future;
      },
    );
    final loading = add(1, 1, 100);
    final superseded = add(1, 1, 120);
    final latest = add(1, 1, 45);
    expect(latest, same(superseded));
    await add(2, 1, 123);
    await add(1, 2, 125);
    expect(sent, [(1, 1, 100), (2, 1, 123), (1, 2, 125)]);
    pending.completeError(StateError('offline'));
    await Future.wait([loading, superseded, latest]);
    expect(sent.last, (1, 1, 45));
    await add(1, 1, -1);
    expect(sent.last, (1, 1, -1));
  });

  test('retired sessions and private mode suppress queued reports and permit a later session', () async {
    final writes = TvHistoryWrites();
    final waiting = Completer<void>();
    var enabled = true;
    final sent = <int>[];
    Future<void> add(int value) => writes.enqueue(
      uid: 123,
      cid: 456,
      allowed: () => enabled,
      report: () async {
        sent.add(value);
        if (value == 1) await waiting.future;
      },
    );
    final a = add(1), b = add(2);
    enabled = false;
    waiting.complete();
    await Future.wait([a, b]);
    expect(sent, [1]);
    enabled = true;
    await add(3);
    expect(sent, [1, 3]);
  });

  test(
    'live edge and unknown duration are never mistaken for end of episode',
    () {
      expect(tvReachedEnd(live: true, duration: 4000, position: 4000), isFalse);
      expect(tvReachedEnd(live: false, duration: 0, position: 0), isFalse);
      expect(tvReachedEnd(live: false, duration: 0, position: 700), isFalse);
      expect(tvReachedEnd(live: false, duration: 4000, position: 3950), isTrue);
      expect(
        tvReachedEnd(live: false, duration: 4000, position: 3200),
        isFalse,
      );
    },
  );
  test(
    'background play waits for resumed even if a video finishes loading late',
    () {
      final gate = TvBackgroundPlayback();
      final calls = <String>[];
      void state(
        AppLifecycleState lifecycle, {
        bool playing = false,
        bool allow = false,
      }) => gate.update(
        lifecycle,
        playing: playing,
        allowBackground: allow,
        pause: () => calls.add('pause'),
        resume: () => calls.add('play'),
      );
      state(.inactive, playing: true);
      expect(calls, isEmpty);
      state(.hidden, playing: true);
      state(.paused, playing: true);
      state(.inactive);
      expect(calls, ['pause']);
      state(.resumed);
      state(.resumed);
      expect(calls, ['pause', 'play']);
      state(.hidden);
      expect(gate.requestPlay(), false);
      state(.paused);
      state(.resumed);
      expect(calls, ['pause', 'play', 'play']);
      state(.hidden, playing: true);
      gate.cancel();
      state(.resumed);
      expect(calls.last, 'pause');
      state(.hidden);
      state(.paused);
      state(.resumed);
      state(.paused, playing: true, allow: true);
      expect(gate.requestPlay(), isTrue);
      state(.resumed);
      expect(calls, ['pause', 'play', 'play', 'pause']);
    },
  );

  test('pause wins against stale playing events, HOME, decoder changes and reconnect', () {
    final gate = TvBackgroundPlayback()..beginSource(autoplay: true);
    var pauses = 0, resumes = 0;
    void state(AppLifecycleState lifecycle, {bool playing = true}) =>
        gate.update(
          lifecycle,
          playing: playing,
          allowBackground: false,
          pause: () => pauses++,
          resume: () => resumes++,
        );
    expect(gate.canPlayNow, isTrue);
    gate.cancel();
    expect(gate.canPlayNow, isFalse);
    expect(gate.afterChange(playing: true, failed: true), isFalse);
    state(.hidden);
    state(.paused);
    state(.resumed);
    expect(pauses, 1);
    expect(resumes, 0);
    expect(gate.canPlayNow, isFalse);
    expect(gate.requestPlay(), isTrue);
    expect(gate.afterChange(playing: false, failed: false), isTrue);
    state(.hidden);
    expect(gate.canPlayNow, isFalse);
    state(.resumed, playing: false);
    expect(resumes, 1);
    expect(gate.canPlayNow, isTrue);
    state(.hidden);
    gate.beginSource(autoplay: false);
    state(.resumed);
    expect(resumes, 1);
    expect(gate.requested, isFalse);
    gate.beginSource(autoplay: true);
    expect(gate.canPlayNow, isTrue);
    gate.cancel();
    expect(gate.afterChange(playing: true, failed: false), isFalse);
  });

  test(
    'quality switches preserve pause, play, background and sleep intent',
    () {
      final gate = TvBackgroundPlayback();
      bool next({bool playing = false, bool failed = false}) =>
          gate.afterChange(playing: playing, failed: failed);
      expect(next(), isFalse);
      expect(next(playing: true), isTrue);
      expect(next(failed: true), isTrue);
      gate.update(
        .hidden,
        playing: true,
        allowBackground: false,
        pause: () {},
        resume: () {},
      );
      expect(next(), isTrue);
      gate.cancel();
      expect(next(), isFalse);
      expect(next(playing: true), isFalse);
      gate.update(
        .resumed,
        playing: false,
        allowBackground: false,
        pause: () {},
        resume: () => fail('timer prevented resume'),
      );
      expect(next(), isFalse);
    },
  );

  testWidgets(
    'settings follow a single column and retain focus through nested choices',
    (tester) async {
      final cursor = TvPlaybackCursor();
      int? action;
      bool changed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                while (context.mounted) {
                  final selected = await showDialog<TvPlaybackItem>(
                    context: context,
                    builder: (_) => TvPlaybackMenu([
                      TvPlaybackItem('画质', () {
                        action = 1;
                      }, value: '1080P'),
                      if (changed)
                        TvPlaybackItem('音质', () {
                          action = 2;
                        }),
                      TvPlaybackItem('解码器', () {
                        action = 3;
                      }, value: '硬件优先'),
                      const TvPlaybackItem.group('空组', []),
                      TvPlaybackItem.group('字幕设置', [
                        TvPlaybackItem('轨道', () {
                          action = 4;
                        }),
                        TvPlaybackItem('大小', () async {
                          await Future<void>.delayed(Duration.zero);
                          action = 5;
                          changed = true;
                        }, value: changed ? '1.5 ×' : '1 ×'),
                      ]),
                      for (var i = 0; i < 11; i++)
                        TvPlaybackItem('分项$i', () {
                          action = 100 + i;
                        }, resume: false),
                    ], cursor),
                  );
                  if (selected == null) return;
                  await selected.action!();
                  if (!selected.resume) return;
                }
              },
              child: const Text('菜单'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('菜单'));
      await tester.pumpAndSettle();
      expect(find.text('空组'), findsNothing);
      expect(find.text('1 / 14'), findsOneWidget);
      expect(find.text('1080P'), findsOneWidget);
      expect(find.text('硬件优先'), findsOneWidget);
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowRight);
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('3 / 14'), findsOneWidget);
      expect(action, isNull);
      await press(LogicalKeyboardKey.select);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.select);
      expect(action, 5);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('1.5 ×'), findsOneWidget);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(find.text('4 / 15'), findsOneWidget);
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.select);
      expect(action, 3);
      expect(find.text('3 / 15'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await press(LogicalKeyboardKey.arrowUp);
      }
      expect(find.text('15 / 15'), findsOneWidget);
      await press(LogicalKeyboardKey.select);
      expect(action, 110);
      expect(find.text('播放设置'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  test('rapid switches serialize, skip superseded opens and ignore stale completion', () async {
    final changes = TvSourceChanges();
    final first = Completer<void>(), started = Completer<void>();
    final events = <String>[];
    final a = changes.replace((current) async {
      events.add('open A');
      started.complete();
      await first.future;
      if (current()) events.add('play A');
    });
    await started.future;
    final b = changes.replace((_) async {
      events.add('open B');
    });
    final c = changes.replace((current) async {
      events.add('open C');
      if (current()) events.add('play C');
    });
    expect(events, ['open A']);
    first.complete();
    await Future.wait([a, b, c]);
    expect(events, ['open A', 'open C', 'play C']);
  });

  test('a failed open releases the queue and disposal invalidates pending callbacks', () async {
    final changes = TvSourceChanges();
    await expectLater(
      changes.replace((_) async => throw StateError('backend failed')),
      throwsStateError,
    );
    var calls = 0;
    await changes.replace((current) async {
      expect(current(), isTrue);
      calls++;
      changes.close();
      expect(current(), isFalse);
    });
    await changes.replace((_) async {
      calls++;
    });
    expect(calls, 1);
  });

  test('missing segment durations share remaining time without changing known boundaries', () {
    expect(tvSegmentDurations([1000, -1, 0, 3000], 10001), [
      1000,
      3001,
      3000,
      3000,
    ]);
    expect(tvSegmentDurations([1000, 0, 3000], 0), [1000, 2000, 3000]);
    expect(tvSegmentDurations([0, 0], 0), everyElement(greaterThan(0)));
    expect(tvSegmentDurations([200, 100], 1), [200, 100]);
    expect(tvSegmentDurations([], 1), isEmpty);
  });
  test('TV subtitle selection respects non-AI preferences and mute mode', () {
    int choose(
      int mode,
      List<String> tracks, {
      bool muted = false,
      String lang = 'zh',
    }) => tvSubtitleIndex(tracks, preferred: lang, mode: mode, muted: muted);
    expect(choose(0, ['zh']), 0);
    expect(choose(1, ['ai-zh', 'zh-Hans']), 2);
    expect(choose(1, ['ai-en', 'ai-zh']), 2);
    expect(choose(2, ['ai-zh', 'en', 'zh_CN']), 3);
    expect(choose(2, ['ai-zh']), 0);
    expect(choose(3, ['ai-zh']), 0);
    expect(choose(3, ['ai-zh'], muted: true), 1);
    expect(choose(1, []), 0);
  });

  testWidgets('a playback failure keeps retry visible at TV sizes', (
    tester,
  ) async {
    int retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvPlaybackFailure(
            message: tvPlaybackHint('ERROR_CODE_DECODING_FAILED'),
            action: '重新加载',
            focused: true,
            retry: () => retries++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('重新加载'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });
  test(
    'playback address hints use local labels even for private server messages',
    () {
      const raw = 'https://example.invalid/video?access_key=private';
      for (final e in <String, String>{
        '地区限制': '地区',
        '大会员专享': '大会员',
        '充电专属': '充电',
        '视频不存在': '视频已失效',
        '请求超时': '网络',
        '未登录': '登录',
        '无权限': '权限',
        '视频片段地址缺失': '片段',
        '站内验证': '验证',
        '未知': '重试',
      }.entries) {
        final hint = tvSourceHint('${e.key} $raw');
        expect(hint, contains(e.value));
        expect(hint, isNot(contains('private')));
        expect(hint, isNot(contains('https')));
      }
      expect(tvSourceHint(raw, code: 87008), contains('充电'));
      expect(tvSourceHint(null, code: -404), contains('失效'));
    },
  );
  test('playback failures give useful hints without exposing the source', () {
    expect(tvPlaybackHint('ERROR_CODE_DECODING_FAILED'), contains('解码'));
    expect(tvPlaybackHint('ERROR_CODE_IO_BAD_HTTP_STATUS'), contains('重新获取'));
    expect(
      tvPlaybackHint('ERROR_CODE_IO_NETWORK_CONNECTION_FAILED'),
      contains('网络'),
    );
    expect(tvPlaybackHint('ERROR_CODE_IO_FILE_NOT_FOUND'), contains('缓存'));
    expect(
      tvPlaybackHint('Unknown https://example.org?token=x'),
      isNot(contains('token')),
    );
  });
  test(
    'custom filter validation rejects invalid types, ranges and duplicate keys',
    () {
      for (final valid in [
        'loudnorm=I=-16:LRA=11:TP=-1.5',
        'dynaudnorm=g=5:f=250:r=0.9:p=0.5',
      ]) {
        expect(tvAudioError(valid), isNull);
      }
      for (final invalid in [
        'loudnorm=I=NaN',
        'loudnorm=TP=4',
        'loudnorm=I=3=3',
        'dynaudnorm=g=2',
        'dynaudnorm=g=4',
        'dynaudnorm=p=1:p=0',
        'loudnorm=I=-18,other',
        'loudnorm=',
        'foo=1',
      ]) {
        expect(tvAudioError(invalid), isNotNull, reason: invalid);
      }
    },
  );
  test('position ticks write a bounded payload and stale records cannot override a new order', () async {
    final queue = TvPlaylist(
      'UP',
      List.generate(10000, (i) => TvQueueEntry('v$i', 'video $i')),
    );
    final db = <String, Object>{};
    final writes = <Map<String, Object>>[];
    final save = TvQueueCheckpoints('tv.queue.1');
    Future<void> store(TvPlaylist list, int i, int ms) => save.save(
      TvQueueSnapshot(list, i, i + 12, ms),
      rememberSearch: true,
      previous: db[save.key],
      write: (v) async {
        writes.add(v);
        db.addAll(v);
      },
    );
    TvQueueSnapshot restore([Object? position]) => TvQueueSnapshot.restore(
      db[save.key],
      position: position ?? db[save.positionKey],
    )!;
    await store(queue, 0, 500);
    expect(writes.single.keys, containsAll([save.key, save.positionKey]));
    await store(queue, 0, 500);
    expect(writes, hasLength(1));
    await store(queue, 9012, 30000);
    expect(writes.last.keys, [save.positionKey]);
    expect(writes.last.toString().length, lessThan(200));
    final position = db[save.positionKey] as Map;
    final restored = restore();
    expect(restored.index, 9012);
    expect(restored.cid, 9024);
    expect(restored.progress, 30000);
    for (final bad in [
      {'bvid': 'wrong'},
      {'index': 10000},
      {'progress': -3},
      {'cid': 0},
      {'version': -1},
    ]) {
      expect(restore({...position, ...bad}).index, 0);
    }
    await store(await queue.flipped(), 12, 11000);
    expect(writes.last.containsKey(save.key), isTrue);
    expect(restore(position).progress, 11000);
    expect(restore().queue.reverse, isTrue);
    expect(restore().queue.entries[12].bvid, 'v9987');
  });
  test('queue retries failed saves and records cursor advances even for empty pages', () async {
    final db = <String, Object>{};
    final save = TvQueueCheckpoints('tv.queue.1');
    const source = TvQueueSource(TvQueueKind.search, 1, word: 'test', pages: 5);
    final q = TvPlaylist(
      '搜索',
      [const TvQueueEntry('a', 'A')],
      source: source,
      next: 2,
      load: (cursor, _) async => (entries: <TvQueueEntry>[], next: null),
    );
    final value = TvQueueSnapshot(q, 0, 2, 3000);
    Future<void> put({bool fail = false, bool remember = true}) => save.save(
      value,
      rememberSearch: remember,
      previous: db[save.key],
      write: (v) async {
        if (fail) throw StateError('failure');
        db.addAll(v);
      },
    );
    await expectLater(put(fail: true), throwsStateError);
    await put();
    expect((db[save.key] as Map)['next'], 2);
    await q.fetchMore();
    await put();
    expect((db[save.key] as Map).containsKey('next'), isFalse);
    await put(remember: false);
    expect((db[save.key] as Map).containsKey('source'), isFalse);
    db.clear();
    await put(remember: false);
    expect(db.containsKey(save.key), isTrue);
  });

  test(
    'only live and successful history writes request a refreshed history page',
    () async {
      final writes = TvHistoryWrites();
      final owners = <int>[];
      final sub = writes.changes.listen((change) => owners.add(change.uid));
      Future<void> save(int uid, bool allowed) => writes.enqueue(
        uid: uid,
        cid: 5,
        allowed: () => allowed,
        report: () async {
          if (uid == 3) throw StateError('offline');
        },
      );
      await save(1, true);
      await save(2, false);
      await save(3, true);
      await Future<void>.delayed(Duration.zero);
      expect(owners, [1]);
      await sub.cancel();
    },
  );
  test('queue snapshot restores current part, position and play order', () {
    final queue = TvPlaylist('投稿', const [
      TvQueueEntry('BV1', 'one'),
      TvQueueEntry('BV2', 'two', cid: 2),
    ]);
    final snapshot = TvQueueSnapshot(queue, 1, 3, 9200);
    final result = TvQueueSnapshot.restore(snapshot.record)!;
    expect(result.record, snapshot.record);
    expect(TvQueueSnapshot.restore({...snapshot.record, 'index': 2}), isNull);
    expect(TvQueueSnapshot.restore({...snapshot.record, 'items': []}), isNull);
  });

  test('seeking shares active and successful thumbnail requests and cools down failed parts', () async {
    var clock = DateTime(2026);
    final requests = TvShotRequest<int>(now: () => clock);
    var count = 0;
    const a = ('A', 1);
    final first = Completer<int?>();
    Future<int?> missing() {
      ++count;
      return first.future;
    }

    final one = requests.get(a, missing);
    for (var i = 0; i < 50; ++i) {
      expect(requests.get(a, missing), same(one));
    }
    first.completeError(StateError('missing preview'));
    expect(await one, isNull);
    clock = clock.add(const Duration(seconds: 29));
    expect(await requests.get(a, missing), isNull);
    expect(count, 1);
    clock = clock.add(const Duration(seconds: 1));
    expect(await requests.get(a, () async => 11), 11);
    clock = clock.add(const Duration(days: 2));
    expect(await requests.get(a, missing), 11);
    expect(await requests.get(('A', 2), () async => null), isNull);
    expect(await requests.get(('A', 2), () async => 22), isNull);
    expect(await requests.get(('B', 2), () async => 33), 33);
    expect(count, 1);
  });

  test(
    'stale failed thumbnails cannot expire a new request for the original part',
    () async {
      var clock = DateTime(2026);
      final requests = TvShotRequest<int>(now: () => clock);
      final first = Completer<int?>();
      const a = ('A', 1);
      final stale = requests.get(a, () => first.future);
      expect(await requests.get(('A', 2), () async => null), isNull);
      expect(await requests.get(a, () async => 42), 42);
      first.complete(null);
      await stale;
      clock = clock.add(const Duration(minutes: 1));
      expect(await requests.get(a, () async => 99), 42);
    },
  );

  test(
    'contact sheet decode stays bounded in portrait, HDR and very long videos',
    () {
      for (final (x, y, ratio) in [
        (10, 10, 16 / 9),
        (8, 20, .5),
        (1, 100, 2.5),
        (110, 4, 1.0),
        (10, 10, double.nan),
      ]) {
        final result = tvShotDecodeSize(columns: x, rows: y, aspect: ratio);
        expect(result.width, inInclusiveRange(1, 1600));
        expect(result.height, inInclusiveRange(1, 1600));
        expect(result.width * result.height, lessThan(1502000));
      }
    },
  );

  testWidgets(
    'fast scrubbing reserves a stable frame and skips sheets until settled or released',
    (tester) async {
      final requested = <int>[];
      Future<void> preview(int page, bool fast) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: TvShotWindow(
                sheet: page,
                width: 165,
                height: 110,
                fast: fast,
                forward: true,
                frame: (_) {
                  requested.add(page);
                  return Text('sheet $page');
                },
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byType(TvShotWindow)), const Size(165, 110));
      }

      await preview(0, false);
      expect(requested, [0]);
      for (final page in [1, 2, 3, 4]) {
        await preview(page, true);
        await tester.pump(const Duration(milliseconds: 250));
        expect(requested, [0]);
      }
      await tester.pump(const Duration(milliseconds: 80));
      expect(requested, [0, 4]);
      await preview(5, true);
      await preview(6, true);
      await preview(6, false);
      expect(requested, [0, 4, 6]);
      await tester.pump(const Duration(seconds: 2));
      expect(requested, [0, 4, 6]);
      await preview(7, true);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(requested, [0, 4, 6]);
    },
  );
  testWidgets('keeps only three sheets and preserves unrelated artwork', (
    tester,
  ) async {
    final keys = List.generate(
      5,
      (i) => NetworkImage('https://example.invalid/$i'),
    );
    final pending = Completer<ImageInfo>();
    final cache = PaintingBinding.instance.imageCache;
    for (final key in keys) {
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(pending.future),
      );
    }
    final window = TvShotSheets();
    for (final i in [0, 1, 2, 0, 3]) {
      expect(window.track(keys[i]), keys[i]);
    }
    await tester.pump();
    expect(keys.map(cache.containsKey), [true, false, true, true, true]);
    window.clear();
    await tester.pump();
    expect(keys.map(cache.containsKey), [false, false, false, false, true]);
    cache.evict(keys.last);
  });

  testWidgets('rapid changes within a new sheet wait for the final target', (
    tester,
  ) async {
    var requests = 0;
    Future<void> move(int next, bool fast) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: TvShotWindow(
              sheet: 1,
              width: 94,
              height: 82,
              fast: fast,
              forward: false,
              position: next,
              distance: '−01:23:45',
              frame: (_) {
                requests++;
                return const Text('Frame');
              },
            ),
          ),
        ),
      );
    }

    for (final tick in [1, 2, 3, 4, 5]) {
      await move(tick, true);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('−01:23:45'), findsOneWidget);
      expect(requests, 0);
    }
    await move(5, false);
    expect(requests, 1);
    expect(find.text('Frame'), findsOneWidget);
  });

  testWidgets(
    'cached sheets display immediately, even if a stale cache lookup completes late',
    (tester) async {
      final first = Completer<bool>();
      Future<void> preview(int sheet, Future<bool> Function() cached) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: TvShotWindow(
                sheet: sheet,
                width: 165,
                height: 110,
                fast: true,
                forward: false,
                isCached: cached,
                frame: (_) => Text('sheet $sheet'),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await preview(1, () => first.future);
      await preview(2, () async => false);
      first.complete(true);
      await tester.pump();
      expect(find.textContaining('sheet'), findsNothing);
      await preview(3, () async => true);
      expect(find.text('sheet 3'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('seek lookup uses the prior frame, correct row stride and sheet', () {
    TvShotTile? tile(int t) => tvShotTile(
      timestamps: const [0, 0, 5, 10, 15, 20, 25, 30, 35],
      columns: 3,
      rows: 2,
      sheets: 2,
      second: t,
    );
    expect(tile(-1), (sheet: 0, x: 0, y: 0));
    expect(tile(14), (sheet: 0, x: 2, y: 0));
    expect(tile(15), (sheet: 0, x: 0, y: 1));
    expect(tile(29), (sheet: 0, x: 2, y: 1));
    expect(tile(30), (sheet: 1, x: 0, y: 0));
    expect(tile(800), (sheet: 1, x: 1, y: 0));
    expect(
      tvShotTile(
        timestamps: const [],
        columns: 2,
        rows: 2,
        sheets: 2,
        second: 1,
      ),
      isNull,
    );
    expect(
      tvShotTile(
        timestamps: const [0, 1],
        columns: 0,
        rows: 1,
        sheets: 1,
        second: 2,
      ),
      isNull,
    );
    expect(
      tvShotTile(
        timestamps: const [0, 0, 1, 2, 3],
        columns: 2,
        rows: 1,
        sheets: 1,
        second: 10,
      ),
      (sheet: 0, x: 1, y: 0),
    );
  });

  test('seek preview stays in the safe area', () {
    expect(tvPreviewLeft(900, 200, 0, 30), 0);
    expect(tvPreviewLeft(900, 200, 15, 30), 350);
    expect(tvPreviewLeft(900, 200, 30, 30), 700);
    expect(tvPreviewLeft(900, 200, 40, 30), 700);
    expect(tvPreviewLeft(900, 200, 10, 0), 0);
    expect(tvPreviewLeft(90, 180, 5, 10), 0);
  });

  const a = TvQueueEntry('a', 'A'),
      b = TvQueueEntry('b', 'B'),
      c = TvQueueEntry('c', 'C');
  test('restored remote queues retain ordering, a page cursor and per-entry progress', () async {
    const source = TvQueueSource(TvQueueKind.uploads, 123, hot: true);
    const now = TvQueueEntry('b', 'B', cid: 123, progress: 6000);
    final list = TvPlaylist(
      'UP投稿',
      [now],
      reverse: true,
      source: source,
      next: 42,
    );
    final record = TvQueueSnapshot(list, 0, 123, 7890).record;
    final restored = TvQueueSnapshot.restore(
      record,
      resolve: (s) {
        expect(s.id, 123);
        expect(s.kind, TvQueueKind.uploads);
        expect(s.hot, isTrue);
        return (cursor, reverse) async {
          expect(cursor, 42);
          expect(reverse, isTrue);
          return (entries: [now, c], next: null);
        };
      },
    )!;
    expect(restored.record, record);
    expect(restored.queue.entries.single.progress, 6000);
    expect(await restored.queue.adjacent('b', forward: true), c);
    final reversed = await restored.queue.flipped();
    expect(reversed.entries.first, c);
    expect(reversed.reverse, isFalse);
  });

  test(
    'search opt-out drops the query and old local snapshots remain playable',
    () {
      const source = TvQueueSource(
        TvQueueKind.search,
        123,
        word: 'private words',
        pages: 10,
        web: true,
      );
      final list = TvPlaylist('空间搜索', [a, b], source: source, next: 2);
      final snapshot = TvQueueSnapshot(list, 1, 20, 0);
      final safe = snapshot.toRecord(rememberSearch: false);
      expect(safe.toString(), isNot(contains('private words')));
      expect(safe.containsKey('next'), isFalse);
      final record = snapshot.record;
      expect(TvQueueSource.restore(record['source'])!.pages, 10);
      expect(TvQueueSource.restore(record['source'])!.web, isTrue);
      for (final source in [
        null,
        {'kind': 'unknown', 'id': 2},
        {'kind': 'uploads', 'id': 0},
        {'kind': 'search', 'id': 1, 'pages': 1, 'word': false},
      ]) {
        final parsed = TvQueueSnapshot.restore({
          ...record,
          'source': source,
        }, resolve: (_) => throw StateError('unexpected'));
        expect(parsed!.queue.hasMore, isFalse);
        expect(parsed.queue.indexOf('b'), 1);
      }
      expect(
        TvQueueSnapshot.restore({...safe}..remove('reverse'))!.queue.reverse,
        isFalse,
      );
    },
  );

  test(
    'empty pages are bounded and manual retry resumes after the last cursor',
    () async {
      var calls = 0;
      final queue = TvPlaylist(
        '收藏',
        [a],
        next: 1,
        load: (cursor, _) async {
          calls++;
          return (
            entries: cursor == 5 ? [b] : <TvQueueEntry>[],
            next: cursor! + 1,
          );
        },
      );
      await expectLater(
        queue.adjacent('a', forward: true, loop: true),
        throwsA(isA<TvQueuePageLimit>()),
      );
      expect(calls, 4);
      expect(queue.hasMore, isTrue);
      expect(await queue.adjacent('a', forward: true), b);
      expect(calls, 5);
    },
  );

  test('a cursor cycle across successful pages terminates', () async {
    final queue = TvPlaylist(
      '收藏',
      [a],
      next: 1,
      load: (cursor, _) async {
        return cursor == 1 ? (entries: [b], next: 2) : (entries: [c], next: 1);
      },
    );
    await queue.fetchMore();
    await queue.fetchMore();
    expect(queue.entries, [a, b, c]);
    expect(queue.hasMore, isFalse);
  });

  test('next and previous honor part boundaries before changing videos', () {
    expect(tvPartTarget(0, 3, forward: true), 1);
    expect(tvPartTarget(2, 3, forward: false), 1);
    expect(tvPartTarget(2, 3, forward: true), isNull);
    expect(tvPartTarget(0, 3, forward: false), isNull);
    expect(tvPartTarget(-1, 2, forward: true), isNull);
  });

  test('single-session ordering, current selection and looping', () async {
    final q = TvPlaylist('榜单', [a, b, b, c]);
    expect(q.entries, [a, b, c]);
    expect(await q.adjacent('b', forward: true), c);
    expect(await q.adjacent('c', forward: true), isNull);
    expect(await q.adjacent('c', forward: true, loop: true), a);
    expect(await q.adjacent('a', forward: false, loop: true), c);
    expect(await q.adjacent('detached', forward: true), isNull);
    final r = await q.flipped();
    expect(r.entries, [c, b, a]);
    expect(r.reverse, isTrue);
    expect(q.entries, [a, b, c]);
    expect((await r.flipped()).entries, [a, b, c]);
  });

  test(
    'pagination shares the in-flight request and drops overlapping entries',
    () async {
      final request = Completer<TvQueuePage>();
      var calls = 0;
      final q = TvPlaylist(
        '稍后再看',
        [a, b],
        next: 2,
        load: (cursor, reverse) {
          expect(cursor, 2);
          expect(reverse, isFalse);
          calls++;
          return request.future;
        },
      );
      final futures = [
        q.adjacent('b', forward: true),
        q.adjacent('b', forward: true),
      ];
      request.complete((entries: [b, c], next: null));
      expect(await Future.wait(futures), [c, c]);
      expect(calls, 1);
      expect(q.entries, [a, b, c]);
      expect(q.hasMore, isFalse);
    },
  );

  test('skips empty pages and stops when server repeats a cursor', () async {
    final q = TvPlaylist(
      '收藏',
      [a],
      next: 1,
      load: (cursor, _) async =>
          (entries: cursor == 1 ? <TvQueueEntry>[] : [a, b], next: 2),
    );
    expect(await q.adjacent('a', forward: true), b);
    expect(q.hasMore, isFalse);
    expect(await q.adjacent('b', forward: true), isNull);
  });

  test('failed fetch leaves the existing order available for retry', () async {
    var broken = true;
    final q = TvPlaylist(
      '收藏',
      [a],
      next: 1,
      load: (cursor, reverse) async {
        if (broken) throw StateError('offline');
        return reverse
            ? (entries: [c, b], next: 3)
            : (entries: [b, c], next: null);
      },
    );
    await expectLater(q.fetchMore(), throwsStateError);
    await expectLater(q.flipped(), throwsStateError);
    expect(q.entries, [a]);
    expect(q.hasMore, isTrue);
    broken = false;
    expect(await q.adjacent('a', forward: true), b);
    final r = await q.flipped();
    expect(r.entries, [c, b]);
    expect(r.reverse, isTrue);
    expect(q.entries, [a, b, c]);
  });

  const groups = [
    TvEpisodeGroup(
      title: '分P',
      current: 1,
      rows: [
        (title: '上集', cover: null),
        (title: '下集', cover: null),
      ],
    ),
    TvEpisodeGroup(
      title: '合集 · 第一季',
      current: 0,
      reversed: true,
      more: true,
      rows: [
        (title: '第三集', cover: null),
        (title: '第二集', cover: null),
      ],
    ),
  ];
  Future<TvEpisodeResult?> open(
    WidgetTester tester,
    List<LogicalKeyboardKey> keys,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 576));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: SizedBox(key: key)));
    final result = showDialog<TvEpisodeResult>(
      context: key.currentContext!,
      builder: (_) => const TvEpisodePanel(groups),
    );
    await tester.pumpAndSettle();
    expect(find.text('切换到倒序'), findsOneWidget);
    expect(find.textContaining('·  正序'), findsOneWidget);
    for (final k in keys) {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    return result;
  }

  const right = LogicalKeyboardKey.arrowRight,
      left = LogicalKeyboardKey.arrowLeft,
      up = LogicalKeyboardKey.arrowUp,
      down = LogicalKeyboardKey.arrowDown,
      ok = LogicalKeyboardKey.enter;
  testWidgets(
    'single playlists page, retain order focus and jump by groups without starting playback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 576));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final root = GlobalKey();
      final section = TvEpisodeGroup(
        title: 'UP 投稿',
        current: 3,
        more: true,
        rows: List.generate(51, (i) => (title: '投稿 $i', cover: null)),
      );
      await tester.pumpWidget(MaterialApp(home: SizedBox(key: root)));
      final result = showDialog<TvEpisodeResult>(
        context: root.currentContext!,
        builder: (_) => TvEpisodePanel([section]),
      );
      await tester.pumpAndSettle();
      Future<void> push(LogicalKeyboardKey k) async {
        await tester.sendKeyEvent(k);
        await tester.pumpAndSettle();
      }

      expect(find.text('4 / 51 集 +'), findsOneWidget);
      await push(right);
      expect(find.text('4 / 51 集 +'), findsNothing);
      await push(LogicalKeyboardKey.contextMenu);
      await push(LogicalKeyboardKey.contextMenu);
      await push(left);
      expect(find.text('4 / 51 集 +'), findsOneWidget);
      await tester.sendKeyDownEvent(ok);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.sendKeyUpEvent(ok);
      await tester.pumpAndSettle();
      expect(find.text('定位集数'), findsOneWidget);
      await push(down);
      await push(down);
      await push(ok);
      expect(find.text('21 / 51 集 +'), findsOneWidget);
      await push(ok);
      expect(await result, (group: 0, index: 20, action: TvEpisodeAction.play));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'local order changes keep the episode and dialog, showing the actual title',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 576));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final root = GlobalKey();
      final episodes = List<TvEpisodeRow>.generate(
        13,
        (i) => (title: '第${i + 1}话 剧名', cover: null),
      );
      var reversed = false, closed = false;
      TvEpisodeGroup build() => TvEpisodeGroup(
        title: '选集',
        current: reversed ? 11 : 1,
        reversed: reversed,
        rows: reversed ? episodes.reversed.toList() : episodes,
      );
      await tester.pumpWidget(MaterialApp(home: SizedBox(key: root)));
      final result =
          showDialog<TvEpisodeResult>(
            context: root.currentContext!,
            builder: (_) => TvEpisodePanel(
              [build()],
              reorder: (section) {
                expect(section, 0);
                reversed = !reversed;
                return build();
              },
            ),
          ).whenComplete(() {
            closed = true;
          });
      await tester.pumpAndSettle();
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      for (final expected in [true, false, true]) {
        await press(LogicalKeyboardKey.contextMenu);
        await press(ok);
        expect(reversed, expected);
        expect(closed, isFalse);
        expect(find.text('正在播放  第2话 剧名'), findsOneWidget);
        expect(find.text(expected ? '12 / 13 集' : '2 / 13 集'), findsOneWidget);
        expect(find.text('第2话 剧名').hitTestable(), findsOneWidget);
      }
      await press(up);
      await press(ok);
      expect(await result, (group: 0, index: 10, action: TvEpisodeAction.play));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('groups retain focus and open the highlighted episode', (
    tester,
  ) async {
    expect(await open(tester, [right, down, left, right, ok]), (
      group: 1,
      index: 1,
      action: TvEpisodeAction.play,
    ));
  });
  testWidgets('order action can be reached with arrows only', (tester) async {
    expect(await open(tester, [up, up, ok]), (
      group: 0,
      index: -1,
      action: TvEpisodeAction.reverse,
    ));
  });
  testWidgets('menu focuses order and previous group has its own action', (
    tester,
  ) async {
    expect(await open(tester, [right, LogicalKeyboardKey.contextMenu, ok]), (
      group: 1,
      index: -1,
      action: TvEpisodeAction.reverse,
    ));
  });
  testWidgets('load and cancel are separate from playback', (tester) async {
    expect(await open(tester, [right, down, down, ok]), (
      group: 1,
      index: 2,
      action: TvEpisodeAction.load,
    ));
    expect(await open(tester, [right, LogicalKeyboardKey.escape]), isNull);
  });
}

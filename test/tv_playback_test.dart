import 'dart:async';

import 'package:PiliPlus/pages/tv/episode_panel.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
    expect(find.text('倒序播放'), findsOneWidget);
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

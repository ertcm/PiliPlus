import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/page_observer.dart';
import 'package:PiliPlus/pages/tv/timeline.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _PlaybackProbe with RouteAware {
  int suspends = 0, restores = 0;
  @override
  void didPushNext() {
    suspends++;
  }

  @override
  void didPopNext() {
    restores++;
  }
}

void main() {
  test('every upstream progress mode respects fullscreen TV playback', () {
    expect(
      {
        for (final mode in BtmProgressBehavior.values)
          mode.label: mode.visibleOnTv,
      },
      {'始终展示': true, '始终隐藏': false, '仅全屏时展示': true, '仅全屏时隐藏': false},
    );
  });

  testWidgets('remote chooses the original progress setting and can cancel', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 576));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: SizedBox(key: key)));
    Future<int?> show() => chooseTv(key.currentContext!, '底部进度条展示', [
      for (final mode in BtmProgressBehavior.values) mode.label,
    ], initial: BtmProgressBehavior.alwaysHide.index);
    final picked = show();
    await tester.pumpAndSettle();
    expect(find.text('底部进度条展示'), findsOneWidget);
    for (final mode in BtmProgressBehavior.values) {
      expect(find.text(mode.label), findsOneWidget);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(await picked, BtmProgressBehavior.onlyShowFullScreen.index);
    final cancelled = show();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(await cancelled, isNull);
  });

  test('video suspends across a shelf and nested player, ignoring dialogs', () {
    final observer = TvPageObserver();
    final probe = _PlaybackProbe();
    PageRoute<void> page() =>
        MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final player = page(), shelf = page(), nested = page();
    final dialog = RawDialogRoute<void>(
      pageBuilder: (_, _, _) => const SizedBox(),
    );
    observer
      ..didPush(player, null)
      ..subscribe(probe, player)
      ..didPush(dialog, player);
    expect(probe.suspends, 0);
    observer
      ..didPush(shelf, dialog)
      ..didPush(nested, shelf);
    expect(probe.suspends, 1);
    observer.didPop(nested, shelf);
    expect(probe.restores, 0);
    observer
      ..didPop(shelf, dialog)
      ..didPop(dialog, player);
    expect(probe.restores, 1);
    observer.unsubscribe(probe);
  });
  test('heat map ignores missing, silent and invalid samples', () {
    expect(tvPeaks(null), isEmpty);
    expect(tvPeaks([]), isEmpty);
    expect(tvPeaks([0, 0, double.infinity, -1, double.nan]), isEmpty);
    expect(tvPeaks([0, 2, double.nan, 4]), [0, .5, 0, 1]);
  });

  test('downsampling retains isolated peaks and both timeline edges', () {
    final data = List.filled(6000, 0.0)
      ..first = 2
      ..[2345] = 4
      ..last = 1;
    expect(tvPeaks(data, limit: 4), [.5, 1, 0, .25]);
  });

  testWidgets(
    'progress survives an empty chart, clipping, and episode changes',
    (tester) async {
      Future<void> render({
        bool compact = false,
        List<double>? trend,
        int total = 120,
        double width = 600,
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: width,
                child: TvTimeline(
                  total: total,
                  position: 240,
                  buffered: -2,
                  accent: Colors.blue,
                  compact: compact,
                  trend: trend,
                  marks: const [
                    (start: 1.0, end: 1.0, color: Colors.orange),
                    (start: -1.0, end: 1.2, color: Colors.pink),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      double height() => tester.getSize(find.byType(TvTimeline)).height;
      await render();
      expect(height(), 12);
      await render(trend: [1, 3, 2]);
      expect(height(), 50);
      await render(compact: true, trend: [1, 3, 2]);
      expect(height(), 18);
      await render(compact: true, trend: [0, 0]);
      expect(height(), 3);
      await render(compact: true, width: 2);
      await render(width: 1);
      await render(total: 0);
      expect(height(), 0);
    },
  );

  testWidgets(
    'two-pane browser pages with the remote and preserves selection after reading',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1092, 504));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final results = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '投稿',
            load: (page) async => ShelfBatch([
              for (int i = 0; i < 10; i++)
                ShelfEntry(
                  '视频 $i',
                  info: '作者',
                  body: '简介 $i',
                  open: (ctx) async {
                    results.add(i);
                    await readOnTv(ctx, '详情', '正文 $i');
                  },
                ),
            ], summary: '用户资料'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> key(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await key(LogicalKeyboardKey.arrowRight);
      await key(LogicalKeyboardKey.select);
      expect(results.single, greaterThan(1));
      expect(find.text('正文 ${results.first}'), findsOneWidget);
      await key(LogicalKeyboardKey.escape);
      await key(LogicalKeyboardKey.select);
      expect(results, [results.first, results.first]);
      await key(LogicalKeyboardKey.escape);
      await key(LogicalKeyboardKey.arrowLeft);
      await key(LogicalKeyboardKey.arrowUp);
      await key(LogicalKeyboardKey.select);
      expect(find.text('刷新列表'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty list can recover with OK without a pointer', (
    tester,
  ) async {
    int calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: TvShelf(
          title: '缓存',
          load: (_) async {
            if (++calls == 1) throw StateError('temporary');
            return const ShelfBatch([ShelfEntry('已恢复')]);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('已恢复'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

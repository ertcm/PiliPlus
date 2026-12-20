import 'dart:async';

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
  test('removing a background page must not wake a covered player', () {
    final observer = TvPageObserver();
    final probe = _PlaybackProbe();
    PageRoute<void> page() =>
        MaterialPageRoute<void>(builder: (_) => const SizedBox());
    final player = page(), shelf = page(), nested = page();
    observer
      ..didPush(player, null)
      ..subscribe(probe, player)
      ..didPush(shelf, player)
      ..didPush(nested, shelf)
      ..didRemove(shelf, player);
    expect(probe.suspends, 1);
    expect(probe.restores, 0);
    observer.didRemove(nested, player);
    expect(probe.restores, 1);
    observer.unsubscribe(probe);
  });

  test('markers clip at both ends without creating phantom markers', () {
    expect(tvMarkBounds(-.5, -.01, 100), isNull);
    expect(tvMarkBounds(1.01, 2, 100), isNull);
    expect(tvMarkBounds(double.nan, 1, 100), isNull);
    expect(tvMarkBounds(.5, .4, 100), isNull);
    expect(tvMarkBounds(.3, .4, 0), isNull);
    expect(tvMarkBounds(-.5, .25, 100), (left: 0.0, length: 25.0));
    expect(tvMarkBounds(.75, 1.25, 100), (left: 75.0, length: 25.0));
    expect(tvMarkBounds(1, 1, 100), (left: 96.0, length: 4.0));
    expect(tvMarkBounds(.5, .5, 1), (left: 0.0, length: 1.0));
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

  testWidgets(
    'the last offline episode remains focused after returning to a reordered list',
    (tester) async {
      final controller = TvShelfController();
      final ids = List.generate(40, (i) => i);
      final opens = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '离线缓存',
            controller: controller,
            refresh: const Duration(seconds: 1),
            pollWhile: () => false,
            load: (_) async => ShelfBatch([
              for (final id in ids)
                ShelfEntry(
                  '缓存 #$id',
                  id: id,
                  body: '信息 #$id',
                  open: (_) async {
                    opens.add(id);
                    if (id == 0) {
                      ids.remove(4);
                      controller.focus(36);
                    }
                  },
                ),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('信息 #36'), findsOneWidget);
      controller.focus(4);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(opens, [0, 36]);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.focus(10);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an idle cache library only polls for the active transfer and its last update',
    (tester) async {
      bool working = false;
      int reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '离线缓存',
            refresh: const Duration(seconds: 1),
            pollWhile: () => working,
            load: (_) async {
              reads++;
              return ShelfBatch([
                ShelfEntry(
                  working ? '下载中' : '未下载',
                  id: 1,
                  open: (_) async {
                    working = true;
                  },
                ),
              ]);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 15));
      expect(reads, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(reads, 2);
      await tester.pump(const Duration(seconds: 1));
      expect(reads, 3);
      working = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(reads, 4);
      await tester.pump(const Duration(seconds: 30));
      expect(reads, 4);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'refresh follows a completed download, including the selected action and scroll',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1920, 810));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final originalFont = TvLook.font, originalScale = TvLook.scale;
      TvLook.font = 1.15;
      TvLook.scale = 1.1;
      addTearDown(() {
        TvLook.font = originalFont;
        TvLook.scale = originalScale;
      });
      int? opened;
      final ids = List.generate(15, (i) => i);
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '离线缓存',
            refresh: const Duration(seconds: 1),
            load: (_) async => ShelfBatch([
              for (final id in ids)
                ShelfEntry(
                  '缓存 #$id',
                  id: id,
                  info: '已完成   1080P',
                  body: '信息 #$id',
                  image: '',
                  open: (_) async {
                    opened = id;
                  },
                ),
            ], summary: '本地缓存'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      ids.add(ids.removeAt(1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('15 / 15'), findsOneWidget);
      expect(find.text('缓存 #1'), findsNWidgets(2));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(opened, 1);
      ids.removeLast();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('14 / 14'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(opened, 14);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Menu defaults to list tools while a held OK targets the focused row',
    (tester) async {
      final results = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '评分点评',
            tools: {
              '切换短评 / 长评': (_) async {
                results.add('tools');
              },
            },
            load: (_) async => ShelfBatch([
              ShelfEntry(
                '短评',
                actions: {
                  '查看主页': (_) async {
                    results.add('item');
                  },
                },
              ),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      const ok = LogicalKeyboardKey.select;
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text('查看主页'), findsOneWidget);
      await tester.sendKeyEvent(ok);
      await tester.pumpAndSettle();
      expect(results, ['tools']);
      await tester.sendKeyDownEvent(ok);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.sendKeyUpEvent(ok);
      await tester.pumpAndSettle();
      expect(find.text('切换短评 / 长评'), findsOneWidget);
      await tester.sendKeyEvent(ok);
      await tester.pumpAndSettle();
      expect(results, ['tools', 'item']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'first-page failure never looks like an empty library and retry retains the menu',
    (tester) async {
      int calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '图文',
            empty: '暂无图文',
            load: (page) async {
              expect(page, 1);
              if (++calls == 1) throw StateError('图文加载失败（-400）');
              if (calls == 2) throw StateError('用户 token=hidden');
              return const ShelfBatch([]);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('图文加载失败（-400）'), findsOneWidget);
      expect(find.text('暂无图文'), findsNothing);
      expect(find.text('按确认重试'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.textContaining('hidden'), findsNothing);
      expect(find.text('暂时无法加载'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('暂无图文'), findsWidgets);
      expect(find.text('按确认重试'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reload while waiting discards the superseded response and coalesces requests',
    (tester) async {
      final signal = ValueNotifier(0);
      addTearDown(signal.dispose);
      final old = Completer<ShelfBatch>();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '评分点评',
            reload: signal,
            load: (page) async {
              expect(page, 1);
              if (++calls == 1) return old.future;
              if (calls == 3) throw StateError('intermittent');
              return const ShelfBatch([ShelfEntry('新列表')]);
            },
          ),
        ),
      );
      signal.value++;
      signal.value++;
      old.complete(const ShelfBatch([ShelfEntry('旧列表')]));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('旧列表'), findsNothing);
      expect(find.text('新列表'), findsWidgets);
      signal.value++;
      await tester.pumpAndSettle();
      expect(find.text('新列表'), findsWidgets);
      expect(find.textContaining('保留原列表'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(calls, 4, reason: 'a failed sort change must retry page 1');
      expect(find.textContaining('保留原列表'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shelf paging skips duplicate and filtered rows, and edits retain focus by ID',
    (tester) async {
      final controller = TvShelfController();
      final pages = <int>[];
      final records = [
        const ShelfBatch([
          ShelfEntry('私信 A', id: 1),
          ShelfEntry('私信 B', id: 2),
          ShelfEntry('私信 B', id: 2),
        ], more: true),
        const ShelfBatch([ShelfEntry('旧消息 B', id: 2)], more: true),
        const ShelfBatch([], more: true),
        const ShelfBatch([ShelfEntry('私信 C', id: 3)]),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '消息',
            controller: controller,
            load: (page) async {
              pages.add(page);
              return records[page - 1];
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 2 +'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(pages, [1, 2, 3, 4]);
      expect(find.text('2 / 3'), findsOneWidget);
      controller.replace(2, const ShelfEntry('已撤回', id: 2), top: true);
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('已撤回'), findsWidgets);
      expect(find.text('私信 B'), findsNothing);
      controller.remove(2);
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('已撤回'), findsNothing);
      records.first = const ShelfBatch([
        ShelfEntry('新消息', id: 4),
        ShelfEntry('私信 A', id: 1),
      ]);
      await controller.refresh(first: true);
      await tester.pumpAndSettle();
      expect(find.text('新消息'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
      await controller.refresh();
      controller.remove(1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a numbered list refills the row shifted from the next page by a removal',
    (tester) async {
      final controller = TvShelfController();
      final pages = <int>[];
      final ids = [1, 2, 3, 4, 5, 6];
      await tester.pumpWidget(
        MaterialApp(
          home: TvShelf(
            title: '我的关注',
            controller: controller,
            load: (page) async {
              pages.add(page);
              return ShelfBatch([
                for (final uid in ids.skip((page - 1) * 3).take(3))
                  ShelfEntry('用户 $uid', id: uid),
              ], more: page * 3 < ids.length);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      ids.remove(2);
      controller.remove(2, numbered: true, summary: '共 5 人');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(pages, [1, 1]);
      expect(find.text('2 / 3 +'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(pages, [1, 1, 2]);
      expect(find.text('3 / 5'), findsOneWidget);
      expect(find.text('用户 4'), findsNWidgets(2));
      expect(find.text('用户 2'), findsNothing);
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

import 'dart:async';

import 'package:PiliPlus/models/common/search/video_search_type.dart';
import 'package:PiliPlus/pages/tv/article_content.dart';
import 'package:PiliPlus/pages/tv/search_filters.dart';
import 'package:PiliPlus/pages/tv/search_board.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:PiliPlus/pages/tv/series_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('layout transfer allows only typed TV preferences', () {
    final data = tvLayoutData({
      'tv.key.3': -1,
      'tv.key.1': 8,
      'tv.scale': 1,
      'tv.font': 5,
      'tv.custom': true,
      'tv.navigation': [9, 9, 2],
      'tv.tabs.live': [-1],
      'proxy': 'ignore',
      'tvSearchHistory': ['private'],
      'tv.drafts.0.BV1': [],
    });
    expect(data, {
      'tv.key.1': 8,
      'tv.scale': 1.0,
      'tv.custom': true,
      'tv.navigation': [9, 2],
    });
    expect(data['tv.scale'], isA<double>());
  });
  test('saved TV orders repair duplicates and missing mandatory channels', () {
    expect(tvVisibleOrder([2, 2, 0, 99, -1], 4, [1, 3]), [2, 0, 1, 3]);
    expect(tvVisibleOrder([], 3), [0, 1, 2]);
    expect(tvVisibleOrder('bad data', 2), [0, 1]);
  });
  test(
    'remote keyboard remembers column and row across history and hot list',
    () {
      final p = TvSearchPosition();
      expect(p.move(TvKey.left, 4, 30), isFalse);
      for (int i = 0; i < 6; i++) {
        p.move(TvKey.right, 4, 30);
      }
      expect((p.column, p.key), (1, 5));
      p
        ..move(TvKey.down, 4, 30)
        ..move(TvKey.right, 4, 30);
      expect(p.column, 2);
      p.move(TvKey.left, 4, 30);
      expect(p.cursor, 1);
      p.move(TvKey.left, 4, 30);
      expect(p.cursor, 5);
      p.move(TvKey.up, 4, 30);
      expect(p.key, -1);
      p.move(TvKey.up, 4, 30);
      expect(p.key, -3);
    },
  );
  test('keyboard skips empty suggestions and clamps shrinking results', () {
    final p = TvSearchPosition()
      ..key = 35
      ..move(TvKey.right, 0, 30);
    expect(p.column, 2);
    p
      ..move(TvKey.down, 0, 30)
      ..move(TvKey.left, 0, 30);
    expect(p.key, 35);
    p.move(TvKey.down, 0, 30);
    expect(p.key, 36);
    p.clamp(0, 0);
    expect(p.hot, 0);
  });
  testWidgets(
    'remote input has a complete keyboard, suggestions and hot ranking',
    (tester) async {
      final p = TvSearchPosition();
      final board = GlobalKey<TvSearchBoardState>();
      final found = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvBackdrop(
              child: TvStage(
                child: TvSearchBoard(
                  key: board,
                  position: p,
                  active: true,
                  search: found.add,
                  input: () {},
                  history: () => ['ABC'],
                  clear: (_) async {},
                  exit: () {},
                  suggest: (s) async => ['$s 视频'],
                  trending: () async => ['热门关键词'],
                  discover: () async => ['发现词'],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('热搜榜'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      board.currentState!.key(TvKey.ok);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(p.query, 'A');
      expect(find.text('A 视频'), findsOneWidget);
      board.currentState!.key(TvKey.play);
      expect(found, ['A']);
      p.key = -1;
      board.currentState!.key(TvKey.ok);
      await tester.pumpAndSettle();
      expect(p.query, '');
      expect(find.text('发现词'), findsOneWidget);
    },
  );

  test(
    'TV shortcuts, new sources and update dots survive a layout round trip',
    () {
      final config = {
        'tv.tabs.mine': [8, 7, 2],
        'tv.updates': false,
        'tv.holdCard': 3,
        'tv.custom': true,
        'tv.key.5': 15,
      };
      expect(tvLayoutData(tvLayoutData(config)), config);
      expect(tvVisibleOrder([8, 7, 2], 7), [2]);
    },
  );

  testWidgets(
    'page keys use the visible rows and a long press edits only non-history terms',
    (tester) async {
      final p = TvSearchPosition()..column = 2;
      final board = GlobalKey<TvSearchBoardState>();
      final edited = <String>[], results = <String>[], history = <String?>[];
      const term = '一条很长但不应该只能看到前半段的搜索建议';
      final previous = TvLook.font;
      TvLook.font = 1.15;
      addTearDown(() => TvLook.font = previous);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvStage(
              child: TvSearchBoard(
                key: board,
                position: p,
                active: true,
                search: results.add,
                edit: edited.add,
                input: () => fail('blank keyboard'),
                history: () => ['我的历史'],
                clear: (v) async {
                  history.add(v);
                },
                exit: () {},
                suggest: (_) async => [],
                discover: () async => [term],
                trending: () async => List.generate(31, (i) => '第$i条热搜 $term'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(ListView).last);
      final page =
          (tester
                      .widget<ListView>(find.byType(ListView).last)
                      .controller!
                      .position
                      .viewportDimension /
                  45)
              .floor();
      final state = board.currentState!..key(TvKey.next);
      await tester.pumpAndSettle();
      expect(p.hot, page);
      final visible = '第$page条热搜 $term';
      expect(find.text(visible), findsNWidgets(2));
      final row = tester.getRect(
        find.descendant(
          of: find.byType(ListView).last,
          matching: find.text(visible),
        ),
      );
      expect(row.top, greaterThanOrEqualTo(list.top));
      expect(row.bottom, lessThanOrEqualTo(list.bottom));
      state.hold();
      expect(edited, [visible]);
      expect(p.query, isEmpty);
      state
        ..key(TvKey.left)
        ..hold();
      expect(history, ['我的历史']);
      state
        ..key(TvKey.down)
        ..hold();
      expect(edited, [visible, term]);
      state
        ..key(TvKey.right)
        ..key(TvKey.previous);
      expect(p.hot, 0);
      state
        ..key(TvKey.next)
        ..key(TvKey.play);
      expect(results, [visible]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remounting search reuses pending and completed requests until refresh',
    (tester) async {
      final p = TvSearchPosition()..query = 'TV';
      final board = GlobalKey<TvSearchBoardState>();
      final pending = Completer<List<String>>();
      int hot = 0, discover = 0, suggestions = 0;
      Widget page() => MaterialApp(
        home: Scaffold(
          body: TvStage(
            child: TvSearchBoard(
              key: board,
              position: p,
              active: true,
              search: (_) {},
              input: () {},
              history: () => [],
              clear: (_) async {},
              exit: () {},
              suggest: (word) async => ['$word-${++suggestions}'],
              trending: () =>
                  ++hot == 1 ? pending.future : Future.value(['新热搜']),
              discover: () async => ['发现${++discover}'],
            ),
          ),
        ),
      );
      await tester.pumpWidget(page());
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(page());
      await tester.pump(const Duration(milliseconds: 300));
      pending.complete(['原热搜']);
      await tester.pumpAndSettle();
      expect((hot, discover, suggestions), (1, 1, 1));
      expect(find.text('原热搜'), findsWidgets);
      board.currentState!.refresh();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect((hot, discover, suggestions), (2, 2, 2));
      expect(find.text('新热搜'), findsWidgets);
    },
  );

  testWidgets(
    'a refreshed hot list keeps the focus visible without another key',
    (tester) async {
      final p = TvSearchPosition()
        ..column = 2
        ..hot = 16;
      final board = GlobalKey<TvSearchBoardState>();
      var size = 30;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvStage(
              child: TvSearchBoard(
                key: board,
                position: p,
                active: true,
                search: (_) {},
                input: () {},
                history: () => [],
                clear: (_) async {},
                exit: () {},
                suggest: (_) async => [],
                trending: () async => List.generate(size, (i) => '词$i'),
                discover: () async => [],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(p.hot, 16);
      size = 2;
      board.currentState!.refresh();
      await tester.pumpAndSettle();
      expect((p.column, p.hot), (2, 1));
    },
  );

  testWidgets(
    'late rankings and failed suggestions cannot move focus to an unrelated key',
    (tester) async {
      final hot = Completer<List<String>>();
      final p = TvSearchPosition()
        ..column = 2
        ..query = '热词'
        ..hot = 14;
      final board = GlobalKey<TvSearchBoardState>();
      final results = <String>[];
      Widget page() => MaterialApp(
        home: Scaffold(
          body: TvStage(
            child: TvSearchBoard(
              key: board,
              position: p,
              active: true,
              search: results.add,
              input: () {},
              history: () => [],
              clear: (_) async {},
              exit: () {},
              suggest: (s) async => throw StateError('unavailable'),
              trending: () => hot.future,
              discover: () async => [],
            ),
          ),
        ),
      );
      await tester.pumpWidget(page());
      await tester.pump(const Duration(milliseconds: 300));
      board.currentState!.key(TvKey.ok);
      expect((p.column, p.hot), (2, 14));
      expect(results, isEmpty);
      hot.complete(List.generate(30, (i) => '热词 $i'));
      await tester.pumpAndSettle();
      expect((p.column, p.hot), (2, 14));
      board.currentState!.key(TvKey.ok);
      expect(results, ['热词 14']);
      await tester.pumpWidget(const SizedBox.shrink());
      p
        ..column = 1
        ..middle = 5;
      await tester.pumpWidget(page());
      await tester.pump();
      board.currentState!.key(TvKey.ok);
      expect(p.query, '热词 14');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect((p.column, p.key), (0, -3));
      expect(results, ['热词 14']);
    },
  );

  testWidgets('a stale suggestion must not replace the current TV query', (
    tester,
  ) async {
    final first = Completer<List<String>>();
    final board = GlobalKey<TvSearchBoardState>();
    final p = TvSearchPosition();
    final found = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvBackdrop(
            child: TvStage(
              child: TvSearchBoard(
                key: board,
                position: p,
                active: true,
                search: found.add,
                input: () {},
                history: () => [],
                clear: (_) async {},
                exit: () {},
                suggest: (s) =>
                    s == 'A' ? first.future : Future.value(['AB 新结果']),
                trending: () async => [],
                discover: () async => [],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    board.currentState!.key(TvKey.ok);
    await tester.pump(const Duration(milliseconds: 300));
    board.currentState!.key(TvKey.right);
    board.currentState!.key(TvKey.ok);
    await tester.pump(const Duration(milliseconds: 300));
    first.complete(['A 旧结果']);
    await tester.pumpAndSettle();
    expect(find.text('AB 新结果'), findsOneWidget);
    expect(find.text('A 旧结果'), findsNothing);
    for (var n = 0; n < 5; n++) {
      board.currentState!.key(TvKey.right);
    }
    board.currentState!.key(TvKey.ok);
    expect(found, ['AB 新结果']);
  });

  test('article search accepts missing and multiple cover URLs', () {
    expect(tvArticleCover(null), isNull);
    expect(tvArticleCover([]), isNull);
    expect(
      tvArticleCover([
        '',
        '//i1.hdslb.com/cover.jpg',
        '//i2.hdslb.com/next.jpg',
      ]),
      'https://i1.hdslb.com/cover.jpg',
    );
  });
  test('series management refuses missing or invalid follow state', () {
    expect(TvSeriesStatus.fromMap({}), isNull);
    expect(TvSeriesStatus.fromMap({'follow': 2}), isNull);
    for (final flag in [0.2, 1.9, double.nan, double.infinity]) {
      expect(TvSeriesStatus.fromMap({'follow': flag}), isNull);
      expect(
        TvSeriesStatus.fromMap({'follow': 1, 'follow_status': flag})!.status,
        0,
      );
    }
    final state = TvSeriesStatus.fromMap({'follow': 0, 'follow_status': 2})!;
    expect(state.status, 0);
    expect(state.actions, [TvSeriesChange.follow]);
    expect(TvSeriesChange.follow.title('追番'), '追番');
    expect(TvSeriesChange.follow.status, 2);
  });
  test('series statuses and cancellation match the upstream API', () {
    final state = TvSeriesStatus.fromMap({
      'follow': '1',
      'follow_status': '3',
    })!;
    expect(state.actions.map((a) => a.title('追剧')), ['想看', '在看', '看过', '取消追剧']);
    expect(state.actions.map((a) => a.status), [1, 2, 3, 0]);
    expect(state.actions.where(state.isCurrent), [TvSeriesChange.watched]);
    expect(state.isCurrent(TvSeriesChange.remove), isFalse);
  });
  test('only filter lists with matching search endpoints', () {
    expect(TvSearchTab.all.fields(''), isEmpty);
    expect(TvSearchTab.all.fields('BV1vb4y1r7cg'), isEmpty);
    expect(TvSearchTab.latest.fields('BV1vb4y1r7cg'), isEmpty);
    expect(TvSearchTab.live.fields('音乐'), isEmpty);
    expect(TvSearchTab.all.fields('test'), hasLength(4));
    expect(
      TvSearchTab.latest.fields('test'),
      isNot(contains(TvSearchField.order)),
    );
    expect(TvSearchTab.article.fields('test'), [
      TvSearchField.articleOrder,
      TvSearchField.articleZone,
    ]);
  });
  test(
    'the video query snapshot stays stable during paging and resets by tab',
    () {
      const base = TvSearchFilters();
      final original = base
          .select(.order, 4)
          .select(.zone, VideoZoneType.knowledge.index)
          .select(.duration, 2)
          .select(.articleZone, 2);
      final reset = original.reset(TvSearchTab.all.fields('a'));
      expect(base.order(.all), isNull);
      expect(original.order(.all), 'stow');
      expect(original.order(.latest), 'pubdate');
      expect(original.zone, 36);
      expect(original.duration, 2);
      expect(reset.zone, isNull);
      expect(reset.duration, 0);
      expect(reset.articleZone, 1);
    },
  );
  test('user order and article category use the upstream codes', () {
    final filters = const TvSearchFilters()
        .select(.userType, 3)
        .select(.userOrder, 2)
        .select(.articleZone, 3)
        .select(.articleOrder, 3);
    expect(filters.userType, 3);
    expect(filters.order(.user), 'fans');
    expect(filters.userOrder.orderSort, 1);
    expect(filters.order(.article), 'attention');
    expect(filters.articleZone, 28);
  });
  test('publication windows include full local calendar days across years', () {
    final now = DateTime(2026, 1, 3, 10, 22);
    const base = TvSearchFilters();
    expect(base.timeRange(now), isNull);
    for (final (i, days) in [(1, 1), (2, 7), (3, 180)]) {
      final window = base.select(.time, i).timeRange(now)!;
      expect(
        window.start,
        DateTime(2026, 1, 4 - days).millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        window.end,
        DateTime(2026, 1, 3, 23, 59, 59).millisecondsSinceEpoch ~/ 1000,
      );
    }
  });
  test(
    'legacy article content preserves inline text, headings and lazy images',
    () {
      final parts = tvArticleHtml(
        '<h2>标题</h2><p>甲<b>乙</b>&amp;丙<br>丁</p><img data-src="//i0.hdslb.com/a.jpg" alt="图片"><p>尾</p>',
      );
      expect(parts.first.heading, isTrue);
      expect(parts[1].text, '甲乙&丙\n丁');
      expect(parts[2].image, 'https://i0.hdslb.com/a.jpg');
      expect(parts.last.text, '尾');
    },
  );
  test('table columns and fallback pictures survive HTML conversion', () {
    final blocks = tvArticleHtml(
      '<table><tr><td>甲</td><td>乙</td></tr></table>'
      '<img data-src="data:invalid" src="//i0.hdslb.com/fallback.jpg">'
      '<ul><li>第一条</li></ul>',
    );
    expect(blocks[0].text, '甲    乙');
    expect(blocks[1].image, 'https://i0.hdslb.com/fallback.jpg');
    expect(blocks.last.text, '•  第一条');
    expect(tvArticleImage('https://bad@i0.hdslb.com/a.png'), isNull);
  });

  test('embedded players and scripts are skipped by the TV reader', () {
    final parts = tvArticleHtml(
      '<style>body{}</style><script>ignored</script><iframe>ignored</iframe><p>内容</p>',
    );
    expect(parts.single.text, '内容');
    expect(
      tvArticleImage('http://i1.hdslb.com/test'),
      'https://i1.hdslb.com/test',
    );
    expect(tvArticleImage('https://example.org/icon'), isNull);
  });
  testWidgets(
    'video filter bar keeps reset and selection visible at TV width',
    (tester) async {
      int? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 750,
              child: TvSearchBar(
                fields: TvSearchTab.all.fields('test'),
                filters: const TvSearchFilters()
                    .select(.zone, VideoZoneType.knowledge.index)
                    .select(.duration, 3),
                focus: 1,
                onSelect: (index) => picked = index,
              ),
            ),
          ),
        ),
      );
      expect(find.text('分区 · 知识'), findsOneWidget);
      await tester.tap(find.text('30-60分钟'));
      expect(picked, 1);
      await tester.tap(find.text('重置'));
      expect(picked, 4);
      expect(tester.takeException(), isNull);
    },
  );
}

import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/library_panel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const first = (id: '10:2', title: '视频一', cover: null);
  const second = (id: '22:24', title: '剧集二', cover: null);
  const third = (id: '31:2', title: '视频三', cover: null);
  const right = LogicalKeyboardKey.arrowRight,
      left = LogicalKeyboardKey.arrowLeft,
      up = LogicalKeyboardKey.arrowUp,
      down = LogicalKeyboardKey.arrowDown,
      ok = LogicalKeyboardKey.enter,
      back = LogicalKeyboardKey.escape;
  test(
    'favorite identifiers preserve media type, selection order and uniqueness',
    () {
      for (final action in [TvLibraryAction.copy, TvLibraryAction.move]) {
        expect(
          TvLibraryPlan(action, [
            first,
            second,
            first,
          ]).resources(favorites: true),
          '22:24,10:2',
        );
      }
      expect(
        TvLibraryPlan(TvLibraryAction.remove, [
          first,
          second,
        ]).resources(favorites: true),
        '10:2,22:24',
      );
    },
  );
  test('watch later only accepts positive aid values', () {
    final plan = TvLibraryPlan(TvLibraryAction.copy, [
      (id: '57', title: 'a', cover: null),
      (id: '64', title: 'b', cover: null),
    ]);
    expect(plan.resources(favorites: false), '57,64');
    expect(() => plan.resources(favorites: true), throwsStateError);
    expect(
      () =>
          TvLibraryPlan(TvLibraryAction.remove, []).resources(favorites: false),
      throwsStateError,
    );
    expect(
      () => TvLibraryPlan(TvLibraryAction.remove, [
        first,
      ]).resources(favorites: false),
      throwsStateError,
    );
  });
  test('custom sorting refers to the predecessor after moving the item', () {
    final ids = [first.id, second.id, third.id];
    expect(tvReorderResource(ids, 2, 0), '0:0:31:2');
    expect(tvReorderResource(ids, 0, 2), '31:2:10:2');
    expect(tvReorderResource(ids, 2, 1), '10:2:31:2');
    expect(() => tvReorderResource(ids, 2, 2), throwsArgumentError);
    expect(() => tvReorderResource(ids, -1, 0), throwsArgumentError);
  });
  test('voting keeps only one reaction and preserves thread metadata', () {
    const reply = TvComment(
      id: 10,
      root: 4,
      parent: 8,
      author: 2,
      name: 'B',
      text: '',
      dialog: 8,
      likes: 5,
      liked: true,
      pictures: ['image'],
    );
    final negative = reply.withDislike(true);
    expect(negative.likes, 4);
    expect(negative.liked, isFalse);
    expect(negative.disliked, isTrue);
    expect(negative.withDislike(false).likes, 4);
    final positive = negative.withLike(true);
    expect(positive.disliked, isFalse);
    expect(positive.likes, 5);
    expect(positive.parent, 8);
    expect(positive.dialog, 8);
    expect(tvReplyText(positive), '[图片]');
  });
  test('reply location uses rpid even with the same author or text', () {
    final items = [
      for (final id in [1, 4, 2])
        TvComment(id: id, root: 100, author: 8, name: '同名', text: '同一条'),
    ];
    expect(tvReplyFocus(items, 2), 2);
    expect(tvReplyFocus(items, null), 0);
    expect(tvReplyFocus(items, 17), -1);
    expect(tvReplyFocus([], 2), -1);
  });

  Future<void> press(
    WidgetTester tester,
    List<LogicalKeyboardKey> buttons,
  ) async {
    for (final button in buttons) {
      await tester.sendKeyEvent(button);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  }

  Future<void> panel(
    WidgetTester tester,
    List<TvLibraryPlan> commits, {
    bool sort = false,
    bool fixed = false,
    bool fail = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1024, 504));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final anchor = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: SizedBox(key: anchor)));
    showDialog<bool>(
      context: anchor.currentContext!,
      builder: (_) => TvLibraryPanel(
        title: '我的收藏',
        selected: fixed ? second.id : first.id,
        first: (rows: [first, second], more: true),
        reorder: sort,
        fixedFirst: fixed,
        load: () async {
          if (fail) {
            fail = false;
            throw StateError('测试失败');
          }
          return (rows: [second, third], more: false);
        },
        onSubmit: (context, plan) => tvConfirmLibrary(
          context,
          '批量确认',
          plan.rows.map((e) => e.title).join('\n'),
          '确认提交',
          () async {
            commits.add(plan);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'batch moves retain selection on another page and require explicit confirmation',
    (tester) async {
      final commits = <TvLibraryPlan>[];
      await panel(tester, commits);
      await press(tester, [down, down, ok, ok]);
      expect(find.text('已选 2 项'), findsOneWidget);
      await press(tester, [right, down, down, ok, ok]);
      expect(commits, isEmpty);
      expect(find.text('已选 2 项'), findsOneWidget);
      await press(tester, [ok, right, ok]);
      expect(commits.single.action, TvLibraryAction.move);
      expect(commits.single.rows, [first, third]);
      expect(find.byType(TvLibraryPanel), findsNothing);
    },
  );
  testWidgets('retrying a page preserves selections without duplicate rows', (
    tester,
  ) async {
    final commits = <TvLibraryPlan>[];
    await panel(tester, commits, fail: true);
    await press(tester, [down, down, ok]);
    expect(find.text('加载失败，按确认重试'), findsOneWidget);
    await press(tester, [ok]);
    expect(find.text('已加载 3 项'), findsOneWidget);
    expect(find.text('已选 1 项'), findsOneWidget);
    await press(tester, [right, ok, down, ok, right, ok]);
    expect(commits.single.action, TvLibraryAction.copy);
    expect(commits.single.rows, [first, second, third]);
  });
  testWidgets('cancel and empty selection never submit deletion', (
    tester,
  ) async {
    final commits = <TvLibraryPlan>[];
    await panel(tester, commits);
    await press(tester, [ok, right, down, down, down, ok]);
    expect(find.text('请先选择条目'), findsOneWidget);
    await press(tester, [
      left,
      down,
      ok,
      right,
      down,
      down,
      down,
      ok,
      back,
      back,
    ]);
    expect(commits, isEmpty);
    expect(find.byType(TvLibraryPanel), findsNothing);
  });
  testWidgets(
    'delete confirmation includes only the currently loaded selection',
    (tester) async {
      final commits = <TvLibraryPlan>[];
      await panel(tester, commits);
      await press(tester, [right, ok, down, down, down, ok, right, ok]);
      expect(commits.single.action, TvLibraryAction.remove);
      expect(commits.single.rows, [first, second]);
    },
  );
  testWidgets('reordering cannot displace the default folder', (tester) async {
    final commits = <TvLibraryPlan>[];
    await panel(tester, commits, sort: true, fixed: true);
    await press(tester, [up, ok]);
    expect(find.text('选择新的位置'), findsOneWidget);
    await press(tester, [down, ok, ok, right, ok]);
    expect(commits.single.destination, 2);
    expect(commits.single.rows, [second]);
  });
}

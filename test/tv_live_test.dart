import 'package:PiliPlus/pages/tv/pictures.dart' show tvLivePhotoSources;
import 'package:PiliPlus/pages/tv/live_guide.dart';
import 'package:PiliPlus/pages/tv/live_chat.dart';
import 'package:PiliPlus/pages/tv/widgets.dart' show TvLook;
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

TvLiveArea area(int i, {int parent = 1, String group = '示例'}) =>
    (name: '分区$i', id: '$i', parent: '$parent', group: group);
TvChat chat(int id, int time, {int? expires}) => (
  id: id,
  price: 30,
  message: '留言$id',
  author: '用户$id',
  start: time + id,
  end: expires ?? time + 600,
);
Future<void> press(WidgetTester t, List<LogicalKeyboardKey> keys) async {
  for (final key in keys) {
    await t.sendKeyEvent(key);
    await t.pumpAndSettle();
  }
}

void main() {
  test(
    'Live Photo handles relative image service URLs without duplicate clips',
    () {
      expect(
        tvLivePhotoSources([
          '//i0.hdslb.com/live.mp4',
          'http://i0.hdslb.com/live.mp4',
          '',
          '//',
          'file:///tmp',
          'https://a:b@example.org/file',
          'https://example.org/a.mp4?p=1',
        ]),
        ['https://i0.hdslb.com/live.mp4', 'https://example.org/a.mp4?p=1'],
      );
    },
  );

  testWidgets('reopening a popular area preserves the chosen group', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: TvLiveGuide(
          groups: [
            (name: '推荐', entries: [area(3, group: '推荐')]),
            (
              name: '网游',
              entries: [
                area(2, group: '网游'),
                area(3, group: '网游'),
              ],
            ),
          ],
          current: area(3, group: '网游'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('分区2'), findsOneWidget);
    expect(find.textContaining('2 个分区'), findsOneWidget);
  });
  const down = LogicalKeyboardKey.arrowDown,
      left = LogicalKeyboardKey.arrowLeft,
      right = LogicalKeyboardKey.arrowRight,
      enter = LogicalKeyboardKey.enter;
  test('guide drops empty groups, malformed IDs and duplicate categories', () {
    final data = tvLiveGroups([
      (name: '空', entries: [area(-2), area(2, parent: -1)]),
      (name: '分类', entries: [area(1), area(1), area(1, parent: 9), area(4)]),
    ]);
    expect(data.single.entries, [area(1), area(1, parent: 9), area(4)]);
  });
  testWidgets(
    'guide handles incomplete rows and remembers position per category',
    (t) async {
      TvLiveArea? result;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await showDialog<TvLiveArea>(
                  context: ctx,
                  builder: (_) => TvLiveGuide(
                    groups: [
                      (
                        name: '娱乐',
                        entries: [for (int i = 0; i < 4; i++) area(i)],
                      ),
                      (
                        name: '游戏',
                        entries: [for (int i = 4; i < 10; i++) area(i)],
                      ),
                    ],
                    current: area(2),
                  ),
                );
              },
              child: const Text('选择'),
            ),
          ),
        ),
      );
      await t.tap(find.text('选择'));
      await t.pumpAndSettle();
      await press(t, [
        right,
        left,
        left,
        left,
        down,
        right,
        right,
        right,
        right,
        down,
        enter,
      ]);
      expect(result, area(9));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('back in a deep guide closes without committing', (t) async {
    bool closed = false;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async {
              final value = await showDialog<TvLiveArea>(
                context: ctx,
                builder: (_) => TvLiveGuide(
                  groups: [
                    for (int n = 0; n < 20; n++)
                      (
                        name: '分类$n',
                        entries: [
                          for (int i = 0; i < 52; i++) area(i, parent: n),
                        ],
                      ),
                  ],
                  current: area(50, parent: 16),
                ),
              );
              closed = value == null;
            },
            child: const Text('选择'),
          ),
        ),
      ),
    );
    await t.tap(find.text('选择'));
    await t.pumpAndSettle();
    await press(t, [right, LogicalKeyboardKey.escape]);
    expect(closed, isTrue);
    expect(t.takeException(), isNull);
  });
  test('SC uses server time, removes duplicate incoming messages, preserves history only when selected', () {
    final data = [chat(2, 3), chat(3, 3), chat(2, 3), chat(1, 3, expires: 8)];
    expect(tvVisibleChat(data, 8, persist: false).map((e) => e.id), [3, 2]);
    expect(tvVisibleChat(data, 8, persist: true).map((e) => e.id), [3, 2, 1]);
  });
  testWidgets(
    'long Super Chats fit the largest font and remain selectable after paging',
    (t) async {
      final previous = TvLook.font;
      TvLook.font = 1.15;
      addTearDown(() => TvLook.font = previous);
      int? chosen;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final items = <TvChat>[
        for (int i = 10; i > 0; --i)
          (
            id: i,
            price: 1000,
            start: now - 20 + i,
            end: now + 5400,
            author: '用户$i 上舰舰长' * 3,
            message: '留言$i 第一行很长\n第二行也很长 ' * 6,
          ),
      ];
      await t.pumpWidget(
        MaterialApp(
          home: TvChatRail(
            items: items,
            persist: true,
            reload: () async {},
            read: (v) async {
              chosen = v.id;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await press(t, [right, right, enter]);
      expect(chosen, 4);
      final list = t.getRect(find.byType(ListView));
      final card = t.getRect(find.textContaining('留言4 '));
      expect(card.bottom, lessThanOrEqualTo(list.bottom));
      expect(card.top, greaterThanOrEqualTo(list.top));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a newly arrived message never steals the current entry', (
    t,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final values = ValueNotifier([chat(2, now), chat(1, now)]);
    int? chosen;
    await t.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: values,
          builder: (ctx, v, _) => TvChatRail(
            items: v,
            persist: false,
            reload: () async {},
            read: (row) async {
              chosen = row.id;
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await press(t, [down]);
    values.value = [chat(3, now), ...values.value];
    await t.pumpAndSettle();
    await press(t, [enter]);
    expect(chosen, 1);
    values.value = [chat(1, now, expires: now), chat(3, now)];
    await t.pumpAndSettle();
    await press(t, [enter]);
    expect(chosen, 3);
    await t.pumpWidget(const SizedBox());
    values.dispose();
  });
  testWidgets(
    'SC can retry in place and shows empty only after a successful fetch',
    (t) async {
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          home: TvChatRail(
            items: const [],
            persist: false,
            reload: () async {
              if (calls++ == 0) throw StateError('network');
            },
            read: (_) async {},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('重试'), findsOneWidget);
      await press(t, [enter]);
      expect(find.text('暂无醒目留言'), findsOneWidget);
      expect(calls, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('private mode prevents history and searches, only permanent choice survives restart', () {
    for (final p in TvPrivacy.values) {
      expect(p.remember(false), isFalse);
      expect(p.anonymousHistory, p != TvPrivacy.off);
      expect(p.anonymousSearch, p != TvPrivacy.off);
      expect(p.remember(true), p == TvPrivacy.off);
      expect(
        TvPrivacy.restore(p.saved),
        p == TvPrivacy.always ? TvPrivacy.always : TvPrivacy.off,
      );
    }
  });
  test('an invalid or empty-matching pattern cannot blank recommendations', () {
    expect(tvRuleError(''), isNull);
    expect(tvRuleError('知识|科学'), isNull);
    expect(tvRuleError('('), isNotNull);
    expect(tvRuleError('体育|'), isNotNull);
  });
  test('recommendation refresh merges previous results without duplicates', () {
    expect(tvOlderRecommendations(['a', 'b', 'b', 'c'], ['b', 'd'], (e) => e), [
      'a',
      'c',
    ]);
    expect(tvOlderRecommendations(['a'], ['a'], (e) => e), isEmpty);
    expect(
      tvOlderRecommendations(
        [for (var i = 0; i < 211; i++) i],
        <int>[],
        (e) => '$e',
      ),
      hasLength(50),
    );
  });
}

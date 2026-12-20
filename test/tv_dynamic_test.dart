import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/dynamic_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('visibility check is opt in and skips private posts', () {
    expect(tvAutoCheckDynamic(enabled: true, private: false), isTrue);
    expect(tvAutoCheckDynamic(enabled: false, private: false), isFalse);
    expect(tvAutoCheckDynamic(enabled: true, private: true), isFalse);
  });
  test('only a logged-in hit and explicit guest miss indicate account-only visibility', () async {
    expect(
      await tvCheckDynamic(
        (guest) async => guest ? TvDynLookup.missing : TvDynLookup.visible,
      ),
      TvDynVisibility.accountOnly,
    );
    expect(
      await tvCheckDynamic((guest) async => TvDynLookup.missing),
      TvDynVisibility.unknown,
    );
    expect(
      await tvCheckDynamic((guest) async => TvDynLookup.visible),
      TvDynVisibility.public,
    );
    expect(
      await tvCheckDynamic((guest) async => throw StateError('network')),
      TvDynVisibility.unknown,
    );
    expect(
      await tvCheckDynamic(
        (guest) async => guest ? TvDynLookup.unknown : TvDynLookup.visible,
      ),
      TvDynVisibility.unknown,
    );
  });
  test('product markers are recognized without hiding ordinary links', () {
    const goods = 'https://shop.example/product';
    expect(
      tvGoodsComment('普通评论', {
        'link': {
          'extra': {'other': 1},
        },
      }, goods),
      isFalse,
    );
    expect(
      tvGoodsComment('普通评论', {
        'link': {
          'extra': {'goods_item_id': 42},
        },
      }, goods),
      isTrue,
    );
    expect(tvGoodsComment('查看 $goods/item', null, goods), isTrue);
    expect(
      tvGoodsComment('', {
        's': {
          'extra': {'goods_cm_control': 1},
        },
      }, goods),
      isTrue,
    );
    expect(tvGoodsComment('含普通链接', {'a': 1, 'b': null}, goods), isFalse);
  });

  const ok = LogicalKeyboardKey.enter,
      down = LogicalKeyboardKey.arrowDown,
      right = LogicalKeyboardKey.arrowRight,
      back = LogicalKeyboardKey.escape;
  Future<void> press(WidgetTester t, List<LogicalKeyboardKey> keys) async {
    for (final k in keys) {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  }

  const a = (mid: 11, name: '账号一', session: 'a'),
      b = (mid: 22, name: '账号二', session: 'b');
  TvDynAccount? user;
  TvDynDraft? draft;
  Future<void> start(
    WidgetTester t, {
    bool guest = false,
    bool repost = false,
  }) async {
    await t.binding.setSurfaceSize(const Size(1024, 504));
    addTearDown(() => t.binding.setSurfaceSize(null));
    draft = null;
    user = guest ? null : a;
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(home: SizedBox(key: key)));
    tvComposeDraft(
      key.currentContext!,
      account: () => user,
      login: () async {
        user = b;
      },
      source: repost ? '54' : null,
      original: repost ? '原文' : null,
      replyLabels: const ['允许评论', '关闭评论', '精选评论'],
    ).then((v) => draft = v);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), repost ? '' : '草稿');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('继续编辑'), findsOneWidget);
    expect(draft, isNull);
  }

  testWidgets('private draft and comment controls survive multiple previews', (
    t,
  ) async {
    await start(t);
    await press(t, [right, ok, down, ok]);
    expect(find.text('仅自己可见'), findsOneWidget);
    await press(t, [right, right, ok, down, ok]);
    expect(find.text('关闭评论'), findsOneWidget);
    expect(draft, isNull);
    await press(t, [right, right, right, ok]);
    expect(draft, (
      owner: 11,
      session: 'a',
      private: true,
      reply: 1,
      source: null,
      text: '草稿',
    ));
  });
  testWidgets(
    'renewing the same login also requires a fresh dynamic confirmation',
    (t) async {
      await start(t);
      user = (mid: a.mid, name: a.name, session: 'a2');
      await press(t, [right, right, right, ok]);
      expect(draft, isNull);
      expect(find.text('确认发布'), findsOneWidget);
      await press(t, [right, right, right, ok]);
      expect(draft?.session, 'a2');
    },
  );
  testWidgets('switching accounts invalidates confirmation', (t) async {
    await start(t);
    user = b;
    await press(t, [right, right, right, ok]);
    expect(draft, isNull);
    expect(find.textContaining('账号二'), findsOneWidget);
    await press(t, [back]);
    expect(draft, isNull);
  });
  testWidgets(
    'reposts are previewed even with no added comment, then require login and separate confirmation',
    (t) async {
      await start(t, guest: true, repost: true);
      expect(find.textContaining('原文'), findsOneWidget);
      await press(t, [right, ok]);
      expect(draft, isNull);
      expect(find.text('确认转发'), findsOneWidget);
      await press(t, [right, ok]);
      expect(draft, (
        owner: 22,
        session: 'b',
        private: false,
        reply: 0,
        source: '54',
        text: '',
      ));
    },
  );
  testWidgets('first action edits a draft and back exits without sending', (
    t,
  ) async {
    await start(t);
    await press(t, [ok]);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('草稿'), findsOneWidget);
    expect(draft, isNull);
  });
}

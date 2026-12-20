import 'dart:async' show Completer;

import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/comment_card.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('decode one HTTP escape layer, preserving punctuation, emotes and literal text', () {
    expect(
      tvHttpComment('&#34;原话&#34; &amp; &lt;b&gt; [doge] &#x1f600;'),
      '"原话" & <b> [doge] 😀',
    );
    expect(tvHttpComment('a &quot; b &#39; c'), 'a " b \' c');
    expect(tvHttpComment('&amp;#34;'), '&#34;');
    expect(
      tvHttpComment('&invalid; &#1114112; &#xd800; &#0;'),
      '&invalid; &#1114112; &#xd800; &#0;',
    );
  });
  const child = TvComment(
    id: 81,
    root: 80,
    author: 42,
    name: '甲',
    text: '回复',
    pictures: ['https://example.org/p.png'],
    dialog: 3,
  );
  const parent = TvComment(
    id: 80,
    root: 0,
    author: 7,
    name: '乙',
    text: '原评',
    children: 1,
    previews: [child],
  );
  test('reply actions respect ownership, media, and thread position', () {
    List<String> menu(TvComment item, int mid) => item.actions(
      account: mid,
      history: false,
      inThread: item.root != 0,
      dialogue: false,
      upMid: 42,
    );
    expect(parent.opensThread, isTrue);
    expect(child.opensThread, isFalse);
    final self = menu(child, 42);
    expect(self.first, '查看图片');
    expect(self, containsAll(['检查评论可见性', '删除评论', '查看对话']));
    expect(self, isNot(contains('举报评论')));
    expect(self, isNot(contains('置顶评论')));
    expect(menu(parent, 42), containsAll(['置顶评论', '进入楼中楼', '举报评论']));
    expect(menu(parent, 7), containsAll(['检查评论可见性', '删除评论']));
    expect(menu(parent, 7), isNot(contains('查看图片')));
    for (final mid in [0, 7]) {
      expect(menu(child, mid), contains('举报评论'));
      expect(menu(child, mid), isNot(contains('删除评论')));
      expect(menu(child, mid), isNot(contains('检查评论可见性')));
    }
  });
  test('delete clears stale nested preview while keeping reaction state', () {
    final updated = parent.withLike(true).withoutReply(child.id);
    expect(updated.previewText, isEmpty);
    expect(updated.hasReplies, isFalse);
    expect(updated.likes, 1);
    expect(updated.liked, isTrue);
    expect(parent.previews.single.id, child.id);
    expect(parent.children, 1);
  });
  testWidgets('tap replies once, holding a card only opens its menu', (
    tester,
  ) async {
    var replies = 0, menus = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 510,
            height: TvCommentCard.extent,
            child: TvCommentCard(
              item: parent,
              focused: true,
              owner: false,
              up: false,
              time: '刚刚',
              onOpen: () => replies++,
              onHold: () => menus++,
              onPhoto: null,
              onThread: null,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('原评'));
    await tester.longPress(find.text('原评'));
    expect([replies, menus], [1, 1]);
  });
  testWidgets('side composer keeps the original and its replies visible', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    for (final width in [720.0, 1024.0, 1366.0]) {
      tester.view.physicalSize = Size(width, width * 9 / 16);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                const TvStage(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(width: 562, child: Text('楼中楼')),
                  ),
                ),
                TvDraft(
                  title: '回复 @甲',
                  initial: '',
                  limit: 1000,
                  besideThread: true,
                  insert: (_, _) async => null,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(TextField)).right,
        lessThan(tester.getRect(find.text('楼中楼')).left),
      );
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('auto-open thread does not cover replies with the IME until OK', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvDraft(
            title: '回复 @甲',
            initial: '',
            limit: 1000,
            besideThread: true,
            deferKeyboard: true,
            insert: (_, _) async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.textContaining('浏览回复'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.takeException(), isNull);
  });
  test('like toggles keep thread metadata and do not double-count', () {
    const reply = TvComment(
      id: 3,
      root: 2,
      author: 4,
      name: 'UP',
      text: '测试',
      children: 9,
    );
    final liked = reply.withLike(true);
    expect(liked.likes, 1);
    expect(liked.withLike(true).likes, 1);
    expect(liked.withLike(false).likes, 0);
    expect(liked.thread, 2);
    expect(liked.children, 9);
    expect(liked.text, reply.text);
  });
  test('thread root and direct parent differ for a nested reply', () {
    const root = TvComment(id: 13, root: 0, author: 1, name: '楼主', text: '内容');
    const nested = TvComment(
      id: 19,
      root: 13,
      author: 2,
      name: '用户',
      text: '内容',
    );
    expect(root.thread, root.id);
    expect(root.prefix, isEmpty);
    expect(nested.thread, root.id);
    expect(nested.id, 19);
    expect(nested.prefix, contains('@用户'));
  });

  test('guest list confirmation skips all further lookups', () async {
    final result = await checkCommentVisibility(
      onLatestPage: () async => true,
      lookup: (_, _) async => throw StateError('unexpected call'),
    );
    expect(result, VisibilityResult.public);
  });

  test(
    'direct link visibility is distinguished from the latest page',
    () async {
      final result = await checkCommentVisibility(
        onLatestPage: () async => false,
        lookup: (_, _) async => CommentLookup.found,
      );
      expect(result, VisibilityResult.detailOnly);
    },
  );

  test(
    'guest lookup checks later reply pages before checking the account',
    () async {
      final visits = <(bool, int)>[];
      final result = await checkCommentVisibility(
        lookup: (signed, page) async {
          visits.add((signed, page));
          return page == 2 ? CommentLookup.found : CommentLookup.more;
        },
      );
      expect(result, VisibilityResult.public);
      expect(visits, [(false, 1), (false, 2)]);
    },
  );

  test(
    'only positive account evidence can give an account-only result',
    () async {
      for (final value in [
        CommentLookup.found,
        CommentLookup.absent,
        CommentLookup.unknown,
      ]) {
        final result = await checkCommentVisibility(
          lookup: (signed, _) async => signed ? value : CommentLookup.absent,
        );
        expect(result, switch (value) {
          CommentLookup.found => VisibilityResult.accountOnly,
          CommentLookup.absent => VisibilityResult.missing,
          _ => VisibilityResult.unknown,
        });
      }
    },
  );

  test(
    'failed and incomplete checks cannot produce a visibility verdict',
    () async {
      expect(
        await checkCommentVisibility(
          lookup: (_, _) async => throw StateError('network'),
        ),
        VisibilityResult.unknown,
      );
      var count = 0;
      final result = await checkCommentVisibility(
        lookup: (_, _) async {
          count++;
          return CommentLookup.more;
        },
      );
      expect(count, 5);
      expect(result, VisibilityResult.incomplete);
    },
  );

  testWidgets(
    'pending insert cannot accept stale text or overwrite newer edits',
    (tester) async {
      final waiting = Completer<String?>();
      String? draft;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                draft = await showDialog<String>(
                  context: context,
                  builder: (_) => TvDraft(
                    title: '输入评论',
                    initial: 'old',
                    limit: 120,
                    insert: (_, _) => waiting.future,
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('@用户'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'new text');
      await tester.tap(find.text('预览'));
      await tester.pump();
      expect(draft, isNull);
      waiting.complete('@名字 ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      expect(draft, 'new text@名字');
    },
  );

  testWidgets('TV input validates empty text and returns only a draft', (
    tester,
  ) async {
    String? draft;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              draft = await showDialog<String>(
                context: context,
                builder: (_) =>
                    const TvDraft(title: '发评论', initial: '', limit: 1000),
              );
            },
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('请输入评论内容'), findsOneWidget);
    expect(draft, isNull);
    await tester.enterText(find.byType(TextField), ' 草稿 ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(draft, '草稿');
  });

  testWidgets(
    'preview defaults to edit, back cancels, sending requires an explicit move',
    (tester) async {
      int? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                choice = await showDialog<int>(
                  context: context,
                  builder: (_) => const TvCommentReader(
                    title: '预览',
                    content: '草稿',
                    actions: ['继续编辑', '确认发送', '取消'],
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      );
      for (final step in [0, -1, 1]) {
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        if (step == -1) {
          await tester.binding.handlePopRoute();
        } else {
          if (step == 1) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          }
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
        }
        await tester.pumpAndSettle();
        expect(choice, step == -1 ? null : step);
      }
    },
  );
}

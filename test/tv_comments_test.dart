import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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

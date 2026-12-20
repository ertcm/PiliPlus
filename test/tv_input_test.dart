import 'dart:async';

import 'package:PiliPlus/pages/tv/text_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<BuildContext> anchor(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 480);
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: SizedBox(key: key)));
    return key.currentContext!;
  }

  testWidgets(
    'landscape IME keeps the editor inside the dialog and preserves focus',
    (tester) async {
      final ctx = await anchor(tester);
      final answer = tvInput(
        ctx,
        '收藏夹名称',
        initial: 'old',
        maxLength: 20,
        validate: (v) => v.isEmpty ? '请输入名称' : null,
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final edit = tester.widget<TextField>(field).focusNode!;
      for (final inset in [360, 405, 0, 390]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset.toDouble());
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byType(EditableText));
        final dialog = tester.getRect(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(rect.bottom, lessThan(480 - inset));
        expect(dialog.contains(rect.topLeft), isTrue);
        expect(dialog.contains(rect.bottomRight), isTrue);
        expect(edit.hasFocus, isTrue);
        expect(tester.takeException(), isNull);
      }
      await tester.enterText(field, ' ');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('请输入名称'), findsOneWidget);
      await tester.enterText(field, ' 遥控器 输入 ');
      await tester.pumpAndSettle();
      expect(find.text('请输入名称'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(await answer, '遥控器 输入');
    },
  );

  testWidgets(
    'editing login values keeps whitespace and never calls suggestion provider',
    (tester) async {
      final ctx = await anchor(tester);
      var queries = 0;
      final value = tvInput(
        ctx,
        '密码',
        secret: true,
        trim: false,
        suggest: (value) async {
          queries++;
          return [value];
        },
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).obscureText, isTrue);
      expect(
        tester.widget<TextField>(field).enableIMEPersonalizedLearning,
        isFalse,
      );
      await tester.enterText(field, '  a b  ');
      await tester.pump(const Duration(seconds: 1));
      expect(queries, 0);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await value, '  a b  ');
      final cancel = tvInput(ctx, '手机号', initial: '100');
      await tester.pumpAndSettle();
      await tester.enterText(field, '123');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(await cancel, isNull);
    },
  );

  testWidgets(
    'a superseded query cannot replace the active system suggestions',
    (tester) async {
      final ctx = await anchor(tester);
      final old = Completer<List<String>>();
      final value = tvInput(
        ctx,
        '搜索',
        search: true,
        suggest: (word) async =>
            word == 'A' ? old.future : [' ABC ', 'ABC', 'BCD'],
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.enterText(field, 'A');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(field, 'AB');
      await tester.pump(const Duration(milliseconds: 300));
      old.complete(['A1']);
      await tester.pumpAndSettle();
      expect(find.text('ABC'), findsOneWidget);
      expect(find.text('A1'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await value, 'ABC');
    },
  );
}

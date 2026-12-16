import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Future<DanmakuController<void>> _mountDanmaku(
  WidgetTester tester,
  DanmakuOption option,
) async {
  late DanmakuController<void> controller;
  await tester.pumpWidget(
    MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 360,
            height: 120,
            child: DanmakuScreen<void>(
              option: option,
              createdController: (value) => controller = value,
            ),
          ),
        ),
      ),
    ),
  );
  expect(controller.trackCount, greaterThan(0));
  return controller;
}

void main() {
  for (final type in [DanmakuItemType.top, DanmakuItemType.bottom]) {
    testWidgets('self-sent ${type.name} does not scroll when tracks are full', (
      tester,
    ) async {
      final controller = await _mountDanmaku(tester, const DanmakuOption());
      for (var i = 0; i < controller.trackCount; i++) {
        expect(
          controller.addDanmaku(DanmakuContentItem('static $i', type: type)),
          isTrue,
        );
      }
      final ownComment = DanmakuContentItem<void>(
        'self-sent static',
        type: type,
        selfSend: true,
      );

      expect(controller.addDanmaku(ownComment), isFalse);
      expect(controller.scrollDanmaku.expand((track) => track), isEmpty);

      controller.updateOption(
        controller.option.copyWith(static2Scroll: true, hideScroll: true),
      );
      expect(controller.addDanmaku(ownComment), isFalse);
      expect(controller.scrollDanmaku.expand((track) => track), isEmpty);

      controller.updateOption(controller.option.copyWith(hideScroll: false));
      expect(controller.addDanmaku(ownComment), isTrue);
      expect(
        controller.scrollDanmaku.expand((track) => track).single.content,
        same(ownComment),
      );
    });
  }

  testWidgets('self-sent scrolling danmaku still displays on full tracks', (
    tester,
  ) async {
    final controller = await _mountDanmaku(tester, const DanmakuOption());
    for (var i = 0; i < controller.trackCount; i++) {
      expect(controller.addDanmaku(DanmakuContentItem('scroll $i')), isTrue);
    }
    final ownComment = DanmakuContentItem<void>('self-sent', selfSend: true);
    expect(controller.addDanmaku(ownComment), isTrue);
    expect(controller.scrollDanmaku.first.last.content, same(ownComment));
  });
}

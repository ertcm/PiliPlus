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
  testWidgets(
    'clearing and adding a fixed comment in one frame replaces the texture',
    (tester) async {
      final c = await _mountDanmaku(tester, const DanmakuOption());
      c.addDanmaku(DanmakuContentItem('first', type: DanmakuItemType.top));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final first = c.staticDanmaku.first!;
      expect(first.drawTick, isNotNull);
      c.clear();
      c.addDanmaku(DanmakuContentItem('second', type: DanmakuItemType.top));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final second = c.staticDanmaku.first!;
      expect(first.image, isNull);
      expect(second.content.text, 'second');
      expect(second.drawTick, isNotNull);
      expect(second.xPosition, closeTo((360 - second.width) / 2, .01));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'moving images repaint without rebuilding their painters and freeze on pause',
    (tester) async {
      final c = await _mountDanmaku(
        tester,
        const DanmakuOption(
          scrollFixedVelocity: true,
          duration: 5,
          safeArea: false,
        ),
      );
      final layer = find.descendant(
        of: find.byType(DanmakuScreen<void>),
        matching: find.byWidgetPredicate((w) => w is CustomPaint),
      );
      final painters = tester
          .widgetList<CustomPaint>(layer)
          .map((w) => w.painter)
          .toList();
      expect(painters, hasLength(3));
      c.addDanmaku(DanmakuContentItem('yo'));
      c.addDanmaku(DanmakuContentItem('much longer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final short = c.scrollDanmaku.first.single;
      final long = c.scrollDanmaku[1].single;
      final x = short.xPosition;
      await tester.pump(const Duration(milliseconds: 500));
      expect(x - short.xPosition, closeTo(36, .01));
      expect(long.xPosition, closeTo(short.xPosition, .01));
      expect(
        tester.widgetList<CustomPaint>(layer).map((w) => w.painter),
        painters,
      );
      c.pause();
      final last = short.xPosition;
      await tester.pump(const Duration(seconds: 3));
      c.resume();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(last - short.xPosition, closeTo(18, .01));
      c.clear();
      await tester.pump();
      expect(short.image, isNull);
      expect(long.image, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long and rotated text retain logical bounds with bounded textures',
    (tester) async {
      final c = await _mountDanmaku(tester, const DanmakuOption());
      final text = 'X' * 400;
      expect(c.addDanmaku(DanmakuContentItem(text)), isTrue);
      final item = c.scrollDanmaku.first.single;
      expect(item.width, greaterThan(4096));
      expect(item.image!.width, lessThanOrEqualTo(4096));
      final motion = SpecialDanmakuContentItem<void>(
        text,
        duration: 2000,
        color: const Color(0xffffffff),
        fontSize: 20,
        rotateZ: .78,
        translationDuration: 0,
        translateXTween: Tween<double>(begin: 0, end: .2),
        translateYTween: Tween<double>(begin: 0, end: .3),
      );
      expect(c.addDanmaku(motion), isTrue);
      final special = c.specialDanmaku.single;
      expect(motion.rect.width, greaterThan(4096));
      expect(special.image!.width * special.image!.height, lessThan(2110000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(special.drawTick, isNotNull);
      c.pause();
      final first = motion.rect;
      c.updateOption(c.option.copyWith(strokeWidth: 6));
      await tester.pump();
      expect(motion.rect.width, greaterThan(first.width));
      c.resume();
      await tester.pump();
      for (var i = 0; i < 26; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(special.image, isNull);
      expect(c.specialDanmaku, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty and tiny areas do not index a missing track', (
    tester,
  ) async {
    final c = await _mountDanmaku(
      tester,
      const DanmakuOption(massiveMode: true),
    );
    c.updateOption(c.option.copyWith(area: 0));
    expect(c.trackCount, 0);
    expect(c.addDanmaku(DanmakuContentItem('regular')), isFalse);
    expect(c.addDanmaku(DanmakuContentItem('self', selfSend: true)), isFalse);
    c.updateOption(c.option.copyWith(area: 1, fontSize: 144));
    expect(c.trackCount, 0);
    c.updateOption(c.option.copyWith(fontSize: 16));
    expect(c.addDanmaku(DanmakuContentItem('recovered')), isTrue);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shrinking tracks releases every omitted texture', (
    tester,
  ) async {
    final c = await _mountDanmaku(tester, const DanmakuOption());
    final count = c.trackCount;
    for (var i = 0; i < count; i++) {
      c.addDanmaku(DanmakuContentItem('lane $i'));
      c.addDanmaku(DanmakuContentItem('fixed $i', type: DanmakuItemType.top));
    }
    await tester.pump();
    final first = c.scrollDanmaku.first.single;
    final last = c.scrollDanmaku.last.single;
    final fixed = c.staticDanmaku.last!;
    c.updateOption(c.option.copyWith(area: .4));
    expect(last.image, isNull);
    expect(fixed.image, isNull);
    expect(first.image, isNotNull);
    expect(c.scrollDanmaku.first.single, same(first));
  });

  testWidgets(
    'one options update applies spacing, font, and visibility together',
    (tester) async {
      final c = await _mountDanmaku(tester, const DanmakuOption());
      c.addDanmaku(DanmakuContentItem('lane'));
      c.addDanmaku(DanmakuContentItem('fixed', type: DanmakuItemType.top));
      await tester.pump();
      final old = c.scrollDanmaku.first.single;
      final fixed = c.staticDanmaku.first!;
      final width = fixed.width;
      c.pause();
      c.updateOption(
        c.option.copyWith(fontSize: 20, lineHeight: 1.8, hideScroll: true),
      );
      expect(c.scrollDanmaku.expand((e) => e), isEmpty);
      expect(old.image, isNull);
      await tester.pump();
      expect(fixed.width, greaterThan(width));
      expect(c.running, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('invalid text and hits outside the overlay are ignored', (
    tester,
  ) async {
    final c = await _mountDanmaku(tester, const DanmakuOption(strokeWidth: 0));
    expect(c.findSingleDanmaku(const Offset(0, -100)), isNull);
    expect(c.findDanmaku(const Offset(-3, -200)), isEmpty);
    expect(c.findSingleDanmaku(const Offset(0, double.nan)), isNull);
    expect(c.addDanmaku(DanmakuContentItem('')), isFalse);
    expect(
      c.addDanmaku(
        DanmakuContentItem('special', type: DanmakuItemType.special),
      ),
      isFalse,
    );
    expect(c.addDanmaku(DanmakuContentItem('valid')), isTrue);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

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

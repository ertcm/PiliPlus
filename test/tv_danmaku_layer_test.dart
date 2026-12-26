import 'dart:ui' as ui;

import 'package:PiliPlus/pages/tv/danmaku_layer.dart';
import 'package:canvas_danmaku/base_danmaku_painter.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DanmakuController<int> controller;
  Iterable<String> scroll() => controller.scrollDanmaku
      .expand((track) => track)
      .map((item) => item.content.text);

  Future<void> layer(
    WidgetTester tester, {
    bool visible = true,
    double area = 1,
    double opacity = 1,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TvDanmakuLayer<int>(
          option: DanmakuOption(fontSize: 20, area: area),
          visible: visible,
          opacity: opacity,
          createdController: (c) => controller = c,
        ),
      ),
    );
  }

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  void burst(int count) {
    for (var i = 0; i < count; i++) {
      controller.addDanmaku(DanmakuContentItem('item$i'));
    }
  }

  test(
    'corner cutouts preserve every visible pixel at both texture scales',
    () async {
      const viewport = (
        top: Rect.fromLTRB(0, 0, 38, 7),
        middle: Rect.fromLTRB(0, 7, 48, 19),
        bottom: Rect.fromLTRB(14, 19, 48, 24),
      );
      for (final ratio in [1, 3]) {
        final source = ui.PictureRecorder();
        final canvas = ui.Canvas(source)..scale(ratio.toDouble());
        for (var y = 0; y < 24; y++) {
          canvas.drawRect(
            Rect.fromLTWH(0, y.toDouble(), 48, 1),
            Paint()..color = Color(0x80ffe000 + y),
          );
        }
        final picture = source.endRecording();
        final image = await picture.toImage(48 * ratio, 24 * ratio);
        picture.dispose();
        final output = ui.PictureRecorder();
        final target = ui.Canvas(output)..translate(0, 4);
        BaseDanmakuPainter.paintImage(
          target,
          image,
          0,
          -4,
          48,
          24,
          Paint(),
          viewport.shift(const Offset(0, -4)),
        );
        // Would draw a solid second layer over the clock if an invisible image
        // escaped the fast path. The original sampler coordinates must survive.
        BaseDanmakuPainter.paintImage(
          target,
          image,
          38,
          -4,
          10,
          7,
          Paint(),
          viewport.shift(const Offset(0, -4)),
        );
        final frame = output.endRecording();
        final result = await frame.toImage(48, 24);
        final bytes = (await result.toByteData())!;
        result.dispose();
        frame.dispose();
        image.dispose();
        for (var y = 0; y < 24; y++) {
          for (var x = 0; x < 48; x++) {
            final visible = !(y < 7 && x >= 38 || y >= 19 && x < 14);
            final start = (48 * y + x) * 4;
            expect(
              bytes.getUint8(start + 3),
              visible ? 128 : 0,
              reason: '($x,$y) at DPR $ratio',
            );
            if (visible) {
              expect(bytes.getUint8(start + 2), closeTo(y / 2, 1));
            }
          }
        }
      }
    },
  );

  testWidgets(
    'HUD changes share controllers, tracks, textures and pause time',
    (tester) async {
      Future<void> hud({
        bool controls = false,
        bool audience = true,
      }) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: TvSubtitleInsets(
            controls: controls,
            audience: audience,
            child: TvDanmakuLayer<int>(
              option: const DanmakuOption(),
              visible: true,
              createdController: (c) => controller = c,
            ),
          ),
        ),
      );
      await hud();
      burst(2);
      await frames(tester, 6);
      controller.pause();
      final original = controller;
      final item = controller.scrollDanmaku.first.first;
      final x = item.xPosition, tick = item.drawTick, image = item.image;
      expect(tick, isNotNull);
      expect(image, isNotNull);
      await hud(controls: true);
      expect(
        tester
            .widget<DanmakuScreen<int>>(find.byType(DanmakuScreen<int>))
            .viewport,
        isNull,
      );
      await hud(audience: false);
      await hud();
      expect(controller, same(original));
      expect(item.image, same(image));
      expect(item.xPosition, x);
      expect(item.drawTick, tick);
      controller.resume();
      await frames(tester, 4);
      expect(item.xPosition, lessThan(x));
      expect(tester.takeException(), isNull);
    },
  );

  for (final fixedFirst in [true, false]) {
    testWidgets(
      'static and scrolling rows use separate free lanes • fixedFirst=$fixedFirst',
      (tester) async {
        await layer(tester);
        final top = DanmakuContentItem<int>(
          'pinned',
          type: DanmakuItemType.top,
        );
        final one = DanmakuContentItem<int>('same');
        controller
          ..addDanmaku(fixedFirst ? top : one)
          ..addDanmaku(fixedFirst ? one : top)
          ..addDanmaku(DanmakuContentItem('same'));
        await frames(tester, 5);
        final at = controller.staticDanmaku.indexWhere((i) => i != null);
        expect(at, fixedFirst ? 0 : 1);
        expect(controller.scrollDanmaku[at], isEmpty);
        expect(scroll(), ['same', 'same']);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'fixed comments never replace visible scrolling items on a busy screen',
    (
      tester,
    ) async {
      await layer(tester, area: .25);
      controller.addDanmaku(DanmakuContentItem('mine', selfSend: true));
      burst(controller.trackCount - 1);
      await frames(tester, 6);
      expect(scroll().length, controller.trackCount);
      final moving = controller.scrollDanmaku.expand((lane) => lane).toList();
      for (final item in moving) {
        item.xPosition = 400 - item.width / 2;
      }
      for (final type in [DanmakuItemType.top, DanmakuItemType.bottom]) {
        controller.addDanmaku(DanmakuContentItem('pin', type: type));
        await frames(tester, 2);
        expect(controller.staticDanmaku.nonNulls, isEmpty);
        expect(
          controller.scrollDanmaku.expand((lane) => lane),
          orderedEquals(moving),
        );
        expect(moving.every((item) => item.image != null), isTrue);
      }
      moving.last.xPosition = 0;
      controller.addDanmaku(
        DanmakuContentItem('safe', type: DanmakuItemType.bottom),
      );
      await frames(tester, 2);
      expect(controller.staticDanmaku.last?.content.text, 'safe');
      expect(controller.scrollDanmaku.last.single, same(moving.last));
      expect(scroll(), contains('mine'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('busy lanes allow a short fixed item before crossing', (
    tester,
  ) async {
    await layer(tester, area: .25);
    controller.updateOption(controller.option.copyWith(staticDuration: 1));
    burst(controller.trackCount);
    await frames(tester, 6);
    final before = scroll().toList();
    expect(before.length, controller.trackCount);
    controller.addDanmaku(DanmakuContentItem('pin', type: DanmakuItemType.top));
    await frames(tester, 2);
    expect(controller.staticDanmaku.first?.content.text, 'pin');
    expect(scroll(), before);
    await tester.pump(const Duration(milliseconds: 1100));
    await frames(tester, 14);
    expect(controller.staticDanmaku.nonNulls, isEmpty);
    expect(scroll(), before);
  });

  testWidgets(
    'converting a fixed comment preserves the original and metadata',
    (tester) async {
      await layer(tester, area: .25);
      controller.updateOption(controller.option.copyWith(static2Scroll: true));
      burst(controller.trackCount);
      await frames(tester, 6);
      final before = controller.scrollDanmaku.expand((lane) => lane).toList();
      for (final item in before) {
        item.xPosition = 400 - item.width / 2;
      }
      controller.addDanmaku(
        DanmakuContentItem(
          'converted',
          type: DanmakuItemType.bottom,
          selfSend: true,
          isColorful: true,
          count: 3,
          extra: 127,
        ),
      );
      await frames(tester, 2);
      final after = controller.scrollDanmaku.expand((lane) => lane).toList();
      expect(controller.staticDanmaku.nonNulls, isEmpty);
      expect(after, containsAll(before));
      expect(after.length, before.length + 1);
      final converted = after
          .singleWhere((e) => e.content.text == 'converted')
          .content;
      expect(converted.type, DanmakuItemType.scroll);
      expect(converted.selfSend, isTrue);
      expect(converted.isColorful, isTrue);
      expect(converted.count, 3);
      expect(converted.extra, 127);
      controller.clear();
      expect(scroll(), isEmpty);
      expect(after.every((item) => item.image == null), isTrue);
    },
  );

  testWidgets(
    'shrinking the area frees hidden images and keeps visible tracks',
    (tester) async {
      await layer(tester);
      final count = controller.trackCount;
      burst(count);
      await frames(tester, count + 2);
      final last = controller.scrollDanmaku.last.single;
      expect(last.image, isNotNull);
      controller.updateOption(controller.option.copyWith(area: .5));
      expect(controller.trackCount, lessThan(count));
      expect(last.image, isNull);
      expect(controller.scrollDanmaku.first.first.image, isNotNull);
      controller.updateOption(
        controller.option.copyWith(
          hideScroll: true,
          lineHeight: 2,
          fontSize: 29,
        ),
      );
      await frames(tester, 3);
      expect(scroll(), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tiny surface with subtitle reserve can safely grow again', (
    tester,
  ) async {
    Future<void> resized(double h) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 500,
            height: h,
            child: TvDanmakuLayer<int>(
              option: const DanmakuOption(fontSize: 22),
              visible: true,
              createdController: (c) => controller = c,
            ),
          ),
        ),
      ),
    );
    await resized(8);
    expect(controller.trackCount, 0);
    expect(tester.takeException(), isNull);
    await resized(200);
    expect(controller.trackCount, greaterThan(0));
    burst(1);
    await frames(tester, 3);
    expect(scroll(), ['item0']);
    await resized(0);
    expect(tester.takeException(), isNull);
    expect(controller.trackCount, 0);
  });
  testWidgets('narrowing the viewport retains in-flight rolling images', (
    tester,
  ) async {
    Future<void> resize(double width) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          child: SizedBox(
            width: width,
            height: 300,
            child: TvDanmakuLayer<int>(
              option: const DanmakuOption(fontSize: 20),
              visible: true,
              createdController: (c) => controller = c,
            ),
          ),
        ),
      ),
    );
    await resize(740);
    controller.addDanmaku(DanmakuContentItem('keep'));
    await frames(tester, 6);
    final item = controller.scrollDanmaku.first.single;
    final image = item.image;
    expect(item.xPosition, greaterThan(400));
    await resize(400);
    await frames(tester, 15);
    expect(controller.scrollDanmaku.first.single, same(item));
    expect(item.image, same(image));
    expect(item.xPosition, inExclusiveRange(0, 400));
    expect(item.expired, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long fixed-speed scroll survives a skipped paint interval', (
    tester,
  ) async {
    await layer(tester);
    controller.updateOption(
      controller.option.copyWith(
        duration: 1,
        scrollFixedVelocity: true,
      ),
    );
    controller.addDanmaku(DanmakuContentItem('W' * 100, selfSend: true));
    await frames(tester, 11);
    final item = controller.scrollDanmaku.first.single;
    expect(item.width, greaterThan(1000));
    final bitmap = item.image;
    // This frame also runs the periodic cleanup.
    await tester.pump(const Duration(milliseconds: 1100));
    expect(item.xPosition, lessThan(0));
    expect(item.xPosition + item.width, greaterThan(0));
    expect(controller.scrollDanmaku.first.single, same(item));
    expect(item.image, same(bitmap));
    await tester.pump(const Duration(seconds: 4));
    await frames(tester, 14);
    expect(scroll(), isEmpty);
    expect(item.image, isNull);
  });

  testWidgets('media position bursts span multiple frames without reordering', (
    tester,
  ) async {
    await layer(tester);
    expect(controller.trackCount, greaterThan(8));
    burst(8);
    expect(scroll(), isEmpty);
    await frames(tester, 1);
    expect(scroll().length, inInclusiveRange(1, 2));
    await frames(tester, 8);
    expect(scroll(), List.generate(8, (i) => 'item$i'));
  });

  testWidgets(
    'matching images share pixels but keep their own IDs and handles',
    (tester) async {
      await layer(tester);
      controller
        ..addDanmaku(DanmakuContentItem('same', extra: 1))
        ..addDanmaku(DanmakuContentItem('same', extra: 2))
        ..addDanmaku(DanmakuContentItem('same', extra: 3, count: 2))
        ..addDanmaku(
          DanmakuContentItem('same', extra: 4, color: const Color(0xFFCC0000)),
        )
        ..addDanmaku(DanmakuContentItem('same', extra: 5, isColorful: true));
      await frames(tester, 6);
      final items = controller.scrollDanmaku.expand((track) => track).toList();
      expect(items.map((i) => i.content.extra), [1, 2, 3, 4, 5]);
      final image = items.first.image!;
      expect(identical(image, items[1].image), isFalse);
      expect(image.isCloneOf(items[1].image!), isTrue);
      for (final different in items.skip(2)) {
        expect(image.isCloneOf(different.image!), isFalse);
      }
      controller.clear();
      expect(items.every((i) => i.image == null), isTrue);
      await frames(tester, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('TV opacity changes keep positions, rasters and paused state', (
    tester,
  ) async {
    await layer(tester);
    controller
      ..addDanmaku(DanmakuContentItem('fixed', type: DanmakuItemType.top))
      ..addDanmaku(DanmakuContentItem('scroll'));
    await frames(tester, 5);
    controller.pause();
    final fixed = controller.staticDanmaku.nonNulls.single;
    final moving = controller.scrollDanmaku.expand((lane) => lane).single;
    final image = moving.image;
    final oldX = moving.xPosition;
    final oldFixed = fixed.image;
    await layer(tester, opacity: .35);
    await frames(tester, 2);
    expect(controller.isRunning(), isFalse);
    expect(find.byType(Opacity), findsNothing);
    expect(moving.image, same(image));
    expect(moving.xPosition, oldX);
    expect(fixed.image, same(oldFixed));
    expect(
      tester
          .widget<DanmakuScreen<int>>(find.byType(DanmakuScreen<int>))
          .opacity,
      .35,
    );
    await layer(tester, visible: false, opacity: 0);
    expect(moving.image, isNull);
    expect(fixed.image, isNull);
  });

  test('a half-transparent cached bitmap is blended once per draw', () async {
    final source = ui.PictureRecorder();
    ui.Canvas(source).drawRect(
      const Rect.fromLTWH(0, 0, 8, 8),
      Paint()..color = const Color(0xffffffff),
    );
    final picture = source.endRecording();
    final image = await picture.toImage(8, 8);
    picture.dispose();
    final recorder = ui.PictureRecorder();
    BaseDanmakuPainter.paintImage(
      ui.Canvas(recorder),
      image,
      0,
      0,
      8,
      8,
      BaseDanmakuPainter.imagePaint(.5),
      null,
    );
    final drawing = recorder.endRecording();
    final result = await drawing.toImage(8, 8);
    final pixels = (await result.toByteData())!;
    expect(pixels.getUint8(3), closeTo(128, 1));
    result.dispose();
    drawing.dispose();
    image.dispose();
  });

  testWidgets('pause holds pending work and seek clears it before resume', (
    tester,
  ) async {
    await layer(tester);
    burst(7);
    controller.pause();
    await frames(tester, 3);
    expect(scroll(), isEmpty);
    controller.resume();
    await frames(tester, 1);
    expect(scroll(), isNotEmpty);
    controller.clear();
    await frames(tester, 8);
    expect(scroll(), isEmpty);
    burst(6);
    await tester.pumpWidget(const SizedBox());
    await frames(tester, 2);
    expect(controller.addDanmaku(DanmakuContentItem('late')), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overload drops the oldest pending items, not a self-send', (
    tester,
  ) async {
    await layer(tester);
    burst(120);
    expect(
      controller.addDanmaku(DanmakuContentItem('own', selfSend: true)),
      isTrue,
    );
    expect(scroll(), ['own']);
    await frames(tester, 1);
    expect(scroll().elementAt(1), 'item24');
    expect(scroll().length, lessThanOrEqualTo(6));
    controller.clear();
    await frames(tester, 10);
    expect(scroll(), isEmpty);
  });

  testWidgets('a zero-track layout skips work and recovers on resize', (
    tester,
  ) async {
    await layer(tester, area: 0);
    expect(controller.trackCount, 0);
    controller.updateOption(controller.option.copyWith(massiveMode: true));
    burst(12);
    expect(
      controller.addDanmaku(DanmakuContentItem('own', selfSend: true)),
      isFalse,
    );
    await frames(tester, 3);
    expect(tester.takeException(), isNull);
    controller.updateOption(controller.option.copyWith(area: .5));
    controller.addDanmaku(DanmakuContentItem('visible'));
    await frames(tester, 3);
    expect(scroll(), ['visible']);
  });

  testWidgets('hidden layer rejects work and cannot replay a stale batch', (
    tester,
  ) async {
    await layer(tester);
    burst(8);
    await frames(tester, 1);
    await layer(tester, visible: false);
    expect(scroll(), isEmpty);
    expect(controller.addDanmaku(DanmakuContentItem('invisible')), isFalse);
    await layer(tester);
    await frames(tester, 4);
    expect(scroll(), isEmpty);
    burst(3);
    controller.updateOption(controller.option.copyWith(hideScroll: true));
    await frames(tester, 3);
    expect(scroll(), isEmpty);
  });

  testWidgets(
    'full tracks preserve self-send, static fallback and massive mode',
    (tester) async {
      await layer(tester, area: .14);
      final n = controller.trackCount;
      expect(n, greaterThan(0));
      DanmakuContentItem<int> fixed(String text, {bool own = false}) =>
          DanmakuContentItem(text, type: DanmakuItemType.top, selfSend: own);
      for (var i = 0; i < n; i++) {
        controller.addDanmaku(fixed('top$i'));
      }
      await frames(tester, n + 1);
      expect(controller.staticDanmaku.nonNulls.length, n);
      // canvas_danmaku #20: no implicit conversion of a self-sent static item.
      expect(controller.addDanmaku(fixed('own', own: true)), isFalse);
      expect(scroll(), isEmpty);
      controller.updateOption(controller.option.copyWith(static2Scroll: true));
      controller.addDanmaku(fixed('fallback'));
      await frames(tester, 2);
      expect(scroll(), contains('fallback'));
      burst(10);
      await frames(tester, 10);
      expect(scroll().length, n);
      expect(
        controller.addDanmaku(DanmakuContentItem('mine', selfSend: true)),
        isTrue,
      );
      expect(scroll(), contains('mine'));
      controller.updateOption(controller.option.copyWith(massiveMode: true));
      burst(6);
      await frames(tester, 7);
      expect(scroll().length, n + 7);
    },
  );
}

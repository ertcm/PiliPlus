// Run with flutter test --no-pub tool/tv_danmaku_bench.dart.
// Synthetic UI-thread microbenchmark. Does not measure Android GPU / decode.
import 'dart:ui' as ui;

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void report(String name, List<int> us) {
  us.sort();
  debugPrint(
    'DM-BENCH $name N=${us.length} '
    'median_us=${us[us.length ~/ 2]} p95_us=${us[(us.length * .95).floor()]}',
  );
}

void main() {
  testWidgets('fixed-size danmaku workload', (tester) async {
    late DanmakuController<int> controller;
    const option = DanmakuOption(
      area: 1,
      safeArea: false,
      duration: 10,
      fontSize: 16,
      lineHeight: 1.2,
      massiveMode: false,
    );
    const size = Size(1280, 720);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox.expand(
            child: DanmakuScreen<int>(
              option: option,
              createdController: (c) => controller = c,
            ),
          ),
        ),
      ),
    );
    final lanes = controller.scrollDanmaku;
    final count = controller.trackCount;
    expect(count, greaterThan(10));
    final clock = Stopwatch();
    // Every lane is empty on admission. Keep the screen alive between
    // batches to compare a repeat against the cost of new strings.
    for (final repeat in [false, true]) {
      final samples = <int>[];
      for (var batch = 0; batch < 65; batch++) {
        final items = List.generate(
          count,
          (i) => DanmakuContentItem<int>(
            '弹幕 ${repeat ? 100 : 100 + batch} 第 $i 条',
            extra: i,
          ),
        );
        var admitted = 0;
        clock
          ..reset()
          ..start();
        for (final item in items) {
          if (controller.addDanmaku(item)) admitted++;
        }
        clock.stop();
        expect(admitted, count);
        if (batch >= 5) samples.add(clock.elapsedMicroseconds);
        // Retire the handles outside the timed section without clearing the cache.
        for (final lane in lanes) {
          for (final item in lane) {
            item.dispose();
          }
          lane.clear();
        }
      }
      report('${repeat ? 'repeat' : 'unique'} lines=$count', samples);
    }
    // Use clones of live handles with deterministic coordinates. Time only
    // display-list recording, excluding layout, frame scheduling and raster.
    for (var i = 0; i < count; i++) {
      controller.addDanmaku(DanmakuContentItem('第 $i 条测试弹幕', extra: i));
    }
    final tracks = [
      for (var i = 0; i < 20; i++)
        [
          for (var n = 0; n < 3; n++)
            DanmakuItem<int>(
              content: lanes[i % count].first.content,
              image: lanes[i % count].first.image!.clone(),
              width: lanes[i % count].first.width,
              height: lanes[i % count].first.height,
              xPosition: 120.0 + 380 * n,
              drawTick: 0,
            ),
        ],
    ];
    final painter = ScrollDanmakuPainter(
      length: 60,
      trackHeight: 26,
      danmakuItems: tracks,
      durationInMilliseconds: 10000,
      fontSize: 16,
      fontWeight: 4,
      strokeWidth: 1.5,
      running: true,
      tick: 0,
    );
    final samples = <int>[];
    for (var i = 0; i < 650; i++) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      clock
        ..reset()
        ..start();
      painter.paint(canvas, size);
      final picture = recorder.endRecording();
      clock.stop();
      picture.dispose();
      if (i >= 50) samples.add(clock.elapsedMicroseconds);
    }
    report('paint lines=60', samples);
    for (final lane in tracks) {
      for (final item in lane) {
        item.dispose();
      }
    }
    controller.clear();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

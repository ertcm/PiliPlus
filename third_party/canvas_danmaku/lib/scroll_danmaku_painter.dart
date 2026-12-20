import 'dart:ui' as ui;

import 'package:canvas_danmaku/base_danmaku_painter.dart';
import 'package:canvas_danmaku/models/danmaku_item.dart';

final class ScrollDanmakuPainter extends BaseDanmakuPainter {
  final double trackHeight;
  final List<List<DanmakuItem>> danmakuItems;
  final double durationInMilliseconds;
  final bool fixedVelocity;
  final int Function()? currentTimeUs;

  late final _paint = BaseDanmakuPainter.imagePaint(opacity);

  ScrollDanmakuPainter({
    required super.length,
    required this.trackHeight,
    required this.danmakuItems,
    required this.durationInMilliseconds,
    required super.fontSize,
    required super.fontWeight,
    required super.strokeWidth,
    required super.running,
    required super.tick,
    this.fixedVelocity = false,
    this.currentTimeUs,
    super.clock,
    super.viewport,
    super.opacity,
  });

  @override
  bool shouldRepaint(covariant ScrollDanmakuPainter oldDelegate) =>
      trackHeight != oldDelegate.trackHeight ||
      super.shouldRepaint(oldDelegate);

  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    // CustomPaint already records a display list. A nested picture per
    // frame does not batch the individual image textures.
    // Sample once for the whole frame. Rounding a 60 Hz clock to whole
    // milliseconds would alternate between 16 ms and 17 ms movements.
    final nowUs = currentTimeUs?.call() ?? tick * 1000;
    DanmakuItem? suspend;
    int suspendIndex = 0;
    for (int index = 0; index < danmakuItems.length; index++) {
      for (var i in danmakuItems[index]) {
        if (i.expired) continue;

        if (i.suspend) {
          suspend = i;
          suspendIndex = index;
          continue;
        }

        _draw(canvas, size, i, index * trackHeight, nowUs);
      }
    }

    if (suspend case final suspend?) {
      _draw(canvas, size, suspend, suspendIndex * trackHeight, nowUs);
    }
  }

  void _draw(
    ui.Canvas canvas,
    ui.Size size,
    DanmakuItem item,
    double yPos,
    int nowUs,
  ) {
    item.drawParagraphIfNeeded(
      fontSize,
      fontWeight,
      strokeWidth,
    );
    if (!item.suspend) {
      final startPosition = size.width;
      final endPosition = -item.width;

      final last = item.drawTick;
      if (last == null) {
        item.xPosition = startPosition;
      } else {
        final delta = (nowUs - (item.lastScrollUs ?? last * 1000)) / 1000;
        if (!fixedVelocity && durationInMilliseconds.isNegative) {
          item.xPosition += delta * durationInMilliseconds;
        } else {
          final distance = fixedVelocity ? size.width : size.width + item.width;
          item.xPosition -= delta * distance / durationInMilliseconds;
        }
      }

      if (item.xPosition < endPosition || item.xPosition > startPosition) {
        item.expired = true;
        return;
      }
    }

    BaseDanmakuPainter.paintImg(
      canvas,
      item,
      item.xPosition,
      yPos,
      viewport,
      _paint,
    );

    item
      ..drawTick = nowUs ~/ 1000
      ..lastScrollUs = nowUs;
  }
}

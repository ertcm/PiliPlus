import 'package:canvas_danmaku/base_danmaku_painter.dart';
import 'package:canvas_danmaku/models/danmaku_item.dart';
import 'package:canvas_danmaku/models/danmaku_viewport.dart';
import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter/rendering.dart' show Canvas, Size, CustomPainter;

final class StaticDanmakuPainter extends CustomPainter {
  final DanmakuViewport? viewport;
  final int count;
  final double opacity;
  late final _paint = BaseDanmakuPainter.imagePaint(opacity);
  final double trackHeight;
  final List<DanmakuItem?> danmakuItems;
  final double staticDurationInMilliseconds;
  final double fontSize;
  final int fontWeight;
  final double strokeWidth;
  final int tick;
  final int Function()? currentTick;

  StaticDanmakuPainter({
    this.viewport,
    this.opacity = 1,
    required this.count,
    required this.trackHeight,
    required this.danmakuItems,
    required this.staticDurationInMilliseconds,
    required this.fontSize,
    required this.fontWeight,
    required this.strokeWidth,
    required this.tick,
    this.currentTick,
    Listenable? changes,
  }) : super(repaint: changes);

  @override
  void paint(Canvas canvas, Size size) {
    final now = currentTick?.call() ?? tick;
    for (int i = 0; i < danmakuItems.length; i++) {
      final item = danmakuItems[i];
      if (item != null) {
        item
          ..drawTick ??= now
          ..drawParagraphIfNeeded(
            fontSize,
            fontWeight,
            strokeWidth,
          )
          ..xPosition = (size.width - item.width) / 2;

        BaseDanmakuPainter.paintImg(
          canvas,
          item,
          item.xPosition,
          trackHeight * i,
          viewport,
          _paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant StaticDanmakuPainter oldDelegate) =>
      oldDelegate.viewport != viewport ||
      oldDelegate.opacity != opacity ||
      oldDelegate.trackHeight != trackHeight ||
      oldDelegate.count != count ||
      oldDelegate.fontSize != fontSize ||
      oldDelegate.fontWeight != fontWeight ||
      oldDelegate.strokeWidth != strokeWidth;
}

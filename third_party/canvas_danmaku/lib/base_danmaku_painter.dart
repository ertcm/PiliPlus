import 'dart:ui' show Image;
import 'dart:ui' as ui show Color;

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart'
    show CustomPainter, Canvas, Paint, FilterQuality, Rect;

abstract base class BaseDanmakuPainter extends CustomPainter {
  final DanmakuViewport? viewport;
  final int length;
  final double fontSize;
  final int fontWeight;
  final double strokeWidth;
  final bool running;
  final double opacity;
  final ValueListenable<int>? _clock;
  final int _tick;
  int get tick => _clock?.value ?? _tick;

  static Paint imagePaint(double opacity) => Paint()
    ..filterQuality = FilterQuality.low
    ..color = ui.Color.fromRGBO(255, 255, 255, opacity);

  const BaseDanmakuPainter({
    this.viewport,
    required this.length,
    required this.fontSize,
    required this.fontWeight,
    required this.strokeWidth,
    required this.running,
    required this._tick,
    ValueListenable<int>? clock,
    this.opacity = 1,
  }) : _clock = clock,
       super(repaint: clock);

  static void paintImg(
    Canvas canvas,
    DanmakuItem item,
    double dx,
    double dy,
    DanmakuViewport? viewport,
    Paint paint,
  ) {
    paintImage(
      canvas,
      item.image!,
      dx,
      dy,
      item.width,
      item.height,
      paint,
      viewport,
    );
  }

  static void paintImage(
    Canvas canvas,
    Image image,
    double dx,
    double dy,
    double w,
    double h,
    Paint paint,
    DanmakuViewport? viewport,
  ) {
    if (!dx.isFinite ||
        !dy.isFinite ||
        !w.isFinite ||
        !h.isFinite ||
        w <= 0 ||
        h <= 0) {
      return;
    }
    final nativeSize = image.width == w.ceil() && image.height == h.ceil();
    final rect = Rect.fromLTWH(
      dx,
      dy,
      nativeSize ? image.width.toDouble() : w,
      nativeSize ? image.height.toDouble() : h,
    );
    if (rect.isEmpty) return;
    if (viewport == null || viewport.encloses(rect)) {
      _draw(canvas, image, rect, paint, nativeSize);
      return;
    }
    // Only a glyph actually crossing a boundary needs a rectangular scissor.
    // Keep the original sampler coordinates on both sides of the boundary.
    _fragment(canvas, image, rect, paint, nativeSize, viewport.top);
    _fragment(canvas, image, rect, paint, nativeSize, viewport.middle);
    _fragment(canvas, image, rect, paint, nativeSize, viewport.bottom);
  }

  static void _fragment(
    Canvas canvas,
    Image image,
    Rect rect,
    Paint paint,
    bool nativeSize,
    Rect region,
  ) {
    if (region.isEmpty || !region.overlaps(rect)) return;
    canvas
      ..save()
      ..clipRect(region, doAntiAlias: false);
    _draw(canvas, image, rect, paint, nativeSize);
    canvas.restore();
  }

  static void _draw(
    Canvas canvas,
    Image image,
    Rect rect,
    Paint paint,
    bool nativeSize,
  ) {
    if (nativeSize) {
      canvas.drawImage(image, rect.topLeft, paint);
    } else {
      final src = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      canvas.drawImageRect(image, src, rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant BaseDanmakuPainter oldDelegate) {
    return (running && length != 0) ||
        oldDelegate.viewport != viewport ||
        oldDelegate.opacity != opacity ||
        oldDelegate.length != length ||
        oldDelegate.fontSize != fontSize ||
        oldDelegate.fontWeight != fontWeight ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

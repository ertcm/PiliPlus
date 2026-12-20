import 'dart:math';
import 'dart:ui' as ui;

import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:flutter/rendering.dart'
    show
        Paint,
        PaintingStyle,
        LinearGradient,
        TextAlign,
        FontWeight,
        TextDirection,
        Offset,
        Color,
        Rect,
        Shadow,
        Matrix4;

const _green = Color(0xFF4CAF50);
const _black = Color(0xFF000000);
const _pink = Color(0xFFF2509E);
const _blue = Color(0xFF308BCD);

abstract final class DmUtils {
  // Some clips contain very long strings, or rotate text into a nearly
  // square bounding box. Keep the full logical bounds for movement and
  // collision tests, scaling only the backing texture in those cases.
  static const maxRasterizeSize = 4096.0;
  static const _maxPixels = 2 * 1024 * 1024;
  static double _rasterScale(double w, double h) {
    final ratio = devicePixelRatio;
    if (w * ratio <= maxRasterizeSize &&
        h * ratio <= maxRasterizeSize &&
        w * h * ratio * ratio <= _maxPixels) {
      return ratio;
    }
    return min(maxRasterizeSize / max(w, h), sqrt(_maxPixels / (w * h)));
  }

  static ui.Image _snapshot(
    ui.PictureRecorder rec,
    double width,
    double height,
  ) {
    final picture = rec.endRecording();
    try {
      return picture.toImageSync(
        width.ceil().clamp(1, maxRasterizeSize.toInt()),
        height.ceil().clamp(1, maxRasterizeSize.toInt()),
      );
    } finally {
      picture.dispose();
    }
  }

  static double devicePixelRatio = 1;
  static final Paint _selfSendPaint = Paint()
    ..style = PaintingStyle.stroke
    ..color = _green;

  static void updateSelfSendPaint(double strokeWidth) {
    _selfSendPaint.strokeWidth = strokeWidth;
  }

  static String? fontFamily;

  // A burst commonly contains dozens of different strings with the same
  // font and outline. Keep one set of style descriptors, never a builder
  // containing a previous message's text.
  static String? _family;
  static int? _weight;
  static late ui.ParagraphStyle _style;
  static ui.ParagraphStyle _paragraphStyle(int weight) {
    if (_weight != weight || _family != fontFamily) {
      _family = fontFamily;
      _weight = weight;
      _style = ui.ParagraphStyle(
        textAlign: TextAlign.left,
        fontWeight: FontWeight.values[weight],
        textDirection: TextDirection.ltr,
        fontFamily: fontFamily,
        maxLines: 1,
      );
    }
    return _style;
  }

  static Color? _color;
  static double? _fillSize;
  static late ui.TextStyle _fill;
  static ui.TextStyle _fillStyle(Color color, double fontSize) {
    if (_color != color || _fillSize != fontSize) {
      _color = color;
      _fillSize = fontSize;
      _fill = ui.TextStyle(color: color, fontSize: fontSize);
    }
    return _fill;
  }

  static double? _strokeSize, _strokeWidth;
  static late ui.TextStyle _outline;
  static ui.TextStyle _outlineStyle(double fontSize, double width) {
    if (_strokeSize != fontSize || _strokeWidth != width) {
      _strokeSize = fontSize;
      _strokeWidth = width;
      _outline = ui.TextStyle(
        fontSize: fontSize,
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = _black,
      );
    }
    return _outline;
  }

  static ui.Paragraph generateParagraph({
    required DanmakuContentItem content,
    required double fontSize,
    required int fontWeight,
  }) {
    final builder = ui.ParagraphBuilder(_paragraphStyle(fontWeight));

    if (content.count case final count?) {
      builder
        ..pushStyle(
          ui.TextStyle(
            color: content.color,
            fontSize: fontSize * 0.6,
          ),
        )
        ..addText('($count)')
        ..pop();
    }

    builder
      ..pushStyle(_fillStyle(content.color, fontSize))
      ..addText(content.text);

    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }

  static ui.Image recordDanmakuImage({
    required ui.Paragraph contentParagraph,
    required DanmakuContentItem content,
    required double fontSize,
    required int fontWeight,
    required double strokeWidth,
  }) {
    double w = contentParagraph.maxIntrinsicWidth + strokeWidth;
    final h = contentParagraph.height + strokeWidth;
    final scale = _rasterScale(w + (content.selfSend ? 4 : 0), h);

    final offset = Offset(
      (strokeWidth / 2.0) + (content.selfSend ? 2.0 : 0.0),
      strokeWidth / 2.0,
    );

    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    if (scale != 1) canvas.scale(scale);

    if (strokeWidth != 0) {
      final builder = ui.ParagraphBuilder(_paragraphStyle(fontWeight));
      if (!content.isColorful && content.count == null) {
        builder.pushStyle(_outlineStyle(fontSize, strokeWidth));
      } else {
        final strokePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..color = _black;
        if (content.isColorful) {
          strokePaint.shader = const LinearGradient(
            colors: [_pink, _blue],
          ).createShader(Rect.fromLTWH(0, 0, w, h));
        }
        if (content.count case final count?) {
          builder
            ..pushStyle(
              ui.TextStyle(
                fontSize: fontSize * 0.6,
                foreground: strokePaint,
              ),
            )
            ..addText('($count)')
            ..pop();
        }
        builder.pushStyle(
          ui.TextStyle(fontSize: fontSize, foreground: strokePaint),
        );
      }
      builder.addText(content.text);
      final strokeParagraph = builder.build()
        ..layout(const ui.ParagraphConstraints(width: double.infinity));

      canvas.drawParagraph(strokeParagraph, offset);
      strokeParagraph.dispose();
    }

    canvas.drawParagraph(contentParagraph, offset);

    if (content.selfSend) {
      w += 4;
      canvas.drawRect(Rect.fromLTRB(0, 0, w, h), _selfSendPaint);
    }

    return _snapshot(rec, w * scale, h * scale);
  }

  static ui.Image recordSpecialDanmakuImg({
    required SpecialDanmakuContentItem content,
    required int fontWeight,
    required double strokeWidth,
  }) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.left,
              fontWeight: FontWeight.values[fontWeight],
              textDirection: TextDirection.ltr,
              fontSize: content.fontSize,
              fontFamily: fontFamily,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: content.color,
              fontSize: content.fontSize,
              shadows: content.hasStroke
                  ? [Shadow(color: _black, blurRadius: strokeWidth)]
                  : null,
            ),
          )
          ..addText(content.text);

    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));

    final strokeOffset = strokeWidth / 2;
    final totalWidth = paragraph.maxIntrinsicWidth + strokeWidth;
    final totalHeight = paragraph.height + strokeWidth;

    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);

    final rotated = content.rotateZ != 0 || content.matrix != null;
    final rect = rotated
        ? _calculateRotatedBounds(
            totalWidth,
            totalHeight,
            content.rotateZ,
            content.matrix,
          )
        : Rect.fromLTRB(0, 0, totalWidth, totalHeight);
    final scale = _rasterScale(rect.width, rect.height);
    if (scale != 1) canvas.scale(scale);
    if (rotated) {
      canvas.translate(strokeOffset - rect.left, strokeOffset - rect.top);
      if (content.matrix case final matrix?) {
        canvas.transform(matrix.storage);
      } else {
        canvas.rotate(content.rotateZ);
      }
      canvas.drawParagraph(paragraph, Offset.zero);
    } else {
      canvas.drawParagraph(paragraph, Offset(strokeOffset, strokeOffset));
    }
    paragraph.dispose();
    content.rect = rect;
    return _snapshot(rec, rect.width * scale, rect.height * scale);
  }

  static Rect _calculateRotatedBounds(
    double w,
    double h,
    double rotateZ,
    Matrix4? matrix,
  ) {
    final double cosZ;
    final double cosY;
    final double sinZ;
    if (matrix == null) {
      cosZ = cos(rotateZ);
      sinZ = sin(rotateZ);
      cosY = 1;
    } else {
      cosZ = matrix[5];
      sinZ = matrix[1];
      cosY = matrix[10];
    }

    final wx = w * cosZ * cosY;
    final wy = w * sinZ;
    final hx = -h * sinZ * cosY;
    final hy = h * cosZ;

    final minX = _min4(0.0, wx, hx, wx + hx);
    final maxX = _max4(0.0, wx, hx, wx + hx);
    final minY = _min4(0.0, wy, hy, wy + hy);
    final maxY = _max4(0.0, wy, hy, wy + hy);

    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  @pragma("vm:prefer-inline")
  static double _min4(double a, double b, double c, double d) {
    final ab = a < b ? a : b;
    final cd = c < d ? c : d;
    return ab < cd ? ab : cd;
  }

  @pragma("vm:prefer-inline")
  static double _max4(double a, double b, double c, double d) {
    final ab = a > b ? a : b;
    final cd = c > d ? c : d;
    return ab > cd ? ab : cd;
  }
}

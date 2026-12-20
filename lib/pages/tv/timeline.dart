import 'dart:math' as math;

import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

// The remote player always fills the screen, including on TV boxes and phones.
extension TvProgressVisibility on BtmProgressBehavior {
  bool get visibleOnTv => switch (this) {
    .alwaysShow || .onlyShowFullScreen => true,
    .alwaysHide || .onlyHideFullScreen => false,
  };
}

typedef TvMark = ({double start, double end, Color color});

/// Preserve brief peaks on long videos, even when there are more samples
/// than horizontal pixels. Missing and entirely silent streams have no chart.
List<double> tvPeaks(List<double>? data, {int limit = 1024}) {
  if (data == null || data.length < 2 || limit < 2) return const [];
  final count = math.min(data.length, limit);
  final peaks = List<double>.filled(count, 0);
  double max = 0;
  for (var i = 0; i < data.length; i++) {
    final v = data[i];
    if (!v.isFinite || v <= 0) continue;
    final bucket = i * count ~/ data.length;
    peaks[bucket] = math.max(peaks[bucket], v);
    max = math.max(max, v);
  }
  if (max == 0) return const [];
  for (var i = 0; i < count; i++) {
    peaks[i] /= max;
  }
  return peaks;
}

({double left, double length})? tvMarkBounds(
  double start,
  double end,
  double width,
) {
  if (!start.isFinite ||
      !end.isFinite ||
      !width.isFinite ||
      width <= 0 ||
      end < start ||
      end < 0 ||
      start > 1) {
    return null;
  }
  final from = start.clamp(0.0, 1.0);
  final to = end.clamp(0.0, 1.0);
  final length = ((to - from) * width)
      .clamp(math.min(width, 4.0), width)
      .toDouble();
  return (left: (from * width).clamp(0.0, width - length), length: length);
}

class TvTimeline extends StatefulWidget {
  const TvTimeline({
    super.key,
    required this.position,
    required this.total,
    required this.buffered,
    required this.accent,
    this.marks = const [],
    this.trend,
    this.compact = false,
  });

  final int position, total, buffered;
  final Color accent;
  final List<TvMark> marks;
  final List<double>? trend;
  final bool compact;

  @override
  State<TvTimeline> createState() => _TvTimelineState();
}

class _TvTimelineState extends State<TvTimeline> {
  late List<double> peaks = tvPeaks(widget.trend);

  @override
  void didUpdateWidget(TvTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trend != widget.trend) peaks = tvPeaks(widget.trend);
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final duration = widget.total;
    if (duration <= 0) return const SizedBox.shrink();
    double fraction(int t) => (t / duration).clamp(0.0, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (peaks.isNotEmpty)
          RepaintBoundary(
            child: CustomPaint(
              size: Size.fromHeight(compact ? 15 : 38),
              painter: _Heat(peaks, widget.accent, compact),
            ),
          ),
        CustomPaint(
          size: Size.fromHeight(compact ? 3 : 12),
          painter: _Track(
            fraction(widget.position),
            fraction(widget.buffered),
            widget.accent,
            widget.marks,
            compact,
          ),
        ),
      ],
    );
  }
}

class _Heat extends CustomPainter {
  const _Heat(this.values, this.color, this.compact);
  final List<double> values;
  final Color color;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final dx = size.width / (values.length - 1);
    double y(int i) => size.height - (size.height - 1) * values[i];
    final path = Path()..moveTo(0, y(0));
    for (int i = 1; i < values.length; i++) {
      final mid = (i - .5) * dx;
      path.cubicTo(mid, y(i - 1), mid, y(i), i * dx, y(i));
    }
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = compact ? .8 : 1.25;
    if (compact) {
      canvas.drawPath(
        path,
        outline
          ..color = Colors.black45
          ..strokeWidth = 2,
      );
      outline.strokeWidth = .8;
    }
    canvas.drawPath(
      path,
      outline..color = color.withValues(alpha: compact ? .70 : .96),
    );
    path
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: compact ? .48 : .78),
            color.withValues(alpha: compact ? .13 : .18),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_Heat old) =>
      old.values != values || old.color != color || old.compact != compact;
}

class _Track extends CustomPainter {
  const _Track(this.at, this.buffer, this.color, this.marks, this.compact);
  final double at, buffer;
  final Color color;
  final List<TvMark> marks;
  final bool compact;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = size.width, center = size.height / 2;
    final h = compact ? size.height : 5.0;
    final paint = Paint();
    void bar(double to, Color fill) {
      canvas.drawRect(
        Rect.fromLTWH(0, center - h / 2, width * to, h),
        paint..color = fill,
      );
    }

    bar(1, compact ? Colors.black45 : Colors.white24);
    if (buffer > at) bar(buffer, Colors.white38);
    bar(at, color);
    for (final m in marks) {
      final bounds = tvMarkBounds(m.start, m.end, width);
      if (bounds == null) continue;
      final (:left, :length) = bounds;
      final thickness = compact ? h : 9.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            left,
            center - thickness / 2,
            length,
            thickness,
          ),
          Radius.circular(compact ? 0 : 2),
        ),
        paint..color = m.color,
      );
    }
    if (!compact) {
      final r = math.min(center, width / 2);
      canvas.drawCircle(
        Offset((at * width).clamp(r, width - r), center),
        r,
        paint..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_Track old) =>
      old.at != at ||
      old.buffer != buffer ||
      old.color != color ||
      old.compact != compact ||
      !listEquals(marks, old.marks);
}

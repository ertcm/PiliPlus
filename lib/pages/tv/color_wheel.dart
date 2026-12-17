import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

String tvColorHex(Color value) =>
    '#${value.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

Offset tvWheelPoint(HSVColor color) =>
    Offset.fromDirection(color.hue * math.pi / 180, color.saturation);

HSVColor tvWheelColor(Offset point, HSVColor previous) {
  final hue = point.distance < .0001
      ? previous.hue
      : (point.direction * 180 / math.pi) % 360;
  return HSVColor.fromAHSV(
    1,
    hue,
    point.distance.clamp(0.0, 1.0),
    previous.value,
  );
}

class TvColorWheel extends StatefulWidget {
  const TvColorWheel({super.key, required this.initial, required this.input});
  final Color initial;
  final Future<Color?> Function(BuildContext, Color) input;

  @override
  State<TvColorWheel> createState() => _TvColorWheelState();
}

class _TvColorWheelState extends State<TvColorWheel> {
  late HSVColor hsv = HSVColor.fromColor(widget.initial);
  // -1 captures both axes on the wheel. OK transfers focus to the controls.
  int focus = -1;
  static const diameter = 268.0;
  bool fine = false;

  void _point(Offset point) => setState(() {
    hsv = tvWheelColor(point, hsv);
    focus = -1;
  });

  void _touch(Offset position) =>
      _point(position / (diameter / 2) - const Offset(1, 1));

  Future<void> _choose(int row) async {
    switch (row) {
      case 0:
        setState(() => focus = -1);
      case 1:
        setState(() => focus = 3);
      case 2:
        final color = await widget.input(context, hsv.toColor());
        if (mounted && color != null) {
          setState(() {
            hsv = HSVColor.fromColor(color);
            focus = 3;
          });
        }
      case 3:
        Navigator.pop(context, hsv.toColor().toARGB32());
    }
  }

  void _key(TvKey key) {
    if (key == TvKey.back) {
      Navigator.pop(context);
      return;
    }
    if (key == TvKey.menu) {
      setState(() => fine = !fine);
      return;
    }
    if (key == TvKey.ok) {
      if (focus < 0) {
        setState(() => focus = 1);
      } else {
        _choose(focus);
      }
      return;
    }
    final dx = key == TvKey.left
        ? -1.0
        : key == TvKey.right
        ? 1.0
        : 0.0;
    final dy = key == TvKey.up
        ? -1.0
        : key == TvKey.down
        ? 1.0
        : 0.0;
    if (dx == 0 && dy == 0) return;
    if (focus == -1) {
      _point(tvWheelPoint(hsv) + Offset(dx, dy) * (fine ? .01 : .05));
    } else if (dy != 0) {
      setState(() => focus = (focus + dy.toInt()).clamp(0, 3));
    } else if (focus == 1) {
      setState(
        () => hsv = hsv.withValue(
          ((hsv.value * 100).round() + dx * (fine ? 1 : 5)).clamp(0, 100) / 100,
        ),
      );
    } else if (dx < 0) {
      _choose(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = hsv.toColor();
    final accent = tvAccent(context);
    final point = tvWheelPoint(hsv) * (diameter / 2);
    final fg = ThemeData.estimateBrightnessForColor(color) == Brightness.light
        ? ink
        : Colors.white;
    return Remote(
      onKey: _key,
      child: TvStage(
        child: Center(
          child: Container(
            width: 686,
            padding: const EdgeInsets.all(26),
            decoration: tvPanel(context).copyWith(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '自定义颜色',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      fine ? '精细调整' : '快速调整',
                      style: TextStyle(fontSize: 14, color: accent),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          width: 2,
                          color: focus == -1 ? accent : Colors.white12,
                        ),
                      ),
                      child: GestureDetector(
                        onTapDown: (event) => _touch(event.localPosition),
                        onPanUpdate: (event) => _touch(event.localPosition),
                        child: SizedBox.square(
                          dimension: diameter,
                          child: Stack(
                            clipBehavior: Clip.none,
                            fit: StackFit.expand,
                            children: [
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: SweepGradient(
                                    colors: [
                                      Color(0xffff0000),
                                      Color(0xffffff00),
                                      Color(0xff00ff00),
                                      Color(0xff00ffff),
                                      Color(0xff0000ff),
                                      Color(0xffff00ff),
                                      Color(0xffff0000),
                                    ],
                                  ),
                                ),
                              ),
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [Colors.white, Color(0x00ffffff)],
                                  ),
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(
                                    alpha: 1 - hsv.value,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: diameter / 2 + point.dx - 10,
                                top: diameter / 2 + point.dy - 10,
                                child: Container(
                                  key: const ValueKey('tv-wheel-pointer'),
                                  width: 20,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: color,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 3,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Colors.black87,
                                        blurRadius: 5,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 34),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            height: 64,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  tvColorHex(color),
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 21,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Spacer(),
                                Icon(
                                  Icons.play_circle_rounded,
                                  color: fg,
                                  size: 32,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final (i, title) in [
                            '调整色球',
                            '亮度',
                            '输入颜色值',
                            '应用颜色',
                          ].indexed)
                            GestureDetector(
                              onTap: () => _choose(i),
                              child: Container(
                                height: 46,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                margin: const EdgeInsets.only(top: 7),
                                decoration: BoxDecoration(
                                  color: focus == i
                                      ? accent
                                      : Colors.white.withValues(alpha: .06),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      title,
                                      style: TextStyle(
                                        color: focus == i ? ink : Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (i == 1) ...[
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (_, size) {
                                            void brightness(double x) =>
                                                setState(() {
                                                  focus = 1;
                                                  hsv = hsv.withValue(
                                                    (x / size.maxWidth).clamp(
                                                      0.0,
                                                      1.0,
                                                    ),
                                                  );
                                                });
                                            return GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTapDown: (e) => brightness(
                                                e.localPosition.dx,
                                              ),
                                              onHorizontalDragUpdate: (e) =>
                                                  brightness(
                                                    e.localPosition.dx,
                                                  ),
                                              child: Center(
                                                child: Container(
                                                  height: 10,
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      colors: [
                                                        Colors.black,
                                                        hsv
                                                            .withValue(1)
                                                            .toColor(),
                                                      ],
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  child: Align(
                                                    alignment: Alignment(
                                                      hsv.value * 2 - 1,
                                                      0,
                                                    ),
                                                    child: Container(
                                                      width: 6,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        '${(hsv.value * 100).round()}%',
                                        style: TextStyle(
                                          color: focus == i
                                              ? ink
                                              : Colors.white,
                                        ),
                                      ),
                                    ] else ...[
                                      const Spacer(),
                                      Icon(
                                        i == 3
                                            ? Icons.check_rounded
                                            : Icons.chevron_right,
                                        color: focus == i ? ink : soft,
                                        size: 20,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Center(
                  child: Text(
                    focus == -1
                        ? '方向键移动色球     确认 调亮度     菜单 切换精度     返回 取消'
                        : '↑ ↓ 选择     ← → 调亮度     确认 执行     菜单 切换精度     返回 取消',
                    style: const TextStyle(fontSize: 14, color: soft),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

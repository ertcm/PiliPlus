import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const canvas = Color(0xff0b0e14);
const surface = Color(0xff1a1e27);
const soft = Color(0xffa7afbf);
const ink = Color(0xff0a1016);

abstract final class TvLook {
  static int mode = 0;
  static double font = 1;
  static double scale = 1;
  static int images = 1;
  static bool get light => mode == 1;
  static Color get text => light ? ink : Colors.white;
  static Color get hint => light ? const Color(0xff47556b) : soft;
  static Color get base => light
      ? const Color(0xfff2f5fa)
      : mode == 2
      ? Colors.black
      : canvas;
  static Color get card => light
      ? Colors.white
      : mode == 2
      ? const Color(0xff101010)
      : surface;
}

/// Reserve the first title line and the byline before sizing the banner.
({double height, int lines}) tvShowcaseFit(
  double viewport,
  double cardWidth,
) {
  final available = viewport - 56 - cardWidth * 9 / 16;
  final minimum = 18 + 36 * TvLook.font;
  final height = math
      .min(viewport * .50, available - minimum)
      .clamp(114.0, 336.0);
  return (
    height: height,
    lines: available - height >= minimum + 20 * TvLook.font ? 2 : 1,
  );
}

String? tvPublishedDate(int? seconds) {
  if (seconds == null || seconds <= 0 || seconds > 253402300799) return null;
  final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  return date.toIso8601String().substring(0, 10);
}

class TvByline extends StatelessWidget {
  const TvByline(
    this.author,
    this.published, {
    super.key,
    this.featured = false,
  });
  final String? author;
  final int? published;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: featured ? 14 : 12.5,
      height: 1.22,
      color: featured ? Colors.white70 : TvLook.hint,
    );
    final name = author?.trim() ?? '';
    return LayoutBuilder(
      builder: (_, bounds) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (name.isNotEmpty)
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          if (tvPublishedDate(published) case final date?) ...[
            if (name.isNotEmpty) const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: bounds.maxWidth * (name.isEmpty ? 1 : .56),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(date, style: style, maxLines: 1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Color tvLabelAccent(BuildContext context) {
  final base = tvAccent(context);
  if (!TvLook.light) return base;
  return HSLColor.fromColor(base).withLightness(.32).toColor();
}

Color tvAccent(BuildContext context) {
  final hsl = HSLColor.fromColor(ColorScheme.of(context).primary);
  return hsl.withLightness(hsl.lightness.clamp(.65, .78)).toColor();
}

BoxDecoration tvPanel(BuildContext context) => BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [
      Color.lerp(canvas, tvAccent(context), .12)!,
      const Color(0xff11151d),
      canvas,
    ],
    stops: const [0, .46, 1],
  ),
  border: const Border(left: BorderSide(color: Colors.white12)),
);

class TvBackdrop extends StatelessWidget {
  const TvBackdrop({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(-.75, -1.4),
        radius: 1.65,
        colors: TvLook.mode == 2
            ? [Colors.black, Colors.black]
            : [Color.lerp(TvLook.base, tvAccent(context), .155)!, TvLook.base],
      ),
    ),
    child: child,
  );
}

class TvRailIdentity extends StatelessWidget {
  const TvRailIdentity({super.key, required this.face, required this.onTap});
  final String? face;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const logo = CustomPaint(size: Size.square(35), painter: TvMarkPainter());
    final url = face?.trim() ?? '';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 65,
        height: 60,
        child: Center(
          child: url.isEmpty
              ? logo
              : SizedBox.square(
                  dimension: 38,
                  child: ClipOval(
                    child: Image(
                      image: ResizeImage(
                        TvCover.provider(url),
                        width: 144,
                        height: 144,
                        policy: ResizeImagePolicy.fit,
                      ),
                      fit: BoxFit.cover,
                      semanticLabel: '我的',
                      frameBuilder: (_, child, frame, _) =>
                          frame == null ? logo : child,
                      errorBuilder: (_, _, _) => logo,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class TvMarkPainter extends CustomPainter {
  const TvMarkPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 75)
      ..translate(-16, -16)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(16, 16, 75, 75),
          const Radius.circular(20),
        ),
        Paint()..color = const Color(0xff101b35),
      );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xfff3faff);
    canvas.drawPath(
      Path()
        ..moveTo(41, 31)
        ..lineTo(50, 40)
        ..lineTo(62, 28),
      stroke,
    );
    final body = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(35, 37)
      ..lineTo(69, 37)
      ..quadraticBezierTo(80, 37, 80, 48)
      ..lineTo(80, 57)
      ..lineTo(72, 57)
      ..quadraticBezierTo(65, 57, 65, 64)
      ..lineTo(65, 65)
      ..lineTo(64, 65)
      ..quadraticBezierTo(57, 65, 57, 72)
      ..lineTo(57, 76)
      ..lineTo(35, 76)
      ..quadraticBezierTo(24, 76, 24, 65)
      ..lineTo(24, 48)
      ..quadraticBezierTo(24, 37, 35, 37)
      ..close()
      ..moveTo(45, 48)
      ..quadraticBezierTo(42, 46, 42, 50)
      ..lineTo(42, 63)
      ..quadraticBezierTo(42, 67, 45, 65)
      ..lineTo(57, 58)
      ..quadraticBezierTo(60, 56.5, 57, 55)
      ..close();
    canvas
      ..drawPath(
        body,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff70ffe3), Color(0xff38aeff)],
          ).createShader(const Rect.fromLTRB(33, 37, 76, 78)),
      )
      ..drawPath(
        Path()
          ..moveTo(72, 64)
          ..lineTo(72, 80)
          ..moveTo(64, 72)
          ..lineTo(80, 72),
        stroke
          ..strokeWidth = 7
          ..color = const Color(0xffffdb65),
      );
  }

  @override
  bool shouldRepaint(TvMarkPainter oldDelegate) => false;
}

class TvBrand extends StatelessWidget {
  const TvBrand({super.key});
  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'PiliPlus',
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w900,
            letterSpacing: -1.05,
            height: 1,
          ),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Text(
            'TV',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 12,
              color: ink,
              height: 1.12,
            ),
          ),
        ),
      ],
    );
  }
}

enum TvKey {
  left,
  right,
  up,
  down,
  ok,
  menu,
  back,
  play,
  pause,
  toggle,
  next,
  previous,
}

TvKey? tvKey(LogicalKeyboardKey key) => switch (key) {
  LogicalKeyboardKey.arrowUp => .up,
  LogicalKeyboardKey.arrowDown => .down,
  LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.mediaRewind => .left,
  LogicalKeyboardKey.arrowRight ||
  LogicalKeyboardKey.mediaFastForward => .right,
  LogicalKeyboardKey.select ||
  LogicalKeyboardKey.enter ||
  LogicalKeyboardKey.numpadEnter ||
  LogicalKeyboardKey.gameButtonA ||
  LogicalKeyboardKey.space => .ok,
  LogicalKeyboardKey.contextMenu || LogicalKeyboardKey.keyM => .menu,
  LogicalKeyboardKey.goBack ||
  LogicalKeyboardKey.gameButtonB ||
  LogicalKeyboardKey.escape => .back,
  LogicalKeyboardKey.mediaPlay => .play,
  LogicalKeyboardKey.mediaPause => .pause,
  LogicalKeyboardKey.mediaPlayPause => .toggle,
  LogicalKeyboardKey.mediaTrackNext => .next,
  LogicalKeyboardKey.mediaTrackPrevious => .previous,
  _ => null,
};

/// One focus owner per TV route. Lazy grids can recycle every item off screen
/// without losing the selection or transferring focus to an offstage route.
class Remote extends StatefulWidget {
  const Remote({
    super.key,
    required this.onKey,
    required this.child,
    this.onHold,
    this.onRepeat,
    this.onRelease,
  });
  final VoidCallback? onRelease;
  final ValueChanged<TvKey>? onRepeat;
  final ValueChanged<TvKey> onKey;
  final Widget child;
  final VoidCallback? onHold;

  @override
  State<Remote> createState() => _RemoteState();
}

class _RemoteState extends State<Remote> {
  Timer? hold, _repeat;
  TvKey? _direction;
  void _release() {
    _repeat?.cancel();
    _repeat = null;
    if (_direction == null) return;
    _direction = null;
    widget.onRelease?.call();
  }

  // Some remotes send only down and up, others repeat dozens of times
  // per second. Drive held seek from one clock on both kinds of remote.
  void _startRepeating(TvKey key) {
    _direction = key;
    void tick() {
      if (!mounted ||
          widget.onRepeat == null ||
          _direction != key ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        _release();
        return;
      }
      widget.onRepeat!(key);
    }

    _repeat = Timer(const Duration(milliseconds: 400), () {
      _repeat = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => tick(),
      );
      tick();
    });
  }

  @override
  void dispose() {
    hold?.cancel();
    _repeat?.cancel();
    super.dispose();
  }

  void _cancel() {
    _release();
    hold?.cancel();
    hold = null;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) {
        _cancel();
        widget.onKey(.back);
      }
    },
    child: Focus(
      autofocus: true,
      onFocusChange: (focused) {
        if (!focused) _cancel();
      },
      descendantsAreFocusable: false,
      onKeyEvent: (_, event) {
        final key = tvKey(event.logicalKey);
        if (key == null) return KeyEventResult.ignored;
        if (key == _direction) {
          if (event is KeyUpEvent) _release();
          return KeyEventResult.handled;
        }
        if (event is KeyRepeatEvent &&
            widget.onRepeat != null &&
            (key == TvKey.left || key == TvKey.right)) {
          return KeyEventResult.handled;
        }
        if (key == TvKey.ok && widget.onHold != null) {
          if (event is KeyDownEvent) {
            _cancel();
            hold = Timer(const Duration(milliseconds: 580), widget.onHold!);
          } else if (event is KeyUpEvent && hold?.isActive == true) {
            _cancel();
            widget.onKey(.ok);
          }
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent ||
            event is KeyRepeatEvent &&
                const {
                  TvKey.left,
                  TvKey.right,
                  TvKey.up,
                  TvKey.down,
                }.contains(key)) {
          _cancel();
          if (event is KeyDownEvent &&
              widget.onRepeat != null &&
              (key == TvKey.left || key == TvKey.right)) {
            _startRepeating(key);
          }
          widget.onKey(key);
        }
        return KeyEventResult.handled;
      },
      child: widget.child,
    ),
  );
}

/// Keep controls at reading distance, including on TVs with unusual density.
class TvStage extends StatelessWidget {
  const TvStage({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final themed =
          context.findAncestorWidgetOfExactType<TvBackdrop>() != null;
      final scale =
          math.min(size.maxWidth / 1024, size.maxHeight / 504) *
          (themed ? TvLook.scale : 1);
      if (scale <= 0) return const SizedBox.shrink();
      return FittedBox(
        child: SizedBox(
          width: size.maxWidth / scale,
          height: size.maxHeight / scale,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(TvLook.font)),
            child: DefaultTextStyle(
              style: TextStyle(
                color: themed ? TvLook.text : Colors.white,
                fontSize: 16,
                height: 1.22,
              ),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

class TvButton extends StatelessWidget {
  const TvButton(
    this.title, {
    super.key,
    required this.focused,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.color = surface,
    this.size = 15,
  });
  final String title;
  final IconData? icon;
  final VoidCallback onTap;
  final bool focused, selected;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final foreground = focused
        ? ink
        : selected
        ? accent
        : Colors.white;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: focused
              ? accent
              : selected
              ? accent.withValues(alpha: .14)
              : color,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 7),
            ],
            Text(
              title,
              style: TextStyle(
                fontSize: size,
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TvCover extends StatelessWidget {
  static ImageProvider Function(String)? cached;
  static ImageProvider provider(String src) {
    if (cached != null &&
        Uri.tryParse(src)?.host.endsWith('.hdslb.com') == true) {
      return cached!(src);
    }
    return NetworkImage(
      src,
      headers: const {'referer': 'https://www.bilibili.com/'},
    );
  }

  const TvCover(
    this.url, {
    super.key,
    this.portrait = false,
    this.featured = false,
    this.avatar = false,
  });
  final String? url;
  final bool portrait, featured, avatar;
  @override
  Widget build(BuildContext context) {
    var src = url ?? '';
    if (src.startsWith('//')) src = 'https:$src';
    src = src.replaceFirst('http://', 'https://');
    const placeholder = ColoredBox(
      color: surface,
      child: Center(child: Icon(Icons.live_tv_rounded, color: soft, size: 34)),
    );
    if (!src.startsWith('https://')) return placeholder;
    if ((Uri.tryParse(src)?.host.endsWith('.hdslb.com') ?? false) &&
        !src.contains('@') &&
        !src.contains('?')) {
      src += TvLook.images == 0 && !avatar
          ? (portrait
                ? '@300w_400h_1c.webp'
                : featured
                ? '@800w_450h_1c.webp'
                : '@400w_225h_1c.webp')
          : TvLook.images == 2 && !avatar
          ? (portrait
                ? '@720w_960h_1c.webp'
                : featured
                ? '@1920w_1080h_1c.webp'
                : '@960w_540h_1c.webp')
          : avatar
          ? '@240w_240h_1c.webp'
          : featured
          ? '@1280w_720h_1c.webp'
          : portrait
          ? '@480w_640h_1c.webp'
          : '@640w_360h_1c.webp';
    }
    final width = avatar
        ? 240
        : switch (TvLook.images) {
            0 =>
              featured
                  ? 800
                  : portrait
                  ? 300
                  : 400,
            2 =>
              featured
                  ? 1920
                  : portrait
                  ? 720
                  : 960,
            _ =>
              featured
                  ? 1280
                  : portrait
                  ? 480
                  : 640,
          };
    return Image(
      image: ResizeImage(
        provider(src),
        width: width,
        height: width * 2,
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      frameBuilder: (_, image, frame, _) => frame == null ? placeholder : image,
    );
  }
}

void revealRow(
  ScrollController controller,
  int row,
  double extent, {
  double padding = 0,
  double start = 0,
}) {
  if (!controller.hasClients || !controller.position.hasContentDimensions) {
    return;
  }
  final p = controller.position;
  final top = start + row * extent;
  final end = top + extent + padding * 2 - p.viewportDimension;
  final offset = top < p.pixels
      ? top
      : end > p.pixels
      ? end
      : p.pixels;
  if (offset != p.pixels) {
    controller.animateTo(
      offset.clamp(0.0, p.maxScrollExtent),
      duration: const Duration(milliseconds: 155),
      curve: Curves.easeOutCubic,
    );
  }
}

Future<int?> chooseTv(
  BuildContext context,
  String title,
  List<String> options, {
  int initial = 0,
  Widget Function(int, TextStyle)? label,
}) {
  if (options.isEmpty) return Future.value();
  return showDialog<int>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _Choices(title, options, initial, label),
  );
}

class _Choices extends StatefulWidget {
  const _Choices(this.title, this.options, this.initial, this.label);
  final Widget Function(int, TextStyle)? label;
  final String title;
  final List<String> options;
  final int initial;
  @override
  State<_Choices> createState() => _ChoicesState();
}

class _ChoicesState extends State<_Choices> {
  late int index = widget.initial.clamp(0, widget.options.length - 1);
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => revealRow(scroll, index, 54),
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void key(TvKey key) {
    if (key == TvKey.back || key == TvKey.left) {
      Navigator.pop(context);
    } else if (key == TvKey.ok) {
      Navigator.pop(context, index);
    } else if (key == TvKey.down || key == TvKey.up) {
      setState(
        () => index = (index + (key == TvKey.up ? -1 : 1)).clamp(
          0,
          widget.options.length - 1,
        ),
      );
      revealRow(scroll, index, 54);
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: key,
    child: TvStage(
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          decoration: tvPanel(context),
          width: 390,
          padding: const EdgeInsets.fromLTRB(26, 32, 26, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 23,
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: 54,
                  itemCount: widget.options.length,
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => Navigator.pop(context, i),
                    child: Container(
                      alignment: Alignment.centerLeft,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: i == index
                            ? tvAccent(context)
                            : Colors.white.withValues(alpha: .06),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child:
                          widget.label?.call(
                            i,
                            TextStyle(
                              color: i == index ? ink : Colors.white,
                              fontSize: 15,
                            ),
                          ) ??
                          Text(
                            widget.options[i],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: i == index ? ink : Colors.white,
                              fontSize: 15,
                            ),
                          ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              const Text(
                '↑ ↓ 选择       确认 应用       返回 关闭',
                style: TextStyle(fontSize: 13, color: soft),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

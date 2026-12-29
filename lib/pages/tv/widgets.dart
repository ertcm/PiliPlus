import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/interface_profile.dart';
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
  static TvInterfaceProfile profile = const TvInterfaceProfile();
  static int interfaceMode = 0;
  static final _budget = TvImageBudget(PaintingBinding.instance.imageCache);

  static bool get compact => profile.compact(interfaceMode);
  static String get interfaceLabel => compact ? '精简' : '标准';
  static void applyInterface(int choice) {
    interfaceMode = choice >= 0 && choice < TvInterfaceProfile.choices.length
        ? choice
        : 0;
    _budget.apply(compact: compact);
  }

  static bool reducedMotion(BuildContext context) =>
      compact || MediaQuery.disableAnimationsOf(context);
  static Duration motion(BuildContext context, int milliseconds) =>
      reducedMotion(context)
      ? Duration.zero
      : Duration(milliseconds: milliseconds);

  static int quality(int preference) =>
      preference >= 0 && preference <= 2 ? preference : (compact ? 0 : 1);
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
      .clamp(96.0, 336.0);
  return (
    height: height,
    lines: available - height >= minimum + 20 * TvLook.font ? 2 : 1,
  );
}

String? tvHistoryStamp(int? seconds, {DateTime? now}) {
  if (seconds == null || seconds <= 0 || seconds > 253402300799) return null;
  final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final today = now ?? DateTime.now();
  // Calendar dates (including the night a clock changes) are unambiguous.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  String pad(int n) => n.toString().padLeft(2, '0');
  if (days == 0 || days == 1) {
    final time = '${pad(date.hour)}:${pad(date.minute)}';
    return days == 0 ? '今天 $time' : '昨天 $time';
  }
  final day = '${pad(date.month)}-${pad(date.day)}';
  return today.year == date.year ? day : '${date.year}-$day';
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

/// Only the clock rebuilds on the minute. Hidden routes and background
/// activities stop scheduling work until they can be seen again.
class TvSystemClock extends StatefulWidget {
  const TvSystemClock({super.key, this.style});
  final TextStyle? style;

  @override
  State<TvSystemClock> createState() => _TvSystemClockState();
}

class _TvSystemClockState extends State<TvSystemClock>
    with WidgetsBindingObserver {
  Timer? _tick;
  late DateTime _now;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _read();
  }

  void _read() {
    _tick?.cancel();
    _now = DateTime.now();
    if (!_visible ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _tick = Timer(
      Duration(milliseconds: 60000 - _now.second * 1000 - _now.millisecond),
      () {
        if (mounted) setState(_read);
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == .resumed) {
      setState(_read);
    } else {
      _tick?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}',
    style: widget.style,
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
                        width: TvLook.compact ? 88 : 144,
                        height: TvLook.compact ? 88 : 144,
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
  LogicalKeyboardKey.mediaTrackNext || LogicalKeyboardKey.pageDown => .next,
  LogicalKeyboardKey.mediaTrackPrevious ||
  LogicalKeyboardKey.pageUp => .previous,
  _ => null,
};

/// One focus owner per TV route. Lazy grids can recycle every item off screen
/// without losing the selection or transferring focus to an offstage route.
class Remote extends StatefulWidget {
  const Remote({
    super.key,
    required this.onKey,
    required this.child,
    this.onMenuHold,
    this.onHold,
    this.onRepeat,
    this.onRelease,
  });
  final VoidCallback? onRelease;
  final ValueChanged<TvKey>? onRepeat;
  final ValueChanged<TvKey> onKey;
  final Widget child;
  final VoidCallback? onHold;
  final VoidCallback? onMenuHold;

  @override
  State<Remote> createState() => _RemoteState();
}

class _RemoteState extends State<Remote> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android need not send a matching key-up when a system overlay takes focus.
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _cancel();
  }

  bool _foreground = true;
  bool get _active =>
      mounted && _foreground && ModalRoute.isCurrentOf(context) != false;

  Timer? hold, _repeat;
  TvKey? _held;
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
      if (!_active || widget.onRepeat == null || _direction != key) {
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
    WidgetsBinding.instance.removeObserver(this);
    hold?.cancel();
    _repeat?.cancel();
    super.dispose();
  }

  void _cancel() {
    _release();
    hold?.cancel();
    hold = null;
    _held = null;
  }

  void _fireHold(TvKey key) {
    if (!_active || _held != key || hold == null) return;
    hold!.cancel();
    hold = null;
    (key == TvKey.ok ? widget.onHold : widget.onMenuHold)?.call();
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
        if (!_active || event.synthesized) {
          _cancel();
          return KeyEventResult.handled;
        }
        if (key == _direction) {
          if (event is KeyUpEvent) _release();
          return KeyEventResult.handled;
        }
        if (event is KeyRepeatEvent &&
            widget.onRepeat != null &&
            (key == TvKey.left || key == TvKey.right)) {
          return KeyEventResult.handled;
        }
        if (event is KeyUpEvent && _held == key) {
          final tap = hold?.isActive == true;
          _cancel();
          if (tap) widget.onKey(key);
          return KeyEventResult.handled;
        }
        final holdAction = switch (key) {
          TvKey.ok => widget.onHold,
          TvKey.menu => widget.onMenuHold,
          _ => null,
        };
        if (holdAction != null) {
          if (event is KeyDownEvent) {
            _cancel();
            _held = key;
            hold = Timer(
              const Duration(milliseconds: 580),
              () => _fireHold(key),
            );
          } else if (key == TvKey.menu && event is KeyRepeatEvent) {
            // Android can deliver a MENU repeat and UP before our fallback
            // timer expires. Consume that hold once, without a tap on UP.
            _fireHold(key);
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
    final light =
        TvLook.light &&
        context.findAncestorWidgetOfExactType<TvBackdrop>() != null;
    final foreground = focused
        ? ink
        : selected
        ? light
              ? tvLabelAccent(context)
              : accent
        : light && color == surface
        ? TvLook.text
        : Colors.white;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: TvLook.motion(context, 110),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: focused
              ? accent
              : selected
              ? accent.withValues(alpha: .14)
              : light && color == surface
              ? TvLook.card
              : color,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: size,
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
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
    this.localPath,
  });
  final String? url;
  // Only supplied by the local download index, never by a remote URL.
  final String? localPath;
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
    if (localPath case final path?) {
      final limit = featured ? (TvLook.compact ? 800 : 960) : 400;
      return Image(
        image: ResizeImage(
          FileImage(File(path)),
          width: limit,
          height: limit,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => TvCover(
          url,
          featured: featured,
          avatar: avatar,
          portrait: portrait,
        ),
        frameBuilder: (_, image, frame, _) =>
            frame == null ? placeholder : image,
      );
    }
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
          ? (TvLook.compact ? '@128w_128h_1c.webp' : '@240w_240h_1c.webp')
          : featured
          ? '@1280w_720h_1c.webp'
          : portrait
          ? '@480w_640h_1c.webp'
          : '@640w_360h_1c.webp';
    }
    final width = avatar
        ? (TvLook.compact ? 128 : 240)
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
  if (controller.positions.length != 1 ||
      !controller.position.hasContentDimensions ||
      extent <= 0 ||
      row < 0) {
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
  tvRevealOffset(controller, offset);
}

/// A second directional input can reverse a pending animation. Stop the old
/// target even when the newly selected row is already inside the viewport.
void tvRevealOffset(
  ScrollController controller,
  double offset, {
  int ms = 155,
}) {
  if (controller.positions.length != 1) return;
  tvRevealPosition(controller.position, offset, ms: ms);
}

void tvRevealPosition(ScrollPosition p, double offset, {int ms = 155}) {
  if (!p.hasContentDimensions || !offset.isFinite) return;
  final target = offset.clamp(p.minScrollExtent, p.maxScrollExtent);
  final pending = p.isScrollingNotifier.value;
  if (target == p.pixels && !pending) return;
  if (TvLook.compact ||
      pending ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations ||
      (target - p.pixels).abs() >= p.viewportDimension) {
    p.jumpTo(target);
  } else {
    p.animateTo(
      target,
      duration: Duration(milliseconds: ms),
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
  return chooseTvIndexed(
    context,
    title,
    options.length,
    (i) => options[i],
    initial: initial,
    label: label,
  );
}

const double tvChoicePanelWidth = 390;

typedef TvChoiceJump = ({int index, String title});

/// A long list can have thousands of rows. Build labels only for the visible
/// portion, and place the initial selection in view before animating movement.
Future<int?> chooseTvIndexed(
  BuildContext context,
  String title,
  int count,
  String Function(int) textAt, {
  int initial = 0,
  Widget Function(int, TextStyle)? label,
  List<TvChoiceJump> jumps = const [],
  String jumpTitle = "按时间定位",
}) {
  if (count <= 0) return Future.value();
  return showDialog<int>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) =>
        _Choices(title, count, textAt, initial, label, jumps, jumpTitle),
  );
}

class _Choices extends StatefulWidget {
  const _Choices(
    this.title,
    this.count,
    this.textAt,
    this.initial,
    this.label,
    this.jumps,
    this.jumpTitle,
  );
  final String jumpTitle;
  final Widget Function(int, TextStyle)? label;
  final String title;
  final int count;
  final String Function(int) textAt;
  final List<TvChoiceJump> jumps;
  final int initial;
  @override
  State<_Choices> createState() => _ChoicesState();
}

class _ChoicesState extends State<_Choices> {
  late int index = widget.initial.clamp(0, widget.count - 1);
  late final scroll = ScrollController(
    initialScrollOffset: math.max(0.0, (index - 3) * 54.0),
  );
  bool _jumping = false;

  void _center() {
    if (!mounted ||
        !scroll.hasClients ||
        !scroll.position.hasContentDimensions) {
      return;
    }
    final p = scroll.position;
    final offset = ((index + .5) * 54 - p.viewportDimension / 2).clamp(
      0.0,
      p.maxScrollExtent,
    );
    if ((offset - p.pixels).abs() > 0.5) scroll.jumpTo(offset);
  }

  Future<void> _jump() async {
    if (_closing || _jumping || widget.jumps.length < 2) return;
    _jumping = true;
    try {
      final group = widget.jumps.lastIndexWhere((g) => g.index <= index);
      final target = await chooseTv(context, widget.jumpTitle, [
        for (final g in widget.jumps) g.title,
      ], initial: math.max(0, group));
      if (!mounted || target == null || _closing) return;
      setState(
        () => index = widget.jumps[target].index.clamp(0, widget.count - 1),
      );
      _center();
    } finally {
      _jumping = false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _center(),
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  bool _closing = false;
  bool get _paged => widget.count > 7;
  void _finish([int? value]) {
    if (_closing || ModalRoute.isCurrentOf(context) != true) return;
    _closing = true;
    Navigator.pop(context, value);
  }

  void key(TvKey key) {
    if (_closing || _jumping) return;
    if (key == TvKey.menu && widget.jumps.length > 1) {
      _jump();
      return;
    }
    if (key == TvKey.back || key == TvKey.left && !_paged) {
      _finish();
      return;
    }
    if (key == TvKey.ok) {
      _finish(index);
      return;
    }
    final jump = scroll.hasClients
        ? math.max(1, (scroll.position.viewportDimension / 54).floor())
        : 6;
    final delta = switch (key) {
      TvKey.up => -1,
      TvKey.down => 1,
      TvKey.left || TvKey.previous when _paged => -jump,
      TvKey.right || TvKey.next when _paged => jump,
      _ => 0,
    };
    if (delta == 0) return;
    final next = (index + delta).clamp(0, widget.count - 1);
    if (next != index) setState(() => index = next);
    revealRow(scroll, index, 54);
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: key,
    onHold: widget.jumps.length > 1 ? _jump : null,
    child: TvStage(
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          decoration: tvPanel(context),
          width: tvChoicePanelWidth,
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
                  itemCount: widget.count,
                  itemBuilder: (_, i) => GestureDetector(
                    onTap: () => _finish(i),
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
                            widget.textAt(i),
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
              if (widget.jumps.length > 1) ...[
                const SizedBox(height: 7),
                GestureDetector(
                  onTap: _jump,
                  child: Text(
                    '菜单 / 长按确认  ·  ${widget.jumpTitle}',
                    style: TextStyle(color: tvAccent(context), fontSize: 14),
                  ),
                ),
              ],
              const SizedBox(height: 13),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _paged
                      ? '${index + 1} / ${widget.count}     ↑↓ 选择   ←→ 翻页   确认 应用   返回 关闭'
                      : '↑ ↓ 选择       确认 应用       返回 关闭',
                  style: const TextStyle(fontSize: 13, color: soft),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

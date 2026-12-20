import 'dart:async';

import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

typedef TvTouchSample = ({int source, int position, int duration});
typedef TvTouchBoost = ({double speed, VoidCallback restore});

class TvTouch extends StatefulWidget {
  const TvTouch({
    super.key,
    required this.sample,
    required this.jump,
    required this.boost,
    required this.live,
    required this.toggle,
    required this.play,
    required this.seek,
    required this.child,
  });
  final TvTouchSample? Function() sample;
  final TvTouchBoost? Function() boost;
  final ValueChanged<int> jump;
  final bool live;
  final VoidCallback toggle, play;
  final ValueChanged<int> seek;
  final Widget child;
  @override
  State<TvTouch> createState() => _TvTouchState();
}

enum _Drag { idle, volume, brightness, seek, zoom }

class _TvTouchState extends State<TvTouch> with WidgetsBindingObserver {
  _Drag mode = .idle;
  Offset start = Offset.zero;
  double zoom = 1, initialZoom = 1, doubleX = 0;
  double? initialBrightness, initialVolume;
  int? target, origin;
  int generation = 0;
  bool adjusted = false, locked = false, showLock = false;
  String? message;
  Timer? timer;
  void _label(String text) {
    if (!mounted) return;
    setState(() => message = text);
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) {
        setState(() {
          message = null;
          showLock = false;
        });
      }
    });
  }

  void _start(ScaleStartDetails d) {
    generation++;
    start = d.localFocalPoint;
    mode = .idle;
    initialZoom = zoom;
    initialBrightness = initialVolume = null;
    origin = widget.sample()?.position;
    _latestDy = 0;
    _sentValue = null;
    target = null;
  }

  Future<void> _change(ScaleUpdateDetails d, Size size) async {
    if (locked ||
        !_active ||
        _restoreRate != null ||
        size.isEmpty ||
        !size.isFinite) {
      return;
    }
    final id = generation;
    final diff = d.localFocalPoint - start;
    _latestDy = diff.dy;
    if (d.pointerCount > 1) {
      mode = .zoom;
      target = null;
    }
    if (mode == .zoom) {
      if (d.pointerCount > 1) {
        zoom = (initialZoom * d.scale).clamp(1.0, 3.0);
        _label('缩放  ${(zoom * 100).round()}%');
      }
      return;
    }
    if (mode == .idle) {
      if (diff.distance < 10) return;
      if (diff.dx.abs() > diff.dy.abs()) {
        if (widget.live) return;
        mode = .seek;
      } else {
        mode = start.dx < size.width / 2 ? .brightness : .volume;
        final operation = mode;
        try {
          if (mode == .brightness) {
            final v = await ScreenBrightnessPlatform.instance.application;
            if (id == generation) initialBrightness = v;
          } else {
            final v = await FlutterVolumeController.getVolume();
            if (id == generation) initialVolume = v;
          }
        } catch (_) {
          if (id == generation && _active) _label('设备不支持此操作');
          return;
        }
        if (id != generation || !_active || mode != operation) return;
      }
    }
    if (mode == .seek) {
      final duration = widget.sample()?.duration ?? 0;
      if (duration <= 0 || origin == null) return;
      target =
          (origin! + (diff.dx / size.width * duration.clamp(30, 300)).round())
              .clamp(0, duration);
      final t = Duration(seconds: target!).toString().split('.').first;
      _label('跳转至  $t');
      return;
    }
    final brightness = mode == .brightness;
    final base = brightness ? initialBrightness : initialVolume;
    if (base == null || !base.isFinite) return;
    final value = (base - _latestDy / size.height).clamp(
      brightness ? 0.01 : 0.0,
      1.0,
    );
    if (_sentValue != null &&
        (value - _sentValue!).abs() < .005 &&
        value > 0.01 &&
        value < 1) {
      return;
    }
    _sentValue = value;
    final label = brightness ? '亮度' : '音量';
    _label('$label  ${(value * 100).round()}%');
    try {
      if (brightness) {
        adjusted = true;
        await ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(
          value,
        );
      } else {
        await FlutterVolumeController.setVolume(value);
      }
    } catch (_) {
      if (id == generation && _active) _label('设备不支持调整$label');
    }
  }

  VoidCallback? _restoreRate;
  int? _gestureSource;
  bool _visible = true;
  double _latestDy = 0;
  double? _sentValue;

  bool get _active =>
      mounted &&
      _visible &&
      _gestureSource != null &&
      _gestureSource == widget.sample()?.source;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = ModalRoute.isCurrentOf(context) != false;
    if (!_visible) _cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel();
  }

  void _cancel() {
    _gestureSource = null;
    target = null;
    mode = .idle;
    generation++;
    _release();
    if (mounted && message != null) {
      timer?.cancel();
      setState(() {
        message = null;
        showLock = false;
      });
    }
  }

  void _release() {
    final restore = _restoreRate;
    _restoreRate = null;
    restore?.call();
  }

  Future<void> _resetBrightness() async {
    try {
      await ScreenBrightnessPlatform.instance
          .resetApplicationScreenBrightness();
    } catch (_) {
      // Some boxes expose the brightness getter but not an app override.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    generation++;
    timer?.cancel();
    if (adjusted) _resetBrightness();
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final size = constraints.biggest;
      return Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: IgnorePointer(
              child: Transform.scale(scale: zoom, child: widget.child),
            ),
          ),
          Listener(
            onPointerDown: (_) => _gestureSource = widget.sample()?.source,
            onPointerCancel: (_) => _cancel(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!_active) return;
                if (!locked) widget.toggle();
                setState(() => showLock = true);
                timer?.cancel();
                timer = Timer(const Duration(seconds: 3), () {
                  if (mounted) {
                    setState(() {
                      showLock = false;
                      message = null;
                    });
                  }
                });
              },
              onDoubleTapDown: (d) => doubleX = d.localPosition.dx / size.width,
              onDoubleTap: () {
                if (locked || !_active) return;
                if (zoom != 1) {
                  setState(() => zoom = 1);
                } else if (!widget.live && (doubleX < .33 || doubleX > .67)) {
                  widget.seek(doubleX < .33 ? -1 : 1);
                } else {
                  widget.play();
                }
              },
              onLongPressStart: (_) {
                if (locked || widget.live || !_active || _restoreRate != null) {
                  return;
                }
                final boost = widget.boost();
                if (boost == null) return;
                _restoreRate = boost.restore;
                _label('临时倍速  ${boost.speed} ×');
              },
              onLongPressEnd: (_) => _release(),
              onLongPressCancel: _release,
              onScaleStart: _start,
              onScaleUpdate: (d) => _change(d, size),
              onScaleEnd: (_) {
                generation++;
                if (!locked && _active && mode == .seek && target != null) {
                  widget.jump(target!);
                }
                mode = .idle;
              },
            ),
          ),
          if (showLock)
            Align(
              alignment: Alignment.centerLeft,
              child: SafeArea(
                child: IconButton(
                  icon: Icon(
                    locked ? Icons.lock : Icons.lock_open,
                    color: Colors.white,
                  ),
                  onPressed: () {
                    locked = !locked;
                    _label(locked ? '手势已锁定' : '手势已解锁');
                  },
                ),
              ),
            ),
          if (message != null)
            Center(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black87,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      message!,
                      style: const TextStyle(color: Colors.white, fontSize: 18),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

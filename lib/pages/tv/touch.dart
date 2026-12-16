import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

class TvTouch extends StatefulWidget {
  const TvTouch({
    super.key,
    required this.player,
    required this.live,
    required this.toggle,
    required this.play,
    required this.seek,
    required this.child,
  });
  final PlPlayerController player;
  final bool live;
  final VoidCallback toggle, play;
  final ValueChanged<int> seek;
  final Widget child;
  @override
  State<TvTouch> createState() => _TvTouchState();
}

enum _Drag { idle, volume, brightness, seek, zoom }

class _TvTouchState extends State<TvTouch> {
  _Drag mode = .idle;
  Offset start = Offset.zero;
  double zoom = 1, initialZoom = 1, doubleX = 0;
  double? initialBrightness, initialVolume, oldRate;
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
    origin = widget.player.positionInMilliseconds ~/ 1000;
    target = null;
  }

  Future<void> _change(ScaleUpdateDetails d, Size size) async {
    if (locked || oldRate != null) return;
    final diff = d.localFocalPoint - start;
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
        final id = generation;
        try {
          if (mode == .brightness) {
            final v = await ScreenBrightnessPlatform.instance.application;
            if (id == generation) initialBrightness = v;
          } else {
            final v = await FlutterVolumeController.getVolume();
            if (id == generation) initialVolume = v;
          }
        } catch (_) {
          _label('设备不支持此操作');
        }
        return;
      }
    }
    if (mode == .seek) {
      final duration = widget.player.duration.value;
      if (duration <= 0) return;
      target =
          (origin! + (diff.dx / size.width * duration.clamp(30, 300)).round())
              .clamp(0, duration);
      final t = Duration(seconds: target!).toString().split('.').first;
      _label('跳转至  $t');
      return;
    }
    final brightness = mode == .brightness;
    final base = brightness ? initialBrightness : initialVolume;
    if (base == null) return;
    final value = (base - diff.dy / size.height).clamp(
      brightness ? 0.01 : 0.0,
      1.0,
    );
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
      _label('设备不支持调整$label');
    }
  }

  void _release() {
    if (oldRate case final rate?) {
      widget.player.setPlaybackSpeed(rate);
      oldRate = null;
    }
  }

  @override
  void dispose() {
    generation++;
    timer?.cancel();
    if (adjusted) {
      ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
    }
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
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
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
              if (locked) return;
              if (zoom != 1) {
                setState(() => zoom = 1);
              } else if (!widget.live && (doubleX < .33 || doubleX > .67)) {
                widget.seek(doubleX < .33 ? -1 : 1);
              } else {
                widget.play();
              }
            },
            onLongPressStart: (_) {
              if (locked ||
                  widget.live ||
                  !widget.player.playerStatus.isPlaying) {
                return;
              }
              oldRate = widget.player.playbackSpeed;
              final speed = Pref.longPressSpeedDefault;
              widget.player.setPlaybackSpeed(speed);
              _label('临时倍速  $speed ×');
            },
            onLongPressEnd: (_) => _release(),
            onLongPressCancel: _release,
            onScaleStart: _start,
            onScaleUpdate: (d) => _change(d, size),
            onScaleEnd: (_) {
              generation++;
              if (!locked && mode == .seek && target != null) {
                widget.player.seekTo(Duration(seconds: target!));
              }
              mode = .idle;
            },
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

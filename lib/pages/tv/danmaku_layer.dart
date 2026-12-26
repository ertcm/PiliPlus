import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/native_danmaku.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:piliplus_share/video_box_constraints.dart';

class TvSubtitleInsets extends InheritedWidget {
  const TvSubtitleInsets({
    super.key,
    required super.child,
    required this.controls,
    required this.audience,
    this.preview = false,
    this.timeline = false,
    this.panelWidth = 0,
  });
  final bool controls, audience, preview, timeline;
  final double panelWidth;

  // HUD distances are in the same design units as TvStage. The full bar
  // can include two text rows, buttons and the 38 + 12 high heatmap/track.
  static const double controlsBottom = 171;
  double get captionClearance => controls
      ? controlsBottom
      : audience
      ? (timeline ? 47 : 39)
      : timeline
      ? 20
      : 0;

  @override
  bool updateShouldNotify(TvSubtitleInsets oldWidget) =>
      oldWidget.controls != controls ||
      oldWidget.audience != audience ||
      oldWidget.preview != preview ||
      oldWidget.timeline != timeline ||
      oldWidget.panelWidth != panelWidth;
}

/// Reserve space only on the caption layer. Keep both the playback surface
/// and the subtitle stream alive while the timeline preview is on screen.
class TvSubtitleArea extends StatelessWidget {
  const TvSubtitleArea({super.key, required this.child, required this.bottom});
  final Widget child;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final hud = context.dependOnInheritedWidgetOfExactType<TvSubtitleInsets>();
    return LayoutBuilder(
      builder: (context, bounds) {
        final scale = math.min(bounds.maxWidth / 1024, bounds.maxHeight / 504);
        final minimum = (hud?.captionClearance ?? 0) * scale;
        final side = hud?.panelWidth ?? 0;
        return Offstage(
          offstage: hud?.preview ?? false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: math.max(0.0, minimum - bottom),
              right: side > 0 ? (side + 12) * scale : 0,
            ),
            child: child,
          ),
        );
      },
    );
  }
}

/// Route normal items to Android in batches. Keep scripted effects and the
/// fallback renderer on the same controller across texture changes.
class TvDanmakuLayer<T> extends StatefulWidget {
  const TvDanmakuLayer({
    super.key,
    required this.option,
    required this.visible,
    this.buffering = false,
    this.opacity = 1,
    this.useNative = false,
    required this.createdController,
  });

  final DanmakuOption option;
  final bool visible;
  final bool buffering;
  final bool useNative;
  final double opacity;
  final ValueChanged<DanmakuController<T>> createdController;

  @override
  State<TvDanmakuLayer<T>> createState() => _TvDanmakuLayerState<T>();
}

class _TvDanmakuLayerState<T> extends State<TvDanmakuLayer<T>> {
  final _pending = Queue<DanmakuContentItem<T>>();
  final _cost = Stopwatch();
  late DanmakuController<T> _canvas;
  bool _bound = false;
  int? _callback;
  double _width = 0;
  bool _paused = false;
  bool _covered = false;
  // Keep independent stop reasons. A buffer refill cannot undo an explicit
  // pause, and a late play event cannot resume a covered or stalled layer.
  bool get _suspended => _paused || _covered || widget.buffering;
  bool _nativeFailed = false;
  bool _flushQueued = false;
  TvNativeDanmaku? _native;

  TvNativeDanmaku _openNative() => TvNativeDanmaku(
    () {
      if (!mounted) return;
      setState(() {});
      _flush();
    },
    () {
      if (!mounted) return;
      setState(() {
        _native = null;
        _nativeFailed = true;
      });
      if (!_suspended && _pending.isNotEmpty) _schedule();
    },
  );

  void _flush() {
    _flushQueued = false;
    final engine = _native;
    if (engine == null || engine.textureId == null || _pending.isEmpty) return;
    // Create and batch delivery are asynchronous. The native renderer rejects
    // ordinary items while paused, so keep accepted items until it resumes.
    if (_suspended) {
      if (_pending.any((item) => item.selfSend)) {
        engine.add(_pending.where((item) => item.selfSend));
        _pending.removeWhere((item) => item.selfSend);
      }
      return;
    }
    engine.add(_pending);
    _pending.clear();
  }

  late DanmakuOption _option = widget.option;
  late double _rowHeight = DanmakuScreen.measureRowHeight(_option);

  void _update(DanmakuOption next) {
    if (!mounted) return;
    final changed =
        next.fontSize != _option.fontSize ||
        next.lineHeight != _option.lineHeight;
    _option = next;
    _canvas.updateOption(next);
    if (changed) _rowHeight = DanmakuScreen.measureRowHeight(next);
    if (changed || _native != null) setState(() {});
  }

  void _bind(DanmakuController<T> canvas) {
    _canvas = canvas;
    _bound = true;
    if (_suspended) canvas.pause();
    widget.createdController(
      DanmakuController<T>(
        addDanmaku: _add,
        updateOption: _update,
        pause: _pause,
        resume: _resume,
        clear: _clear,
        getOption: canvas.getOption,
        isRunning: canvas.isRunning,
        findDanmaku: canvas.findDanmaku,
        findSingleDanmaku: canvas.findSingleDanmaku,
        getTrackCount: canvas.getTrackCount,
        scrollDanmaku: canvas.scrollDanmaku,
        staticDanmaku: canvas.staticDanmaku,
        specialDanmaku: canvas.specialDanmaku,
      ),
    );
  }

  bool _add(DanmakuContentItem<T> item) {
    if (!mounted ||
        !widget.visible ||
        (_covered && !item.selfSend) ||
        _canvas.option.hideWhat(item.type)) {
      return false;
    }
    if (_native != null && item.type != DanmakuItemType.special) {
      if (_paused && !item.selfSend) return false;
      if (_pending.length >= 96) {
        if (_pending.first.selfSend && !item.selfSend) return false;
        _pending.removeFirst();
      }
      _pending.addLast(item);
      if (!_flushQueued && _native!.textureId != null) {
        _flushQueued = true;
        scheduleMicrotask(_flush);
      }
      return true;
    }
    // Preserve self-send priority, including the upstream static-to-scroll
    // policy. Scripted effects use their own animations and exact timestamps.
    if (item.selfSend || item.type == DanmakuItemType.special) {
      if (item.selfSend && _canvas.trackCount == 0) return false;
      return _place(item);
    }
    if (_paused) return false;
    // Bound the backlog on devices that cannot keep up with a busy room.
    if (_pending.length >= 96) _pending.removeFirst();
    _pending.addLast(item);
    _schedule();
    return true;
  }

  void _schedule() {
    _callback ??= SchedulerBinding.instance.scheduleFrameCallback(_drain);
  }

  bool _fits(List<DanmakuItem<T>> track, double width) {
    final tail = track.lastOrNull;
    if (tail == null || tail.expired) return true;
    final right = tail.xPosition + tail.width;
    return right <= _width &&
        (_canvas.option.scrollFixedVelocity ||
            tail.width >= width ||
            right * width <= _width * (_width - tail.xPosition));
  }

  // Static and scrolling items have independent placement in the renderer.
  // Move just the new item before its first paint, never a visible message.
  bool _place(DanmakuContentItem<T> item) {
    if (!_canvas.addDanmaku(item)) return false;
    if (_canvas.option.massiveMode || item.type == DanmakuItemType.special) {
      return true;
    }
    final fixed = _canvas.staticDanmaku;
    final tracks = _canvas.scrollDanmaku;
    if (item.type != DanmakuItemType.scroll) {
      final at = fixed.indexWhere((e) => identical(e?.content, item));
      if (at >= 0) {
        if (tracks[at].isEmpty) return true;
        final bottom = item.type == DanmakuItemType.bottom;
        final left = (_width - fixed[at]!.width) / 2;
        final right = _width - left;
        final option = _canvas.option;
        bool collides(DanmakuItem<T> moving) {
          if (moving.expired || moving.xPosition + moving.width <= left) {
            return false;
          }
          final ms = option.durationInMilliseconds;
          if (ms <= 0 || moving.suspend) return true;
          final distance = option.scrollFixedVelocity
              ? _width
              : _width + moving.width;
          // Leave an extra 12 frames at 24 Hz for canvas_danmaku's lazy
          // static-item cleanup. The native scheduler expires on each vsync.
          final lifetime = option.staticDurationInMilliseconds + 500;
          return moving.xPosition - distance * lifetime / ms < right;
        }

        int free = -1;
        for (var i = 0; i < fixed.length; i++) {
          final dest = bottom ? fixed.length - 1 - i : i;
          if (dest != at && fixed[dest] != null) continue;
          if (tracks[dest].isEmpty) {
            free = dest;
            break;
          }
          if (free < 0 && !tracks[dest].any(collides)) free = dest;
        }
        if (free >= 0) {
          if (free != at) {
            fixed[free] = fixed[at];
            fixed[at] = null;
          }
          return true;
        }
        // No free row. Release only the incoming fixed item. The rolling
        // items keep their images, lane and position through the next paint.
        fixed[at]!.dispose();
        fixed[at] = null;
        if (!_canvas.option.static2Scroll || _canvas.option.hideScroll) {
          return false;
        }
        return _place(
          DanmakuContentItem<T>(
            item.text,
            color: item.color,
            selfSend: item.selfSend,
            isColorful: item.isColorful,
            count: item.count,
            extra: item.extra,
          ),
        );
      }
    }
    for (var i = 0; i < fixed.length; i++) {
      if (fixed[i] == null || !identical(tracks[i].lastOrNull?.content, item)) {
        continue;
      }
      final incoming = tracks[i].last;
      for (var j = 0; j < fixed.length; j++) {
        if (fixed[j] == null && _fits(tracks[j], incoming.width)) {
          tracks[j].add(tracks[i].removeLast());
          return true;
        }
      }
      // Keep explicitly enabled static fallback and the user's own message.
      if (!item.selfSend && fixed.contains(null)) {
        tracks[i].removeLast().dispose();
        return false;
      }
      break;
    }
    return true;
  }

  // The library shapes text before testing the tracks. When every trailing
  // edge is still offscreen, even a zero-width new item would be rejected.
  bool _needsLayout(DanmakuContentItem<T> item) {
    final type = item.type;
    final option = _canvas.option;
    if (option.hideWhat(type) || _canvas.trackCount == 0) return false;
    if (type != DanmakuItemType.scroll) {
      if (_canvas.staticDanmaku.contains(null)) return true;
      if (!option.static2Scroll || option.hideScroll) return false;
    }
    final avoidFixed =
        !option.massiveMode && _canvas.staticDanmaku.contains(null);
    for (var i = 0; i < _canvas.trackCount; i++) {
      if (avoidFixed && _canvas.staticDanmaku[i] != null) continue;
      final track = _canvas.scrollDanmaku[i];
      if (track.isEmpty || track.last.xPosition + track.last.width <= _width) {
        return true;
      }
    }
    return option.massiveMode;
  }

  void _drain(Duration _) {
    _callback = null;
    if (!mounted || !widget.visible || _suspended) return;
    _cost
      ..reset()
      ..start();
    var budget = (_pending.length ~/ 5).clamp(2, 5);
    while (_pending.isNotEmpty) {
      final item = _pending.removeFirst();
      if (_needsLayout(item)) {
        _place(item);
        --budget;
      }
      if (budget == 0 || _cost.elapsedMicroseconds >= 1400) break;
    }
    _cost.stop();
    if (_pending.isNotEmpty) _schedule();
  }

  void _cancel() {
    if (_callback case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
      _callback = null;
    }
  }

  void _clear() {
    _cancel();
    _pending.clear();
    _native?.clear();
    _canvas.clear();
  }

  void _pause() {
    _paused = true;
    _syncPlayback();
  }

  void _resume() {
    _paused = false;
    _syncPlayback();
  }

  void _syncPlayback() {
    if (!mounted || !_bound) return;
    final stop = _suspended;
    _native?.pause(stop);
    if (stop) {
      _cancel();
      _canvas.pause();
      return;
    }
    if (!_canvas.isRunning()) _canvas.resume();
    if (_pending.isEmpty) return;
    if (_native == null) {
      _schedule();
    } else {
      _flush();
    }
  }

  @override
  void didUpdateWidget(TvDanmakuLayer<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rendererChanged = oldWidget.useNative != widget.useNative;
    if (rendererChanged || oldWidget.visible && !widget.visible) {
      _clear();
      _native?.dispose();
      _native = null;
      // A deliberate switch back to Android can retry an earlier failure.
      if (rendererChanged) _nativeFailed = false;
    }
    if (oldWidget.buffering != widget.buffering) _syncPlayback();
  }

  @override
  void dispose() {
    _cancel();
    _pending.clear();
    _native?.dispose();
    _native = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _width = constraints.maxWidth;
      // HUD visibility never changes the danmaku region or running tracks.
      final size = constraints.biggest;
      final hasViewport = size.isFinite && !size.isEmpty && _rowHeight > 0;
      final wasCovered = _covered;
      _covered = !TickerMode.valuesOf(context).enabled || !hasViewport;
      double? textureHeight;
      if (widget.visible && widget.useNative && !_nativeFailed && hasViewport) {
        final height = constraints is VideoBoxConstraints
            ? constraints.videoHeight
            : size.height;
        final reserved = _option.safeArea && _option.area == 1 ? 1 : 0;
        final rows = math.max(
          0,
          (height * _option.area ~/ _rowHeight) - reserved,
        );
        // Keep the unused lower part of the video outside the transparent
        // texture. Leave room for the outline and the renderer's 4 px origin.
        textureHeight = math.min(
          size.height,
          8 + rows * _rowHeight + _option.strokeWidth,
        );
        // Ordinary HUD changes must never detach the fullscreen SurfaceView.
        // A right-side panel obscures pixels, not tracks. Unrelated dialogs
        // still need the Flutter texture because they can overlap anywhere.
        final hud = context
            .dependOnInheritedWidgetOfExactType<TvSubtitleInsets>();
        final screen = MediaQuery.sizeOf(context);
        final fullscreen =
            (screen.width - size.width).abs() < 1 &&
            (screen.height - size.height).abs() < 1;
        final side = hud?.panelWidth ?? 0.0;
        final direct =
            fullscreen &&
            !_covered &&
            hud != null &&
            (side > 0 || ModalRoute.isCurrentOf(context) == true);
        final panelFraction = direct && side > 0
            ? side * math.min(size.width / 1024, size.height / 504) / size.width
            : 0.0;
        (_native ??= _openNative())
          ..configure((
            size: Size(size.width, textureHeight),
            rows: rows,
            directHeight: direct
                ? (View.of(context).physicalSize.height *
                          textureHeight /
                          size.height)
                      .round()
                : 0,
            scale: MediaQuery.devicePixelRatioOf(context),
            opacity: widget.opacity,
            row: _rowHeight,
            option: _option,
          ))
          ..setPanel(panelFraction)
          ..reportHud(hud?.controls ?? false)
          ..pause(_suspended);
      } else if (!hasViewport) {
        // A route can be laid out at zero size during a window transition.
        // Hide the on-top surface too, but retain in-flight native tracks.
        _native?.suspendOutput();
      }
      if (_covered != wasCovered) _syncPlayback();
      final id = textureHeight == null ? null : _native?.textureId;
      return TickerMode(
        enabled: widget.visible,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: textureHeight,
              child: id == null
                  ? const SizedBox.shrink()
                  : IgnorePointer(child: Texture(textureId: id)),
            ),
            DanmakuScreen<T>(
              option: _option,
              opacity: widget.opacity,
              createdController: _bind,
            ),
          ],
        ),
      );
    },
  );
}

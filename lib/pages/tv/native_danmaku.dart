import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/services.dart';

typedef TvDmLayout = ({
  Size size,
  int rows,
  int directHeight,
  double scale,
  double opacity,
  double row,
  DanmakuOption option,
});

/// One native texture per player route. No position callbacks or per-vsync
/// platform messages. Scripted items continue to use the Flutter overlay.
class TvNativeDanmaku {
  TvNativeDanmaku(this.onReady, this.onFailure) {
    if (_sessions.isEmpty) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'failed') _sessions[call.arguments]?._fail();
      });
    }
  }

  static const _channel = MethodChannel('piliplus.tv/danmaku');
  static final _sessions = <int, TvNativeDanmaku>{};
  final VoidCallback onReady;
  final VoidCallback onFailure;
  bool _disposed = false;
  bool _paused = false;
  int? _id;
  int? get textureId => _id;
  TvDmLayout? _layout;

  static Map<String, Object> _config(TvDmLayout layout) {
    final o = layout.option;
    final size = layout.size;
    return {
      'width': size.width,
      'height': size.height,
      'scale': layout.scale,
      'opacity': layout.opacity,
      'row': layout.row,
      'rows': layout.rows,
      'directHeight': layout.directHeight,
      'font': o.fontSize,
      'weight': o.fontWeight,
      'stroke': o.strokeWidth,
      'duration': o.durationInMilliseconds,
      'staticDuration': o.staticDurationInMilliseconds,
      'fixed': o.scrollFixedVelocity,
      'massive': o.massiveMode,
      'staticToScroll': o.static2Scroll,
      'hideScroll': o.hideScroll,
      'hideTop': o.hideTop,
      'hideBottom': o.hideBottom,
    };
  }

  void configure(TvDmLayout layout) {
    final last = _layout;
    if (_disposed || last == layout) return;
    _layout = layout;
    if (last == null) {
      unawaited(_open(layout));
    } else if (_id != null) {
      unawaited(_send('configure', _config(layout)));
    }
  }

  Future<void> _open(TvDmLayout initial) async {
    try {
      final id = await _channel.invokeMethod<int>('create', _config(initial));
      if (id == null || id < 0) return _fail();
      _id = id;
      if (_disposed) {
        await _send('dispose');
        return;
      }
      _sessions[id] = this;
      if (_layout != initial) unawaited(_send('configure', _config(_layout!)));
      if (_paused) unawaited(_send('pause'));
      onReady();
    } on Exception {
      _fail();
    }
  }

  Future<void> _send(String method, [Map<String, Object>? data]) async {
    if (_id == null || _disposed && method != 'dispose') return;
    try {
      await _channel.invokeMethod<void>(method, {'id': _id, ...?data});
    } on Exception {
      _fail();
    }
  }

  void pause(bool value) {
    if (_paused == value) return;
    _paused = value;
    unawaited(_send(value ? 'pause' : 'resume'));
  }

  void add(Iterable<DanmakuContentItem<dynamic>> pending) {
    unawaited(
      _send('add', {
        'items': [
          for (final item in pending)
            [
              item.text,
              item.color.toARGB32(),
              item.type.index,
              item.selfSend,
              item.isColorful,
              item.count ?? 0,
            ],
        ],
      }),
    );
  }

  void clear() => unawaited(_send('clear'));

  void _fail() {
    if (_disposed) return;
    dispose();
    onFailure();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sessions.remove(_id);
    unawaited(_send('dispose'));
  }
}

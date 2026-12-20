import 'dart:async';

import 'package:PiliPlus/models_new/live/live_trace/data.dart';

/// One heartbeat at a time. Starting again after a pause creates a new
/// request sequence so a response from the old room cannot rearm its timer.
class LiveTraceSession {
  int _generation = 0;
  bool _running = false;
  Timer? _timer;

  Future<void> start({
    required bool Function() allowed,
    required Future<LiveTraceReq?> Function() prepare,
    required Future<LiveTraceResp?> Function(LiveTraceReq, LiveTraceResp?) send,
  }) async {
    if (_running || !allowed()) return;
    _running = true;
    final generation = ++_generation;
    bool current() => generation == _generation && allowed();
    void finish() {
      if (generation == _generation) stop();
    }

    try {
      final request = await prepare();
      if (!current() || request == null) return finish();
      Future<void> sendNext([LiveTraceResp? previous]) async {
        try {
          if (!current()) return finish();
          final response = await send(request, previous);
          if (!current() || response == null) return finish();
          final interval = response.interval > 0
              ? response.interval
              : LiveTraceResp.kInterval;
          _timer = Timer(Duration(seconds: interval), () => sendNext(response));
        } catch (_) {
          finish();
        }
      }

      await sendNext();
    } catch (_) {
      finish();
    }
  }

  void stop() {
    _generation++;
    _running = false;
    _timer?.cancel();
    _timer = null;
  }
}

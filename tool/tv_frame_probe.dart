// Optional --target for an on-device performance run. Never imported by lib/.
// Keep this wire format in sync with tool/tv_frame_stats.dart.
import 'dart:ui' show FramePhase;

import 'package:PiliPlus/main.dart' as app;
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/scheduler.dart';

void main() {
  app.main();
  var last = 0;
  SchedulerBinding.instance.addTimingsCallback((timings) {
    final player = PlPlayerController.instance;
    final dm = player?.danmakuController;
    if (dm == null || player == null) {
      last = 0;
      return;
    }
    // Position and active item count are snapshots per callback batch.
    // Never log comment text, video identifiers, request URLs or account data.
    final position = player.positionInMilliseconds;
    final count = dm.scrollDanmaku.fold<int>(0, (p, e) => p + e.length);
    final rows = <String>[];
    for (final timing in timings) {
      final now = timing.timestampInMicroseconds(FramePhase.vsyncStart);
      final gap = last == 0 ? 0 : now - last;
      last = now;
      rows.add(
        '$gap,${timing.buildDuration.inMicroseconds},'
        '${timing.rasterDuration.inMicroseconds},'
        '${timing.totalSpan.inMicroseconds},'
        '${timing.vsyncOverhead.inMicroseconds}',
      );
    }
    for (var i = 0; i < rows.length; i += 20) {
      debugPrintSynchronously(
        'TVFrameBench $position $count ${rows.skip(i).take(20).join("|")}',
      );
    }
  });
}

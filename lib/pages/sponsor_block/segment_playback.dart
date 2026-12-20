import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/plugin/pl_player/temporary_volume.dart';
import 'package:media_kit/media_kit.dart' show PlatformPlayer;

/// Consider all active marks. A passive marker must never mask a later skip,
/// and overlapping mute ranges share one volume change.
({bool mute, SegmentModel? jump, SegmentModel? prompt}) segmentPlayback(
  Iterable<SegmentModel> items,
  int position, {
  int? duration,
}) {
  SegmentModel? jump, prompt;
  var mute = false;
  var jumping = false;
  for (final item in items) {
    if (!item.canApply ||
        !item.segment.contains(position) ||
        duration != null && duration > 0 && item.segment.$2 > duration + 1000) {
      if (item.skipType != SkipType.skipOnce) item.hasSkipped = false;
      item.muting = false;
      continue;
    }
    if (item.muting) {
      mute = true;
      continue;
    }
    if (item.hasSkipped) {
      if (item.canJump && item.skipType == .alwaysSkip) jumping = true;
      continue;
    }
    switch (item.skipType) {
      case .showOnly || .disable:
        continue;
      case .skipManually:
        prompt ??= item;
      case .alwaysSkip || .skipOnce:
        if (item.canMute) {
          item.hasSkipped = item.muting = mute = true;
        } else if (jump == null || jump.segment.$2 < item.segment.$2) {
          jump = item;
        }
    }
  }
  if (jump != null) {
    // A pending native seek may publish one more position inside several
    // overlapping spans. Mark every automatic range the seek just consumed.
    for (final item in items) {
      if (item.canJump &&
          item.segment.contains(position) &&
          item.segment.$2 <= jump.segment.$2 &&
          (item.skipType == .alwaysSkip || item.skipType == .skipOnce)) {
        item.hasSkipped = true;
      }
    }
    prompt = null;
  } else if (jumping) {
    prompt = null;
  } else if (prompt != null) {
    prompt.hasSkipped = true;
  }
  return (mute: mute, jump: jump, prompt: prompt);
}

/// Change only the media player's gain. TV system volume is never touched.
/// Capture once per mute interval and restore on edit, reset or route change.
class SegmentMute extends TemporaryVolume {
  Future<void> mute(PlatformPlayer source) => reduce(source, 0);
}

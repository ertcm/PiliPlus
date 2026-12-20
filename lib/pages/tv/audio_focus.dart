import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/temporary_volume.dart';
import 'package:audio_session/audio_session.dart';
import 'package:media_kit/media_kit.dart' show PlatformPlayer;

/// Only a transient focus loss can grant a one-shot resume. Explicit pause,
/// a new source, leaving the route and a permanent focus loss revoke it.
class TvAudioFocus {
  final _duck = TemporaryVolume();
  PlatformPlayer? _paused;
  bool get interrupted => _paused != null;
  void cancel() {
    _paused = null;
    unawaited(_duck.release());
  }

  void update(
    AudioInterruptionEvent event, {
    required PlatformPlayer? player,
    required bool playing,
    required void Function() pause,
    required void Function() resume,
  }) {
    if (!event.begin) {
      unawaited(_duck.release());
      final previous = _paused;
      _paused = null;
      if (event.type == AudioInterruptionType.pause &&
          previous != null &&
          identical(previous, player) &&
          !playing) {
        resume();
      }
      return;
    }
    if (event.type == AudioInterruptionType.duck) {
      if (player != null && playing) unawaited(_duck.reduce(player, .5));
      return;
    }
    unawaited(_duck.release());
    if (event.type == AudioInterruptionType.unknown) _paused = null;
    if (player == null || !playing) return;
    if (event.type == AudioInterruptionType.pause) _paused = player;
    pause();
  }
}

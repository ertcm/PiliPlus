import 'dart:async' show unawaited;

import 'package:media_kit/media_kit.dart' show PlatformPlayer;

/// Ducking and a muted SponsorBlock span can overlap in either order. Use the
/// strongest reduction and restore only the gain of the affected player.
class TemporaryVolume {
  static final _players = Expando<_VolumeState>();
  PlatformPlayer? _source;
  bool get active => _source != null;

  Future<void> reduce(PlatformPlayer source, double factor) async {
    if (!factor.isFinite || factor < 0 || factor >= 1) return;
    if (_source != null && !identical(_source, source)) {
      // Start releasing the old player immediately. Never wait on a disposed
      // backend before muting the new one.
      unawaited(release());
    }
    var state = _players[source];
    if (state == null) {
      final volume = source.state.volume;
      if (!volume.isFinite || volume <= 0) return;
      state = _players[source] = _VolumeState(volume);
    }
    _source = source;
    state.factors[this] = factor;
    try {
      await state.apply(source);
    } catch (_) {
      if (identical(_source, source) && identical(_players[source], state)) {
        await release();
      }
    }
  }

  Future<void> release() async {
    final source = _source;
    if (source == null) return;
    _source = null;
    final state = _players[source];
    if (state == null) return;
    state.factors.remove(this);
    try {
      await state.apply(source);
    } catch (_) {
      // A route may have disposed this backend already.
    } finally {
      if (state.factors.isEmpty && identical(_players[source], state)) {
        _players[source] = null;
      }
    }
  }
}

class _VolumeState {
  _VolumeState(this.original);
  final double original;
  final factors = <TemporaryVolume, double>{};
  double _applied = 1;
  Future<void> apply(PlatformPlayer source) async {
    var factor = 1.0;
    for (final value in factors.values) {
      if (value < factor) factor = value;
    }
    if (_applied == factor) return;
    _applied = factor;
    await source.setVolume(original * factor);
  }
}

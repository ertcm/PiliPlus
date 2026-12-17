import 'package:flutter/foundation.dart' show Factory;
import 'package:PiliPlus/pages/tv/vtt.dart';

import 'dart:io';

import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;

/// Media3 emits the same position and lifecycle streams consumed by the
/// PiliPlus controller. An old player's events cannot affect a new episode.
class TvMedia3 extends PlatformPlayer {
  TvMedia3(this.userAgent) : super(configuration: const PlayerConfiguration()) {
    _current = this;
    _channel.setMethodCallHandler(_receive);
  }
  static const _channel = MethodChannel('piliplus.tv/media');
  static int _next = 0;
  static TvMedia3? _current;
  final int id = ++_next;
  final String userAgent;
  final texture = tvPref('tv.render', 0) == 1;
  int _generation = 0, _subtitleVersion = 0;
  bool _disposed = false;
  Map metrics = {};
  Media? _source;
  final caption = ValueNotifier<String>('');
  List<(int, int, String)> _cues = [];
  Future<void> _send(String op, [Map<String, dynamic> extra = const {}]) async {
    if (_disposed && op != 'dispose') return;
    await _channel.invokeMethod<void>(op, {
      'id': id,
      'generation': _generation,
      ...extra,
    });
  }

  Future<void> _receive(MethodCall call) async {
    final m = call.arguments as Map;
    if (_disposed || m['id'] != id || m['generation'] != _generation) return;
    if (call.method == 'failure') {
      errorController.add('Media3 · ${m["error"]}');
      return;
    }
    if (call.method != 'state') return;
    final first = metrics.isEmpty;
    metrics = m;
    final ended = m['ended'] == true;
    state.playing = m['playing'] == true;
    state.completed = ended;
    state.buffering = m['buffering'] == true;
    state.position = Duration(milliseconds: m['position']);
    state.buffer = Duration(milliseconds: m['buffer']);
    final length = m['duration'] as int;
    if (length > 0 && (first || state.duration.inMilliseconds != length)) {
      state.duration = Duration(milliseconds: length);
      durationController.add(state.duration);
    }
    // Native progress is sampled every 200 ms. Only a new video size needs
    // to lay out the platform view again.
    final width = m['width'] as int;
    final height = m['height'] as int;
    if (width > 0 &&
        height > 0 &&
        (first || state.width != width || state.height != height)) {
      state.width = width;
      state.height = height;
      sizeController.add((state.width, state.height));
    }
    positionController.add(state.position);
    bufferController.add(state.buffer);
    bufferingController.add(state.buffering);
    playingController.add(state.playing);
    completedController.add(ended);
    _updateCaption();
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    final media = playable as Media;
    _source = media;
    _generation++;
    _subtitleVersion++;
    _cues = [];
    caption.value = '';
    metrics = {};
    state
      ..position = media.start ?? Duration.zero
      ..buffer = Duration.zero
      ..duration = Duration.zero
      ..completed = false
      ..playing = false
      ..buffering = true;
    completedController.add(false);
    bufferingController.add(true);
    final live = media.extras?['live'] == '1';
    await _send('open', {
      'url': media.uri,
      'audio': media.extras?['audio'],
      'live': live,
      'ua': userAgent,
      'play': play,
      'offset': state.position.inMilliseconds,
      'volume': state.volume / 100,
      'rate': state.rate,
      'software': !Pref.enableHA,
      'ipv4': tvPref('tv.ipv4', false),
      'buffer': (live ? Pref.liveBufferSec : Pref.bufferSec).round(),
      'mb':
          (live
                  ? (Pref.liveBufferSize > 0
                        ? Pref.liveBufferSize
                        : Pref.bufferSize * 2)
                  : Pref.bufferSize)
              .round(),
    });
  }

  Future<void> reload() async {
    if (_source case final src?) {
      await open(
        src.extras?['live'] == '1' ? src : src.copyWith(start: state.position),
      );
    }
  }

  @override
  Future<void> play() => _send('play');
  @override
  Future<void> pause() => _send('pause');
  @override
  Future<void> stop() => _send('stop');
  @override
  Future<void> playOrPause() => state.playing ? pause() : play();
  @override
  Future<void> seek(Duration duration) =>
      _send('seek', {'value': duration.inMilliseconds});
  @override
  Future<void> setRate(double rate) {
    state.rate = rate;
    return _send('rate', {'value': rate});
  }

  @override
  Future<void> setVolume(double volume) {
    state.volume = volume.clamp(0, 100).toDouble();
    return _send('volume', {'value': state.volume / 100});
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    final rev = ++_subtitleVersion;
    _cues = [];
    caption.value = '';
    if (!track.uri) return;
    final raw = track.id.startsWith('memory://')
        ? track.id.substring(9)
        : await File.fromUri(Uri.file(track.id)).readAsString();
    if (_disposed || rev != _subtitleVersion) return;
    _cues = tvVttCues(raw);
    _updateCaption();
  }

  void _updateCaption() {
    final t = state.position.inMilliseconds;
    var lo = 0, hi = _cues.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_cues[mid].$1 <= t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    caption.value = lo > 0 && _cues[lo - 1].$2 > t ? _cues[lo - 1].$3 : '';
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_current == this) {
      _current = null;
      _channel.setMethodCallHandler(null);
    }
    caption.dispose();
    try {
      await _send('dispose');
    } finally {
      await super.dispose();
    }
  }
}

class TvMediaView extends StatelessWidget {
  const TvMediaView(this.player, this.fit, {super.key});
  final TvMedia3 player;
  final VideoFitType fit;
  @override
  Widget build(BuildContext context) {
    final platform = PlatformViewLink(
      key: ValueKey(player.id),
      viewType: 'piliplus.tv/video',
      surfaceFactory: (_, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) =>
          PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: params.viewType,
              layoutDirection: TextDirection.ltr,
              creationParams: {'id': player.id, 'texture': player.texture},
              creationParamsCodec: const StandardMessageCodec(),
            )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..create(),
    );
    return StreamBuilder<(int, int)>(
      stream: player.stream.size,
      builder: (context, snap) => LayoutBuilder(
        builder: (context, constraints) {
          final s = player.state;
          final size = constraints.biggest;
          final ratio =
              fit.aspectRatio ?? (s.height > 0 ? s.width / s.height : 16 / 9);
          final source = Size(
            ratio * (s.height > 0 ? s.height : 720),
            s.height > 0 ? s.height.toDouble() : 720,
          );
          final dest = applyBoxFit(fit.boxFit, source, size);
          return ClipRect(
            child: OverflowBox(
              minWidth: 0,
              minHeight: 0,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              child: SizedBox(
                width:
                    source.width * dest.destination.width / dest.source.width,
                height:
                    source.height *
                    dest.destination.height /
                    dest.source.height,
                child: platform,
              ),
            ),
          );
        },
      ),
    );
  }
}

class TvMediaSubtitle extends StatelessWidget {
  const TvMediaSubtitle(this.player, this.config, {super.key});
  final TvMedia3 player;
  final SubtitleViewConfiguration config;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: player.caption,
    builder: (_, value, _) => !config.visible || value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: config.padding,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Stack(
                children: [
                  if (config.strokeStyle != null)
                    Text(
                      value,
                      style: config.strokeStyle,
                      textAlign: config.textAlign,
                    ),
                  Text(value, style: config.style, textAlign: config.textAlign),
                ],
              ),
            ),
          ),
  );
}

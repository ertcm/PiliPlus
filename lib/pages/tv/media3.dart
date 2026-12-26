import 'package:flutter/foundation.dart' show Factory, compute;
import 'package:PiliPlus/pages/tv/vtt.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart' show tvSegmentDurations;

import 'dart:async' show Timer, unawaited;

import 'package:PiliPlus/plugin/pl_player/models/data_source.dart'
    show NetworkSource;
import 'package:PiliPlus/pages/tv/vod_watch.dart';

import 'dart:io';

import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;

enum TvDecoderMode {
  hardware('硬件优先'),
  compatible('兼容硬解'),
  software('启用软解');

  const TvDecoderMode(this.label);
  final String label;

  static TvDecoderMode get preferred {
    if (!Pref.enableHA || Pref.hardwareDecoding == HwDecType.no.hwdec) {
      return software;
    }
    return Pref.hardwareDecoding == HwDecType.mediacodecCopy.hwdec
        ? compatible
        : hardware;
  }
}

/// Media3 emits the same position and lifecycle streams consumed by the
/// PiliPlus controller. An old player's events cannot affect a new episode.
class TvMedia3 extends PlatformPlayer {
  TvMedia3(this.userAgent) : super(configuration: const PlayerConfiguration()) {
    _current?._stopVod();
    _current?._cancelBufferWatch();
    _current = this;
    _channel.setMethodCallHandler(_receive);
  }
  static const _channel = MethodChannel('piliplus.tv/media');
  static int _next = 0;
  static TvMedia3? _current;
  static bool get hasOwner => _current != null;
  final int id = ++_next;
  final String userAgent;
  final renderMode = tvRenderMode;
  // null waits for a surface or the first decoded texture frame. A negative
  // ID selects a platform view. Flutter texture zero is a valid identifier.
  final output = ValueNotifier<int?>(null);
  bool get texture => renderMode == 1;
  String get renderLabel {
    if ((output.value ?? -1) >= 0) {
      return renderMode == 2 ? tvRenderModes[2] : '兼容纹理（自动）';
    }
    if (output.value == null) return tvRenderModes[renderMode];
    return texture ? tvRenderModes[1] : tvRenderModes[0];
  }

  int _generation = 0, _subtitleVersion = 0;
  int get sourceGeneration => _generation;
  bool get hasSource => !_disposed && _current == this && _source != null;
  TvDecoderMode _decoderMode = TvDecoderMode.preferred;
  TvDecoderMode get decoderMode => _decoderMode;
  int _balance = tvPref('tv.balance', 0).clamp(0, 3);
  int get balance => _balance;
  Future<void> setBalance(int value) async {
    if (!hasSource) return;
    final source = _generation;
    final level = value.clamp(0, 3);
    await _send('balance', {'value': level});
    if (hasSource && _generation == source) _balance = level;
  }

  String? _preferredDecoder;
  String? get preferredDecoder => _preferredDecoder;

  Future<List<String>> decoderNames() async {
    if (!hasSource) return const [];
    final source = _generation;
    try {
      final names = await _channel.invokeListMethod<String>('decoders', {
        'id': id,
        'generation': source,
      });
      if (hasSource && source == _generation && names != null) return names;
    } on Exception {
      // The three standard modes are usable before a format is known.
    }
    return const [];
  }

  bool _disposed = false;
  Map metrics = {};
  bool get avcCompatibility => metrics['avcCompatibility'] == true;
  String get decoderLabel => avcCompatibility ? 'AVC 兼容硬解' : decoderMode.label;
  String get decoderChoiceLabel {
    final requested = preferredDecoder;
    final actual = metrics['decoder'];
    if (requested == null) return decoderLabel;
    if (actual == null || actual == '' || actual == requested) return requested;
    return '已回退 · $actual';
  }

  Media? _source;
  List<({String url, int durationMs})> _parts = const [];
  String? lastFailure;
  NetworkSource? _vod;
  void Function()? _confirmRecovery;
  final _watch = TvVodWatch();
  Timer? _poll;
  int _epoch = 0;
  bool _recovering = false;
  int get recoveryCount => _watch.attempts;
  String? lastRecovery;
  List<String> _previousHosts = const [];

  void _stopVod() {
    _poll?.cancel();
    _poll = null;
    _epoch++;
    _recovering = false;
  }

  void _startVod() {
    if (_vod == null ||
        !hasSource ||
        !_requested ||
        lastFailure != null ||
        _poll != null) {
      return;
    }
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!_requested || !hasSource || state.completed || lastFailure != null) {
        _stopVod();
        return;
      }
      final reason = _watch.tick(
        ready: metrics['ready'] == true,
        frame: (metrics['frameMs'] as int? ?? -1) >= 0,
        position: metrics['position'] as int? ?? state.position.inMilliseconds,
        buffer: state.buffer.inMilliseconds,
        buffering: state.buffering,
        recovering: _recovering,
        videoBuffered:
            metrics['videoBuffered'] == true && tvPref('tv.autoCodec', true),
      );
      if (_confirmRecovery != null && _watch.stable) {
        final confirm = _confirmRecovery;
        _confirmRecovery = null;
        confirm?.call();
      }
      if (reason == 'BUDGET_TIMEOUT') {
        _failVod('BUDGET_TIMEOUT');
      } else if (reason != null && !_recovering) {
        unawaited(_recoverVod(reason));
      }
    });
  }

  void _failVod(String reason) {
    if (!hasSource || lastFailure != null) return;
    _stopVod();
    final code = 'Media3 · $reason';
    lastFailure = code;
    if (state.playing) playingController.add(false);
    state
      ..playing = false
      ..buffering = false;
    bufferingController.add(false);
    errorController.add(code);
    unawaited(stop().catchError((Object _) {}));
  }

  Future<void> _recoverVod(String reason) async {
    if (_recovering || !hasSource || !_requested || _vod == null) return;
    if (!tvPref('tv.recover', true) || !_watch.retry()) {
      _failVod(reason);
      return;
    }
    final epoch = _epoch;
    final generation = _generation;
    bool active() =>
        hasSource && _requested && epoch == _epoch && _generation == generation;
    _recovering = true;
    lastRecovery = reason;
    _previousHosts = [
      for (final key in ['host', 'audioHost'])
        if (metrics[key] case final String host when host.isNotEmpty) host,
    ];
    final previous = state.position;
    final vod = _vod!;
    try {
      final next = await vod.recover?.call(reason, _watch.attempts, active);
      if (!active()) return;
      if (next == null) {
        _failVod(reason);
        return;
      }
      final old = _source!;
      final extras = Map<String, String>.of(old.extras ?? {})
        ..remove('audio')
        ..remove('videoCodec');
      if (next.audioSource case final audio? when audio.isNotEmpty) {
        extras['audio'] = audio;
      }
      if (next.videoCodec case final codec?) extras['videoCodec'] = codec;
      final start = state.position > previous ? state.position : previous;
      if (reason.contains('DECOD')) _preferredDecoder = null;
      await open(
        Media(
          next.parts.isEmpty ? next.videoSource : next.parts.first.url,
          extras: extras,
          start: start,
        ),
        parts: next.parts,
        play: true,
        vod: next,
        recovering: true,
      );
    } catch (error, trace) {
      assert(() {
        debugPrint('recovery failed: ${error.runtimeType}\n$trace');
        return true;
      }());
      if (active() ||
          (hasSource &&
              _generation == generation + 1 &&
              epoch == _epoch &&
              _requested)) {
        _failVod(reason);
      }
    } finally {
      if (_epoch == epoch) _recovering = false;
    }
  }

  Timer? _bufferWatch;
  bool _requested = false;
  int _bufferRetry = -1;

  void _cancelBufferWatch() {
    _bufferWatch?.cancel();
    _bufferWatch = null;
  }

  // Media3 can stay in BUFFERING indefinitely without reporting an error.
  // Count only time without progress on the current on-demand network source.
  // Pause, replacement and disposal invalidate any pending recovery.
  void _watchBuffer({bool progress = false}) {
    if (_vod != null) {
      _startVod();
      return;
    }
    if (progress || !_requested || !state.buffering) _cancelBufferWatch();
    if (!_requested ||
        !state.buffering ||
        _bufferWatch != null ||
        !hasSource ||
        lastFailure != null) {
      return;
    }
    final media = _source!;
    if (media.extras?['live'] == '1' ||
        !(media.uri.startsWith('https://') ||
            media.uri.startsWith('http://'))) {
      return;
    }
    final generation = _generation;
    _bufferWatch = Timer(const Duration(seconds: 20), () async {
      _bufferWatch = null;
      if (!hasSource ||
          _generation != generation ||
          !_requested ||
          !state.buffering ||
          lastFailure != null) {
        return;
      }
      if (_bufferRetry != generation) {
        _bufferRetry = generation + 1;
        try {
          await reload();
          return;
        } catch (_) {
          if (!hasSource ||
              _generation != generation + 1 ||
              !_requested ||
              lastFailure != null) {
            return;
          }
        }
      }
      // Stop the old load so it cannot start playing behind the retry prompt.
      const error = 'Media3 · BUFFERING_TIMEOUT';
      lastFailure = error;
      if (state.playing) playingController.add(false);
      state
        ..playing = false
        ..buffering = false;
      bufferingController.add(false);
      errorController.add(error);
      try {
        await stop();
      } on PlatformException {
        // The native surface may already have been released.
      }
    });
  }

  int _decoderRetry = -1;
  bool get decoderRetried => _decoderRetry == _generation;
  final caption = ValueNotifier<String>('');
  List<(int, int, String)> _cues = [];
  Future<void> _send(String op, [Map<String, dynamic> extra = const {}]) async {
    if ((_disposed || _current != this) && op != 'dispose') return;
    await _channel.invokeMethod<void>(op, {
      'id': id,
      'generation': _generation,
      ...extra,
    });
  }

  Future<void> _receive(MethodCall call) async {
    final m = call.arguments;
    if (m is! Map ||
        _disposed ||
        _current != this ||
        m['id'] != id ||
        m['generation'] != _generation) {
      return;
    }
    // A DASH audio renderer can advance for seconds before any video is
    // presented. Keep the resume/seek target until a real frame is visible.
    final waitingForVideo = _vod != null && (m['frameMs'] as int? ?? 0) < 0;
    if (call.method == 'failure') {
      if (lastFailure != null) return;
      _cancelBufferWatch();
      final code = 'Media3 · ${m["error"]}';
      lastFailure = code;
      if (m['position'] case final int offset
          when offset >= 0 && !waitingForVideo) {
        final end = state.duration.inMilliseconds;
        state.position = Duration(
          milliseconds: end > 0 && offset > end ? end : offset,
        );
      }
      if (_vod != null &&
          _requested &&
          tvPref('tv.recover', true) &&
          (code.contains('IO_') ||
              code.contains('DECOD') ||
              code.contains('FORMAT') ||
              code.contains('TIMEOUT'))) {
        lastFailure = null;
        state.buffering = true;
        bufferingController.add(true);
        _startVod();
        unawaited(_recoverVod('${m["error"]}'));
        return;
      }
      if (state.playing) playingController.add(false);
      if (state.buffering) bufferingController.add(false);
      state
        ..playing = false
        ..buffering = false;
      errorController.add(code);
      return;
    }
    if (call.method != 'state' || lastFailure != null) return;
    final length = m['duration'] as int;
    final ended = m['ended'] == true;
    // A short audio track can end before the first-frame watchdog fires.
    // Keep an explicit seek to the end, but never advance the queue just
    // because audio completed without a picture.
    final blankEnd = ended && length > state.position.inMilliseconds;
    if (waitingForVideo &&
        _requested &&
        (m['videoUnsupported'] == true || blankEnd)) {
      if (!_recovering) {
        // Pause only this native generation. The user's play request remains
        // active so the newly selected video can start normally.
        if (!ended) unawaited(_send('pause').catchError((Object _) {}));
        _startVod();
        unawaited(
          _recoverVod(
            m['videoUnsupported'] == true
                ? 'ERROR_CODE_DECODING_FORMAT_UNSUPPORTED'
                : 'FRAME_TIMEOUT',
          ),
        );
      }
      return;
    }
    final first = metrics.isEmpty;
    final wasPlaying = state.playing,
        wasBuffering = state.buffering,
        wasCompleted = state.completed;
    final position = state.position, buffer = state.buffer;
    metrics = m;
    state.playing = m['playing'] == true;
    state.completed = ended;
    state.buffering =
        m['buffering'] == true ||
        (waitingForVideo && _requested && m['ready'] == true);
    if (!waitingForVideo) {
      state.position = Duration(milliseconds: m['position']);
    }
    state.buffer = Duration(milliseconds: m['buffer']);
    if (_recovering &&
        m['ready'] == true &&
        (m['frameMs'] as int? ?? -1) >= 0 &&
        state.position > position &&
        !state.buffering) {
      // Original route recovered while the address refresh was in flight.
      _epoch++;
      _recovering = false;
    }
    if (ended) _requested = false;
    _watchBuffer(progress: state.position != position || state.buffer > buffer);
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
    final textureId = m['textureId'] as int? ?? -1;
    output.value = textureId < 0 || m['frameReady'] == true ? textureId : null;
    if (first || position != state.position) {
      positionController.add(state.position);
      _updateCaption();
    }
    if (first || buffer != state.buffer) bufferController.add(state.buffer);
    if (first || wasBuffering != state.buffering) {
      bufferingController.add(state.buffering);
    }
    if (first || wasPlaying != state.playing) {
      playingController.add(state.playing);
    }
    if (first || wasCompleted != ended) completedController.add(ended);
  }

  static Duration _startPosition(Media media) {
    final offset = media.start ?? Duration.zero;
    return offset.isNegative || media.extras?['live'] == '1'
        ? Duration.zero
        : offset;
  }

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    List<({String url, int durationMs})> parts = const [],
    NetworkSource? vod,
    bool recovering = false,
    bool preserveSubtitles = false,
  }) async {
    if (_disposed || _current != this) return;
    if (!recovering) {
      _stopVod();
      _watch.reset();
      _previousHosts = const [];
      lastRecovery = null;
    } else {
      _watch.reopened();
    }
    _vod = vod?.routes == null ? null : vod;
    _confirmRecovery =
        recovering &&
            _preferredDecoder == null &&
            _decoderMode == TvDecoderMode.preferred
        ? _vod?.onVideoStable
        : null;
    lastFailure = null;
    _cancelBufferWatch();
    _requested = play;
    _parts = parts;
    final media = playable as Media;
    // A named decoder belongs to one format. Keep it for seeks, retries and
    // same-format quality changes, never carry AVC hardware into HEVC/AV1.
    final codec = media.extras?['videoCodec'];
    if (_source?.extras?['videoCodec'] != codec) _preferredDecoder = null;
    _source = media;
    _generation++;
    // A transport retry changes the native generation, not the episode.
    // Keep the current track (including a pending user selection) through a
    // failed reopen, and invalidate it only when a different item is opened.
    if (!recovering && !preserveSubtitles) {
      _subtitleVersion++;
      _cues = [];
    }
    metrics = {};
    if ((output.value ?? -1) >= 0) output.value = null;
    if (state.playing) playingController.add(false);
    state
      ..width = 0
      ..height = 0
      ..position = _startPosition(media)
      ..buffer = Duration.zero
      ..duration = Duration.zero
      ..completed = false
      ..playing = false
      ..buffering = true;
    _updateCaption();
    completedController.add(false);
    bufferingController.add(true);
    final opening = _generation;
    final live = media.extras?['live'] == '1';
    final durations = tvSegmentDurations(
      parts.map((p) => p.durationMs),
      int.tryParse('${media.extras?['durationMs']}') ?? 0,
    );
    final openingRequest = _send('open', {
      'url': media.uri,
      if (_vod?.routes case final routes?)
        'vod': {
          ...routes,
          if (recovering && lastRecovery == 'BUFFERING_TIMEOUT')
            'avoid': _previousHosts,
          'preferredHost': tvPref('tv.preferredHost', ''),
          'failover': tvPref('tv.failover', true),
          'audioFallback': tvPref('tv.audioFallback', true),
          'warm': tvPref('tv.warmCdn', true),
          'diagnostic':
              tvPref('tv.flowLog', false) ||
              const bool.fromEnvironment('tv.flowLog'),
          'cache': tvPref('tv.cache', true) ? tvPref('tv.cacheMb', 512) : 0,
        },
      if (parts.isNotEmpty)
        'parts': [
          for (final (i, p) in parts.indexed)
            {'url': p.url, 'durationMs': durations[i]},
        ],
      'audio': media.extras?['audio'],
      'live': live,
      'ua': userAgent,
      'play': play,
      'offset': state.position.inMilliseconds,
      'volume': state.volume / 100,
      'balance': _balance,
      'rate': state.rate,
      'render': renderMode,
      'videoCodec': ?codec,
      if (_preferredDecoder != null) 'preferredDecoder': _preferredDecoder,
      'software': _decoderMode == .software,
      'compatibility': _decoderMode == .compatible,
      'ipv4': tvActiveNetwork.ipv4,
      if (tvMediaProxy case final proxy?
          when !media.uri.startsWith('file:')) ...{
        'proxyHost': proxy.host,
        'proxyPort': proxy.port,
      },
      'buffer': (live ? Pref.liveBufferSec : Pref.bufferSec).round(),
      'mb':
          (live
                  ? (Pref.liveBufferSize > 0
                        ? Pref.liveBufferSize
                        : Pref.bufferSize * 2)
                  : Pref.bufferSize)
              .round(),
    });
    if (_vod != null) {
      await openingRequest.timeout(
        const Duration(seconds: 6),
        onTimeout: () {
          if (hasSource && _generation == opening) _failVod('OPEN_TIMEOUT');
        },
      );
    } else {
      await openingRequest;
    }
    if (opening == _generation) _watchBuffer();
  }

  // Some codecs fail while flushing a seek or changing resolution. Reopen
  // once with a fresh native decoder. A second failure must reach the user.
  bool tryRecoverDecoder(String event, {required bool play}) {
    // Routed VOD already ran through _recoverVod. A second recovery here
    // would reset its attempt counter on every terminal decoder error.
    if (!hasSource ||
        _vod != null ||
        decoderRetried ||
        event != lastFailure ||
        event != 'Media3 · ERROR_CODE_DECODING_FAILED' ||
        _source?.extras?['live'] == '1') {
      return false;
    }
    final target = _decoderRetry = _generation + 1;
    unawaited(
      reload(play: play).catchError((Object _) {
        if (!hasSource || _generation != target || lastFailure != null) return;
        lastFailure = event;
        state
          ..playing = false
          ..buffering = false;
        bufferingController.add(false);
        errorController.add(event);
      }),
    );
    return true;
  }

  /// Keep the override on this player only. A menu opened on a previous
  /// episode is never allowed to restart its successor.
  Future<void> changeDecoder(
    TvDecoderMode mode,
    int expectedGeneration, {
    bool? play,
    String? preferredDecoder,
  }) async {
    if ((mode == _decoderMode && preferredDecoder == _preferredDecoder) ||
        _disposed ||
        _current != this ||
        _source == null ||
        expectedGeneration != _generation) {
      return;
    }
    _decoderMode = mode;
    _preferredDecoder = preferredDecoder;
    await reload(play: play ?? (state.playing || lastFailure != null));
  }

  Future<void> reload({bool play = true}) async {
    if (_source case final src?) {
      await open(
        src.extras?['live'] == '1' ? src : src.copyWith(start: state.position),
        play: play,
        parts: _parts,
        vod: _vod,
        preserveSubtitles: true,
      );
    }
  }

  @override
  Future<void> play() {
    _requested = true;
    _watchBuffer();
    return _send('play');
  }

  @override
  Future<void> pause() {
    _stopVod();
    _watch.reset();
    _requested = false;
    _cancelBufferWatch();
    return _send('pause');
  }

  @override
  Future<void> stop() {
    _stopVod();
    _requested = false;
    _cancelBufferWatch();
    return _send('stop');
  }

  @override
  Future<void> playOrPause() => state.playing ? pause() : play();
  @override
  Future<void> seek(Duration duration) {
    _stopVod();
    _watch.reset();
    _watchBuffer(progress: true);
    final target = duration.isNegative
        ? Duration.zero
        : state.duration > Duration.zero && duration > state.duration
        ? state.duration
        : duration;
    if (_vod != null && (metrics['frameMs'] as int? ?? -1) < 0) {
      state.position = target;
      positionController.add(target);
      _updateCaption();
    }
    return _send('seek', {'value': target.inMilliseconds});
  }

  @override
  Future<void> setRate(double rate) async {
    final previous = state.rate, generation = _generation;
    state.rate = rate;
    try {
      await _send('rate', {'value': rate});
    } catch (_) {
      if (generation == _generation && state.rate == rate) {
        state.rate = previous;
      }
      rethrow;
    }
  }

  @override
  Future<void> setVolume(double volume) {
    state.volume = volume.clamp(0, 100).toDouble();
    return _send('volume', {'value': state.volume / 100});
  }

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    if (_disposed || _current != this) return;
    final rev = ++_subtitleVersion;
    if (!track.uri) {
      _cues = [];
      caption.value = '';
      return;
    }
    final raw = track.id.startsWith('memory://')
        ? track.id.substring(9)
        : await (track.id.startsWith('file:')
                  ? File.fromUri(Uri.parse(track.id))
                  : File(track.id))
              .readAsString();
    if (_disposed || _current != this || rev != _subtitleVersion) return;
    final cues = raw.length > 32768
        ? await compute(tvVttCues, raw)
        : tvVttCues(raw);
    if (_disposed || _current != this || rev != _subtitleVersion) return;
    if (cues.isEmpty) throw const FormatException('没有有效的字幕内容');
    _cues = cues;
    _updateCaption();
  }

  int _subtitleDelayMs = 0;
  int get subtitleDelayMs => _subtitleDelayMs;
  set subtitleDelayMs(int delay) {
    if (_disposed) return;
    _subtitleDelayMs = delay;
    _updateCaption();
  }

  void _updateCaption() {
    final t = state.position.inMilliseconds - _subtitleDelayMs;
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
    _stopVod();
    _cancelBufferWatch();
    if (_current == this) {
      _current = null;
      _channel.setMethodCallHandler(null);
    }
    output.dispose();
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
          if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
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
                child: ValueListenableBuilder<int?>(
                  valueListenable: player.output,
                  builder: (_, id, _) {
                    if (id == null) {
                      return const ColoredBox(color: Colors.black);
                    }
                    return id < 0 ? platform : Texture(textureId: id);
                  },
                ),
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
                      textScaler: TextScaler.linear(
                        config.textScaleFactor ?? 1,
                      ),
                    ),
                  Text(
                    value,
                    style: config.style,
                    textAlign: config.textAlign,
                    textScaler: TextScaler.linear(config.textScaleFactor ?? 1),
                  ),
                ],
              ),
            ),
          ),
  );
}

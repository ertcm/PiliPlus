import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:flutter/services.dart';

/// Media3 caches the queries too. Share one lookup across concurrent TV pages
/// and let a slow vendor codec service finish without blocking first playback.
class TvVideoCodecs {
  static const _channel = MethodChannel('piliplus.tv/media');
  Future<Map<VideoDecodeFormatType, bool>>? _pending;
  Map<VideoDecodeFormatType, bool> _known = const {};

  Future<Map<VideoDecodeFormatType, bool>> _query() async {
    try {
      final answer = await _channel.invokeMapMethod<String, bool>(
        'codecSupport',
      );
      if (answer == null || !answer.containsValue(true)) return const {};
      return _known = {
        for (final codec in VideoDecodeFormatType.values)
          if (answer[codec.name] case final bool supported) codec: supported,
      };
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    } finally {
      _pending = null;
    }
  }

  Future<Map<VideoDecodeFormatType, bool>> probe() {
    if (_known.isNotEmpty) return Future.value(_known);
    return (_pending ??= _query()).timeout(
      const Duration(milliseconds: 350),
      onTimeout: () => const {},
    );
  }
}

final tvVideoCodecs = TvVideoCodecs();

/// Only reuse a fallback for the same item, quality, decoder mode and
/// original choice. Never store addresses or preferences on disk.
class TvCodecHints {
  TvCodecHints({int Function()? clock}) : _clock = clock ?? _monotonic;
  static final _watch = Stopwatch()..start();
  static int _monotonic() => _watch.elapsedMilliseconds;
  final int Function() _clock;
  final _hints =
      <
        int,
        ({
          int quality,
          int decoder,
          int time,
          VideoDecodeFormatType original,
          VideoDecodeFormatType working,
        })
      >{};

  void Function()? afterRecovery({
    required int cid,
    required int quality,
    required int decoder,
    required VideoDecodeFormatType original,
    required VideoDecodeFormatType working,
    required String reason,
  }) {
    if (cid <= 0 ||
        quality <= 0 ||
        original == working ||
        (reason != 'FRAME_STALL' && !reason.startsWith('ERROR_CODE_DECOD'))) {
      return null;
    }
    return () {
      _hints.remove(cid);
      if (_hints.length >= 16) _hints.remove(_hints.keys.first);
      _hints[cid] = (
        quality: quality,
        decoder: decoder,
        time: _clock(),
        original: original,
        working: working,
      );
    };
  }

  VideoDecodeFormatType? lookup({
    required int cid,
    required int quality,
    required int decoder,
    required VideoDecodeFormatType original,
  }) {
    final hint = _hints[cid];
    if (hint == null) return null;
    if (_clock() - hint.time >= const Duration(minutes: 30).inMilliseconds) {
      _hints.remove(cid);
      return null;
    }
    if (hint.quality != quality ||
        hint.decoder != decoder ||
        hint.original != original) {
      return null;
    }
    return hint.working;
  }
}

final tvCodecHints = TvCodecHints();

/// Preserve manual choices. With automatic switching, include a supported
/// alternative even if the saved preference list only names AVC and AV1.
List<VideoDecodeFormatType> tvCodecOrder(
  List<VideoDecodeFormatType> preferred,
  Map<VideoDecodeFormatType, bool> support, {
  VideoDecodeFormatType? current,
  bool switchCodec = false,
}) {
  final options = <VideoDecodeFormatType>{
    if (switchCodec && current != VideoDecodeFormatType.AVC)
      VideoDecodeFormatType.AVC,
    if (!switchCodec && current != null) current,
    ...preferred,
    for (final codec in const [
      VideoDecodeFormatType.AVC,
      VideoDecodeFormatType.HEVC,
      VideoDecodeFormatType.AV1,
    ])
      if (support[codec] == true) codec,
  };
  // An unknown answer is not a reason to suppress a user preference.
  return [
    for (final codec in options)
      if ((!switchCodec || codec != current) && support[codec] != false) codec,
    if (switchCodec && current != null && support[current] != false) current,
    for (final codec in {...options, ?current})
      if (support[codec] == false) codec,
  ];
}

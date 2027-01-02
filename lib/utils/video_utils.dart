import 'dart:async' show unawaited;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart'
    show AudioItem, VideoItem, FormatItem, PlayUrlModel, BaseItemExt;
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart'
    show ProgressivePart, progressivePlaylist;
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

(String userAgent, String? referer) playerHeaders(bool grpc) {
  if (grpc) return const (Constants.userAgentApp, null);
  return const (BrowserUa.pc, HttpString.baseUrl);
}

typedef ResolvedVideoStreams = ({
  VideoItem video,
  VideoDecodeFormatType codec,
  String videoUrl,
  String audioUrl,
  AudioQuality? audio,
  List<ProgressivePart> parts,
});

abstract final class VideoUtils {
  static CDNService cdnService = Pref.defaultCDNService;
  static String? liveCdnUrl = Pref.liveCdnUrl;
  static bool disableAudioCDN = Pref.disableAudioCDN;

  static const _proxyTf = 'proxy-tf-all-ws.bilivideo.com';

  static final _mirrorRegex = RegExp(
    r'^https?://(?:upos-\w+-(?!302)\w+|(?:upos|proxy)-tf-[^/]+)\.(?:bilivideo|akamaized)\.(?:com|net)(?::\d{1,5})?/upgcxcode',
  );

  static final _mCdnTfRegex = RegExp(
    r'^https?://(?:(?:(?:\d{1,3}\.){3}\d{1,3}|[^/]+\.mcdn\.bilivideo\.(?:com|cn|net))(?:\:\d{1,5})?/v\d/resource)',
  );

  static bool boundedAkamai(String video, String? audio) {
    bool matches(String s) => Uri.tryParse(s)?.host == CDNService.akamai.host;
    return matches(video) && (audio == null || audio.isEmpty || matches(audio));
  }

  static String getCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    bool isAudio = false,
  }) {
    defaultCDNService ??= cdnService;

    if (defaultCDNService == CDNService.baseUrl || isAudio && disableAudioCDN) {
      return urls.first;
    }

    if (defaultCDNService == CDNService.akamai) {
      // Akamai URLs have their own signature (e.g. hdnts). Replacing another
      // CDN's host preserves the wrong signature and results in HTTP 403.
      // Keep the API-provided URL intact, including its encoded query string.
      return urls.firstWhere(
        (url) => Uri.tryParse(url)?.host == CDNService.akamai.host,
        orElse: () => urls.first,
      );
    }

    String? overseas;
    String? mcdnTf;
    String? mcdnUpgcxcode;

    String last = '';
    for (final url in urls) {
      last = url;
      // Domestic mirrors cannot serve an Akamai-signed URL. Prefer another
      // source if available, otherwise keep the exact URL supplied by the API.
      if (Uri.tryParse(url)?.host == CDNService.akamai.host) {
        overseas ??= url;
        continue;
      }
      if (_mirrorRegex.hasMatch(url)) {
        final uri = Uri.parse(url);
        if (uri.queryParameters['os'] == 'mcdn') {
          // upos-sz-mirrorcoso1.bilivideo.com os=mcdn
          mcdnUpgcxcode = url;
        } else {
          if (defaultCDNService == CDNService.backupUrl) {
            return _standardPort(url);
          }
          return _mirror(_standardPort(url), uri, defaultCDNService.host);
        }
      }

      if (_mCdnTfRegex.hasMatch(url)) {
        mcdnTf = url;
        continue;
      }

      // upos-\w*-302.* & bcache & mcdn host but upgcxcode path
      if (url.contains('/upgcxcode/')) {
        mcdnUpgcxcode = url;
        continue;
      }

      // may be deprecated
      if (url.contains('szbdyd.com')) {
        final uri = Uri.parse(url);
        final hostname =
            uri.queryParameters['xy_usource'] ?? defaultCDNService.host;
        return uri
            .replace(scheme: 'https', host: hostname, port: 443)
            .toString();
      }
    }

    return mcdnUpgcxcode == null
        ? mcdnTf == null
              ? overseas ?? last
              : Uri(
                  scheme: 'https',
                  host: _proxyTf,
                  queryParameters: {'url': mcdnTf},
                ).toString()
        : _mirror(
            mcdnUpgcxcode,
            Uri.parse(mcdnUpgcxcode),
            defaultCDNService.host ?? CDNService.ali.host,
          );
  }

  // Keep the signed path and query byte-for-byte, including repeated keys.
  static String _standardPort(String url) => url.replaceFirstMapped(
    RegExp(r'^(https://[^/:]+):[0-9]{1,5}/'),
    (m) => '${m[1]}/',
  );

  static String _mirror(String source, Uri uri, String? target) {
    if (target == null || uri.host == target || uri.userInfo.isNotEmpty) {
      return source;
    }
    // Avoid normalizing the case of percent escapes in the signed path/query.
    final begin = source.indexOf('://') + 3;
    if (begin < 3 || uri.host.isEmpty || !source.startsWith(uri.host, begin)) {
      return source;
    }
    return source.replaceRange(begin, begin + uri.host.length, target);
  }

  static String getLiveCdnUrl(CodecItem e, {int index = 0}) {
    final urlInfo = e.urlInfo.getOrFirst(index);
    return (liveCdnUrl ?? urlInfo.host) + e.baseUrl + urlInfo.extra;
  }

  /// Resolve every selected address before replacing the current source. A
  /// rejected translation or refresh should leave the old media intact.
  static ResolvedVideoStreams resolveStreams(
    PlayUrlModel model, {
    required int quality,
    required int audioQuality,
    required List<VideoDecodeFormatType> codecs,
  }) {
    final dash = model.dash;
    final videos = dash?.video;
    if (videos != null && videos.isNotEmpty) {
      final (_, _, codec, video) = findTargetVideo(
        videos,
        quality,
        model.acceptQuality,
        model.supportFormats ?? const [],
        codecs,
      );
      final tracks = dash?.audio;
      final audio = tracks == null || tracks.isEmpty
          ? null
          : findTargetAudio(tracks, audioQuality);
      return (
        video: video,
        codec: codec,
        videoUrl: getCdnUrl(video.playUrls),
        audioUrl: audio == null ? '' : getCdnUrl(audio.playUrls, isAudio: true),
        audio: audio == null ? null : AudioQuality.fromCode(audio.id),
        parts: const <ProgressivePart>[],
      );
    }
    final sources = model.durl;
    if (sources == null || sources.isEmpty) {
      throw const FormatException('当前视频暂无可用播放地址');
    }
    if (sources.any((s) => s.playUrls.isEmpty)) {
      throw const FormatException('视频片段地址缺失');
    }
    final parts = <ProgressivePart>[
      if (sources.length > 1)
        for (final s in sources)
          (url: getCdnUrl(s.playUrls), durationMs: s.length ?? 0),
    ];
    final url = parts.isEmpty
        ? getCdnUrl(sources.single.playUrls)
        : progressivePlaylist(parts);
    final code =
        model.quality ??
        model.supportFormats?.firstOrNull?.quality ??
        VideoQuality.clear480.code;
    return (
      video: VideoItem(
        id: code,
        baseUrl: url,
        codecs: 'avc1',
        quality: VideoQuality.fromFormat(code, model.supportFormats),
      ),
      codec: VideoDecodeFormatType.AVC,
      videoUrl: url,
      audioUrl: '',
      audio: null,
      parts: parts,
    );
  }

  /// Missing lower qualities should not delay the first frame when the
  /// preferred stream is already available. A late result can still populate
  /// the selector, but must never switch an active stream by itself.
  static Future<void> supplementQualities(
    PlayUrlModel model,
    int preferred,
    Future<List<VideoItem>?> Function(int) load, {
    required bool Function() current,
    bool waitForAll = false,
  }) async {
    final missing = model.missingVideoQualityBelowHighest;
    if (missing < 0) return;
    final videos = model.dash!.video!;
    final available = videos.availableVideoQualities;
    final known = {
      ...available,
      for (final f in model.supportFormats ?? const <FormatItem>[])
        if (f.quality case final q? when q > 0 && q <= missing) q,
    };
    final best = known
        .toList(growable: false)
        .findTargetMedia((q) => q, preferred);
    final need = !available.contains(best);
    Future<void> supplement() async {
      try {
        final extra = await load(need && !waitForAll ? best : missing);
        if (current() && identical(videos, model.dash?.video)) {
          videos.merge(extra);
        }
      } catch (_) {
        // Supplementation is optional. Leave all original streams available.
      }
    }

    final request = supplement();
    if (waitForAll) {
      await request;
    } else if (need) {
      await request.timeout(const Duration(seconds: 3), onTimeout: () {});
    } else {
      unawaited(request);
    }
  }

  static VideoDecodeFormatType selectCodec(
    Iterable<String> codecs,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    if (preferCodecs.isNotEmpty) {
      int bestIndex = preferCodecs.length;
      for (final e in codecs) {
        for (int i = 0; i < bestIndex; i++) {
          if (preferCodecs[i].codes.any(e.startsWith)) {
            bestIndex = i;
            if (bestIndex == 0) {
              return preferCodecs[0];
            }
            break;
          }
        }
      }
      if (bestIndex < preferCodecs.length) {
        return preferCodecs[bestIndex];
      }
    }
    for (final code in codecs) {
      for (final type in VideoDecodeFormatType.values) {
        if (type.codes.any(code.startsWith)) return type;
      }
    }
    return VideoDecodeFormatType.AVC;
  }

  static (
    int targetQuality,
    FormatItem targetFormat,
    VideoDecodeFormatType targetDecode,
    VideoItem targetVideo,
  )
  findTargetVideo(
    List<VideoItem> videoList,
    int preferQuality,
    List<int>? acceptQuality,
    List<FormatItem> supportFormats,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    if (videoList.isEmpty) throw const FormatException('没有可用的视频流');
    // accept_quality can include unavailable paid or unsupported tiers. The
    // actual DASH streams, including supplementary results, are authoritative.
    final targetQuality = videoList
        .findTargetMedia((e) => e.id, preferQuality)
        .id;
    final candidates = videoList.where((e) => e.id == targetQuality);
    final targetFormat = supportFormats.firstWhere(
      (e) => e.quality == targetQuality,
      orElse: () => FormatItem(quality: targetQuality),
    );
    final codecs = candidates
        .map((e) => e.codecs)
        .nonNulls
        .where((c) => c.isNotEmpty);
    final targetDecode = selectCodec(
      codecs.isNotEmpty ? codecs : targetFormat.codecs ?? const [],
      preferCodecs,
    );
    final targetVideo = candidates.firstWhere(
      (e) => targetDecode.codes.any((e.codecs ?? '').startsWith),
      orElse: () => candidates.first,
    );
    return (targetVideo.id, targetFormat, targetDecode, targetVideo);
  }

  static AudioItem findTargetAudio(
    List<AudioItem> audioList,
    int preferQuality,
  ) {
    assert(audioList.isNotEmpty);

    final preferredRank = AudioQuality.fromCode(preferQuality).rank;
    return audioList.findTargetMedia(
      (audio) => AudioQuality.fromCode(audio.id).rank,
      preferredRank,
    );
  }
}

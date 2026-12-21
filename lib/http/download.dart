import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/bili_download_media_file_info.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show CancelToken;

abstract final class DownloadHttp {
  static const String referer = "https://www.bilibili.com/";
  static const String userAgent = "Bilibili Freedoooooom/MarkII";

  /// The detail API rounds UGC durations to whole seconds. Use the media
  /// clock when available, including files whose part metadata is missing.
  static int mediaDuration(PlayUrlModel response, int fallback) {
    final length = response.timeLength;
    if (length != null && length > 0) return length;
    final parts = response.durl;
    if (parts != null &&
        parts.isNotEmpty &&
        parts.every((f) => (f.length ?? 0) > 0)) {
      return parts.fold<int>(0, (total, f) => total + f.length!);
    }
    if (fallback > 0) return fallback;
    final seconds = response.dash?.duration;
    return seconds != null && seconds > 0 ? seconds * 1000 : 0;
  }

  static Future<BiliDownloadMediaInfo> getVideoUrl({
    required BiliDownloadEntryInfo entry,
    SourceInfo? source,
    PageInfo? pageData,
    EpInfo? ep,
    CancelToken? cancelToken,
  }) async {
    final isLogin = Accounts.get(AccountType.video).isLogin;
    final res = await VideoHttp.videoUrl(
      avid: entry.avid,
      bvid: entry.bvid,
      cid: entry.cid,
      seasonId: entry.seasonId,
      epid: ep?.episodeId,
      qn: entry.preferedVideoQuality,
      tryLook: MysteryUnlock.useGuestPreview(
        loggedIn: isLogin,
        prefer1080: Pref.p1080,
      ),
      videoType: switch (ep?.from) {
        'pugv' => VideoType.pugv,
        != null when isLogin => VideoType.pgc,
        _ => VideoType.ugc,
      },
      voiceBalance: true,
      cancelToken: cancelToken,
    );
    // Cancellation can also arrive after the HTTP response, before resuming
    // this function. Never patch a paused or restarted entry in that case.
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    if (res case Success(:final response)) {
      final dash = response.dash;

      // segments
      if (ep != null && response.clipInfoList != null) {
        entry.segments = response.clipInfoList;
      }
      if (response.volume != null) entry.volume = response.volume;
      entry.totalTimeMilli = mediaDuration(response, entry.totalTimeMilli);

      if (dash != null && dash.video?.isNotEmpty == true) {
        final (
          int targetQuality,
          FormatItem targetFormat,
          VideoDecodeFormatType targetDecode,
          VideoItem videoDash,
        ) = VideoUtils.findTargetVideo(
          dash.video!,
          entry.preferedVideoQuality,
          response.acceptQuality,
          response.supportFormats ?? const [],
          Pref.preferCodecs,
        );
        final videoUrl = VideoUtils.getCdnUrl(videoDash.playUrls);

        entry
          ..mediaType = 2
          ..hasDashAudio = false
          ..audioQuality = null
          ..progressiveDurations = const []
          ..typeTag = targetQuality.toString()
          ..videoQuality = targetQuality
          ..preferedVideoQuality = targetQuality
          ..qualityPithyDescription =
              targetFormat.displayDesc ??
              VideoQuality.fromCode(targetQuality).shortDesc;

        final Type2File videoFile = Type2File(
          id: videoDash.id,
          baseUrl: videoUrl,
          bandwidth: videoDash.bandWidth ?? 0,
          codecid: videoDash.codecid ?? 0,
          size: 0,
          md5: '',
          noRexcode: false,
          frameRate: videoDash.frameRate ?? '',
          width: videoDash.width ?? 1,
          height: videoDash.height ?? 1,
          dashDrmType: 0,
        );
        List<Type2File>? audioFileList;
        final List<AudioItem>? audioList = dash.audio;
        if (audioList != null && audioList.isNotEmpty) {
          final preferAudioQa =
              entry.preferedAudioQuality ?? Pref.defaultAudioQa;
          final audioDash = VideoUtils.findTargetAudio(
            audioList,
            preferAudioQa,
          );
          final audioUrl = VideoUtils.getCdnUrl(
            audioDash.playUrls,
            isAudio: true,
          );
          audioFileList = [
            Type2File(
              id: audioDash.id,
              baseUrl: audioUrl,
              bandwidth: audioDash.bandWidth ?? 0,
              codecid: audioDash.codecid ?? 0,
              size: 0,
              md5: '',
              noRexcode: false,
              frameRate: audioDash.frameRate ?? '',
              width: audioDash.width ?? 1,
              height: audioDash.height ?? 1,
              dashDrmType: 0,
            ),
          ];
          entry
            ..hasDashAudio = true
            ..audioQuality = audioDash.id;
        }
        return Type2(
          duration:
              dash.duration ?? ((response.timeLength ?? 0) / 1000).round(),
          video: [videoFile],
          audio: audioFileList,
          referer: referer,
          userAgent: userAgent,
        );
      } else {
        final files = response.durl;
        if (files == null ||
            files.isEmpty ||
            files.any((file) => file.playUrls.isEmpty)) {
          throw const FormatException('没有可供缓存的视频流');
        }
        final List<Type1Segment> segmentList = [
          for (final (index, file) in files.indexed)
            Type1Segment(
              backupUrls: [],
              bytes: file.size ?? 0,
              duration: file.length ?? 0,
              md5: '',
              metaUrl: '',
              order: file.order ?? index + 1,
              url: VideoUtils.getCdnUrl(file.playUrls),
            ),
        ];
        final FormatItem? formatItem = response.supportFormats
            ?.firstWhereOrNull((e) => e.quality == response.quality);
        final targetVideoQa =
            formatItem?.quality ??
            response.quality ??
            VideoQuality.clear480.code;
        final description =
            formatItem?.displayDesc ??
            VideoQuality.safeFromCode(targetVideoQa)?.shortDesc ??
            '原始画质';

        entry
          ..mediaType = 1
          ..hasDashAudio = false
          ..audioQuality = null
          ..progressiveDurations = [
            for (final part in segmentList) part.duration,
          ]
          ..typeTag = targetVideoQa.toString()
          ..videoQuality = targetVideoQa
          ..preferedVideoQuality = targetVideoQa
          ..qualityPithyDescription = description;

        final List<Type1PlayerCodecConfig> playerCodecConfigList = [
          Type1PlayerCodecConfig(
            player: "IJK_PLAYER",
            useIjkMediaCodec: false,
          ),
          Type1PlayerCodecConfig(
            player: "ANDROID_PLAYER",
            useIjkMediaCodec: false,
          ),
        ];

        return Type1(
          from: pageData?.from ?? ep?.from,
          quality: entry.preferedVideoQuality,
          typeTag: entry.typeTag,
          description: description,
          playerCodecConfigList: playerCodecConfigList,
          segmentList: segmentList,
          parseTimestampMilli: 0,
          availablePeriodMilli: 0,
          isDownloaded: false,
          isResolved: true,
          timeLength: entry.totalTimeMilli,
          marlinToken: '',
          videoCodecId: 0,
          videoProject: true,
          format: response.format ?? 'mp4',
          playerError: 0,
          needVip: false,
          needLogin: false,
          intact: false,
          referer: referer,
          userAgent: userAgent,
        );
      }
    } else {
      throw res.toString();
    }
  }
}

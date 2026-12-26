import 'dart:async';
import 'dart:io' show Platform, File;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/modal_bottom_sheet_layout.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart'
    show PlaylistSource;
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/tv/media3.dart' show TvDecoderMode, TvMedia3;
import 'package:PiliPlus/pages/tv/play_info.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart' show tvSourceHint;
import 'package:PiliPlus/pages/tv/video_codecs.dart';
import 'package:PiliPlus/pages/tv/vtt.dart' show tvSubtitleIndex;
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_pbp/data.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/models_new/video/video_stein_edgeinfo/data.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/pages/common/publish/publish_route.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/medialist/view.dart';
import 'package:PiliPlus/pages/video/note/view.dart';
import 'package:PiliPlus/pages/video/post_panel/view.dart';
import 'package:PiliPlus/pages/video/send_danmaku/view.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:PiliPlus/utils/extension/nested_scroll_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show Options, CancelToken;
import 'package:PiliPlus/pages/video/play_info_request.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart'
    show ExtendedNestedScrollViewState;
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' hide Subtitle;

typedef SubtitleData = ({bool isData, String id});

class VideoDetailController extends GetxController
    with GetTickerProviderStateMixin, BlockMixin {
  /// 路由传参
  late final Map args;
  late String bvid;
  late int aid;
  late final RxInt cid;
  int? epId;
  int? seasonId;
  int? pgcType;
  late final String heroTag;
  late final RxString cover;

  // 视频类型 默认投稿视频
  late final VideoType videoType;
  @override
  late final isUgc = videoType == VideoType.ugc;
  VideoType? _actualVideoType;
  late final localIntroCtr = Get.find<LocalIntroController>(tag: heroTag);
  late final ugcIntroCtr = Get.find<UgcIntroController>(tag: heroTag);
  late final pgcIntroCtr = Get.find<PgcIntroController>(tag: heroTag);

  // 页面来源 稍后再看 收藏夹
  late bool isPlayAll;
  late SourceType sourceType;
  late BiliDownloadEntryInfo entry;
  @override
  late bool isFileSource;
  late bool _mediaDesc = false;
  late final RxList<MediaListItemModel> mediaList = <MediaListItemModel>[].obs;
  late String watchLaterTitle;

  /// tabs相关配置
  late TabController tabCtr;

  // 请求返回的视频信息
  PlayUrlModel data = PlayUrlModel();
  final RxBool videoState = false.obs;

  /// 播放器配置 画质 音质 解码格式
  final Rxn<VideoQuality> currentVideoQa = Rxn<VideoQuality>();
  AudioQuality? currentAudioQa;
  late VideoDecodeFormatType currentDecodeFormats;

  // 是否开始自动播放 存在多p的情况下，第二p需要为true
  final RxBool _autoPlay = Pref.autoPlayEnable.obs;

  final videoPlayerKey = GlobalKey();
  final childKey = GlobalKey<MiniScaffoldState>();

  final plPlayerController = PlPlayerController.getInstance()
    ..brightness.value = -1;
  bool get setSystemBrightness => plPlayerController.setSystemBrightness;
  bool get removeSafeArea => plPlayerController.removeSafeArea;
  double get uiScale => plPlayerController.uiScale;

  late VideoItem firstVideo;
  String? videoUrl;
  List<({String url, int durationMs})> _videoParts = const [];
  int _sourceRequest = 0, _subtitleRequest = 0;
  bool tvCovered = false;
  CancelToken? _qualityRequest, _manualQualityRequest, _subtitleToken;

  void coverTvPlayer() {
    tvCovered = true;
    _playInfoRequest.interrupt();
    _qualityRequest?.cancel();
    _manualQualityRequest?.cancel();
    _sourceRequest++;
    _subtitleRequest++;
    _subtitleToken?.cancel();
    isQuerying = false;
  }

  String? audioUrl;
  Duration? defaultST;
  Duration? playedTime;
  String playedTimePos(bool hasParams) {
    final pos = playedTime?.inMilliseconds;
    if (pos != null && pos > 0) {
      return '${hasParams ? '&' : '?'}t=${pos / 1000}';
    }
    return '';
  }

  // 亮度
  double? brightness;

  int? _rotate = PlatformUtils.isDesktop ? 0 : null;
  int calcRotate(int value) => (_rotate! + value) % 360;
  set rotate(int value) {
    if (_rotate == value) return;
    final player = plPlayerController.videoPlayerController;
    if (player is! NativePlayer) return;
    _rotate = value;
    player.setProperty('video-rotate', _rotate.toString());
  }

  VoidCallback? onShowSettingSheet;
  AnimationController? _toolbarAnimCtr;
  AnimationController get toolbarAnimCtr =>
      _toolbarAnimCtr ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 100),
      );

  Box setting = GStorage.setting;

  // 预设的解码格式
  late List<VideoDecodeFormatType> preferCodecs = Pref.preferCodecs;

  bool get showReply => isFileSource
      ? false
      : isUgc
      ? plPlayerController.showVideoReply
      : plPlayerController.showBangumiReply;

  bool get showRelatedVideo =>
      isFileSource ? false : plPlayerController.showRelatedVideo;

  ScrollController? introScrollCtr;
  ScrollController get effectiveIntroScrollCtr =>
      introScrollCtr ??= ScrollController();

  PlayerStatus? playerStatus;

  late final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  late final RxBool isVertical;
  late final RxDouble scrollRatio = 0.0.obs;

  ScrollController? _scrollCtr;
  ScrollController get scrollCtr => _scrollCtr ??= ScrollController();

  late double minVideoHeight;
  late double maxVideoHeight;
  late double videoHeight;
  double? tmpVideoHeight;
  late double lastPinnedHeight = maxVideoHeight;

  void onSetVideoConstraints(
    double videoHeight,
    double minVideoHeight,
    double maxVideoHeight,
  ) {
    this.videoHeight = videoHeight;
    this.minVideoHeight = minVideoHeight;
    this.maxVideoHeight = maxVideoHeight;
  }

  void refreshPage() {
    scrollKey.currentState?.refresh();
  }

  void animToTop([_]) {
    scrollKey.currentState?.animToTop();
  }

  bool _needRefreshOnDimensionChanged(bool isVertical) {
    if (isFullScreen) {
      if (PlatformUtils.isMobile) {
        plPlayerController.changeOrientation(isVertical: isVertical);
      }
      return false;
    }
    return true;
  }

  @pragma('vm:notify-debugger-on-exception')
  void _setVideoHeight() {
    try {
      var width = firstVideo.width;
      var height = firstVideo.height;
      if (width == null || height == null) {
        if (isUgc && !isFileSource) {
          final cid = this.cid.value;
          final part = ugcIntroCtr.videoDetail.value.pages?.firstWhereOrNull(
            (e) => e.cid == cid,
          );
          if (part != null) {
            final dimension = part.dimension!;
            width = dimension.width!;
            height = dimension.height!;
          } else {
            return;
          }
        } else {
          return;
        }
      }
      final newIsVertical = height > width;
      if (_scrollCtr?.hasClients != true) {
        videoHeight = newIsVertical ? maxVideoHeight : minVideoHeight;
        if (isVertical.rawValue != newIsVertical) {
          isVertical.value = newIsVertical;
          _needRefreshOnDimensionChanged(newIsVertical);
        }
        return;
      }
      if (isVertical.rawValue != newIsVertical) {
        isVertical.value = newIsVertical;
        final newVideoHeight = newIsVertical ? maxVideoHeight : minVideoHeight;
        if (videoHeight != newVideoHeight) {
          if (newVideoHeight > videoHeight) {
            // current minVideoHeight
            videoHeight = maxVideoHeight;
            if (_needRefreshOnDimensionChanged(newIsVertical)) {
              tmpVideoHeight = maxVideoHeight;
              refreshPage();
            }
          } else {
            // current maxVideoHeight
            final currentHeight = (maxVideoHeight - scrollCtr.offset)
                .toPrecision(2);
            double minVideoHeightPrecise = minVideoHeight.toPrecision(2);
            if (currentHeight == minVideoHeightPrecise) {
              videoHeight = minVideoHeight;
              if (_needRefreshOnDimensionChanged(newIsVertical)) {
                tmpVideoHeight = minVideoHeight;
                refreshPage();
              }
            } else if (currentHeight < minVideoHeightPrecise) {
              // expand
              videoHeight = minVideoHeight;
              if (_needRefreshOnDimensionChanged(newIsVertical)) {
                tmpVideoHeight = minVideoHeight;
                refreshPage();
              }
            } else {
              // collapse
              videoHeight = minVideoHeight;
              if (_needRefreshOnDimensionChanged(newIsVertical)) {
                tmpVideoHeight = minVideoHeight;
                refreshPage();
              }
            }
          }
        }
      } else {
        if (scrollCtr.offset != 0 && autoPlay) {
          tmpVideoHeight = maxVideoHeight;
          refreshPage();
        }
      }
    } catch (_) {}
  }

  final isLoginVideo = Accounts.get(AccountType.video).isLogin;

  late final watchProgress = GStorage.watchProgress;
  void cacheLocalProgress() {
    if (TvPrivacy.current.anonymousHistory ||
        !isFileSource ||
        !watchProgress.isOpen) {
      return;
    }
    final id = cid.value;
    if (id <= 0 || entry.cid != id) return;
    final key = id.toString();
    final active = plPlayerController.cid == id && !plPlayerController.isLive;
    if (active &&
        plPlayerController.acceptZero &&
        Get.isRegistered<DownloadService>()) {
      final ms = plPlayerController
          .videoPlayerController
          ?.state
          .duration
          .inMilliseconds;
      if (ms != null && ms > 0 && ms != entry.totalTimeMilli) {
        Get.find<DownloadService>().recordMediaDuration(entry, ms).ignore();
      }
    }
    final finished = active && plPlayerController.playerStatus.isCompleted;
    final position = finished && entry.totalTimeMilli > 0
        ? entry.totalTimeMilli
        : playedTime?.inMilliseconds;
    if (position == null ||
        position < 0 ||
        position == watchProgress.get(key)) {
      return;
    }
    // A failed or not yet opened source emits a temporary zero position.
    if (position == 0 &&
        (!plPlayerController.acceptZero || plPlayerController.cid != id)) {
      return;
    }
    watchProgress.put(key, position).ignore();
  }

  void _initLocalSkipIfNeeded() {
    if (plPlayerController.enableBlock) {
      resetBlock();
      if (entry.segments case final list? when list.isNotEmpty) {
        handleSBData(list);
      }
    }
  }

  void initFileSource(BiliDownloadEntryInfo entry) {
    this.entry = entry;
    data = PlayUrlModel(timeLength: entry.totalTimeMilli);
    // block
    _initLocalSkipIfNeeded();
    // viewPoint
    if (plPlayerController.showViewPoints) {
      final viewPoints = entry.viewPoints;
      if (viewPoints != null && viewPoints.isNotEmpty) {
        try {
          final duration = (entry.totalTimeMilli / 1000);
          viewPointList.value = viewPoints
              .map((e) => e.toSegment(duration))
              .toList();
        } catch (_) {
          if (kDebugMode) rethrow;
        }
      }
    }
    // subtitle
    final subtitles = entry.subtitles;
    if (subtitles != null && subtitles.isNotEmpty) {
      this.subtitles.assignAll(subtitles);
      vttSubtitlesIndex.value = PlatformUtils.isTV ? -1 : 0;
    }
    // volume
    volume = entry.volume;
    firstVideo = VideoItem(
      id: entry.preferedVideoQuality,
      quality:
          VideoQuality.safeFromCode(entry.preferedVideoQuality) ??
          VideoQuality.clear480,
      width: entry.ep?.width ?? entry.pageData?.width ?? 1,
      height: entry.ep?.height ?? entry.pageData?.height ?? 1,
    );
    final resume =
        !PlatformUtils.isTV ||
        (!TvPrivacy.current.anonymousHistory &&
            GStorage.setting.get('tv.resume') != false);
    final last = resume ? watchProgress.get(cid.value.toString()) : null;
    if (last case final int progress when progress > 0) {
      if (entry.totalTimeMilli > 0 && progress >= entry.totalTimeMilli - 400) {
        defaultST = Duration.zero;
      } else {
        defaultST = Duration(milliseconds: progress);
      }
    } else {
      defaultST = Duration.zero;
    }
    _setVideoHeight();
  }

  @override
  void onInit() {
    super.onInit();
    args = Get.arguments;
    videoType = args['videoType'];
    if (videoType == VideoType.pgc) {
      // Signed-in viewers keep the episode endpoint and their own quality list.
      if (!isLoginVideo) {
        _actualVideoType = VideoType.ugc;
      }
    }

    bvid = args['bvid'];
    aid = args['aid'];
    cid = RxInt(args['cid']);
    epId = args['epId'];
    seasonId = args['seasonId'];
    pgcType = args['pgcType'];
    heroTag = args['heroTag'];
    cover = RxString(args['cover'] ?? '');
    isVertical = RxBool(args['isVertical'] ?? false);

    sourceType = args['sourceType'] ?? SourceType.normal;
    isFileSource = sourceType == SourceType.file;
    isPlayAll = sourceType != SourceType.normal && !isFileSource;
    if (isFileSource) {
      initFileSource(args['entry']);
    } else if (isPlayAll) {
      watchLaterTitle = args['favTitle'];
      _mediaDesc = args['desc'];
      getMediaList();
    }

    tabCtr = TabController(
      length: 2,
      vsync: this,
      initialIndex: Pref.defaultShowComment || args.containsKey(rootRpIdKey)
          ? 1
          : 0,
    );
  }

  Future<void> getMediaList({
    bool isReverse = false,
    bool isLoadPrevious = false,
  }) async {
    final count = args['count'];
    if (!isReverse && count != null && mediaList.length >= count) {
      return;
    }
    final res = await UserHttp.getMediaList(
      type: args['mediaType'] ?? sourceType.mediaType,
      bizId: args['mediaId'] ?? -1,
      ps: 20,
      direction: isLoadPrevious ? true : false,
      oid: isReverse
          ? null
          : mediaList.isEmpty
          ? args['isContinuePlaying'] == true
                ? args['oid']
                : null
          : isLoadPrevious
          ? mediaList.first.aid
          : mediaList.last.aid,
      otype: isReverse
          ? null
          : mediaList.isEmpty
          ? null
          : isLoadPrevious
          ? mediaList.first.type
          : mediaList.last.type,
      desc: _mediaDesc,
      sortField: args['sortField'] ?? 1,
      withCurrent: mediaList.isEmpty && args['isContinuePlaying'] == true
          ? true
          : false,
    );
    if (res case Success(:final response)) {
      if (response.mediaList.isNotEmpty) {
        if (isReverse) {
          mediaList.value = response.mediaList;
          for (final item in mediaList) {
            if (item.cid != null) {
              try {
                ugcIntroCtr.onChangeEpisode(item);
              } catch (_) {}
              break;
            }
          }
        } else if (isLoadPrevious) {
          mediaList.insertAll(0, response.mediaList);
        } else {
          mediaList.addAll(response.mediaList);
        }
      }
    } else {
      res.toast();
    }
  }

  void showMediaListPanel(BuildContext context) {
    if (mediaList.isNotEmpty) {
      Widget panel() => MediaListPanel(
        mediaList: mediaList,
        onChangeEpisode: (episode) {
          try {
            ugcIntroCtr.onChangeEpisode(episode);
          } catch (_) {}
        },
        panelTitle: watchLaterTitle,
        bvid: bvid,
        count: args['count'],
        loadMoreMedia: getMediaList,
        desc: _mediaDesc,
        onReverse: () {
          _mediaDesc = !_mediaDesc;
          getMediaList(isReverse: true);
        },
        loadPrevious: args['isContinuePlaying'] == true
            ? () => getMediaList(isLoadPrevious: true)
            : null,
        onDelete:
            sourceType == SourceType.watchLater ||
                (sourceType == SourceType.fav && args['isOwner'] == true)
            ? (item, index) async {
                if (sourceType == SourceType.watchLater) {
                  final res = await UserHttp.toViewDel(aids: item.aid!);
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                  }
                } else {
                  final res = await FavHttp.favVideo(
                    resources: '${item.aid}:${item.type}',
                    delIds: '${args['mediaId']}',
                  );
                  if (res.isSuccess) {
                    mediaList.removeAt(index);
                    SmartDialog.showToast('取消收藏');
                  } else {
                    res.toast();
                  }
                }
              }
            : null,
      );
      if (plPlayerController.isFullScreen.value || showVideoSheet) {
        PageUtils.showVideoBottomSheet(
          context,
          child: plPlayerController.darkVideoPage
              ? Theme(data: ThemeUtils.darkTheme, child: panel())
              : panel(),
        );
      } else {
        childKey.currentState?.showBottomSheet(
          constraints: const BoxConstraints(),
          (context) => panel(),
        );
      }
    } else {
      getMediaList();
    }
  }

  bool isPortrait = true;

  bool get horizontalScreen => plPlayerController.horizontalScreen;

  bool get showVideoSheet =>
      (!horizontalScreen && !isPortrait) || plPlayerController.isDesktopPip;

  @override
  late final RxString videoLabel = ''.obs;
  @override
  int? get timeLength => data.timeLength;
  @override
  bool get ownsPlayer =>
      !isClosed &&
      !tvCovered &&
      !plPlayerController.processing &&
      plPlayerController.cid == cid.value &&
      !plPlayerController.isLive;
  @override
  BlockConfigMixin get blockConfig => plPlayerController;
  @override
  PlatformPlayer? get player => plPlayerController.videoPlayerController;
  @override
  bool get isFullScreen => plPlayerController.isFullScreen.value;
  @override
  bool get autoPlay => _autoPlay.value;
  set autoPlay(bool value) => _autoPlay.value = value;
  @override
  bool get preInitPlayer => plPlayerController.preInitPlayer;
  @override
  int get currPosInMilliseconds =>
      defaultST?.inMilliseconds ?? plPlayerController.positionInMilliseconds;
  @override
  Future<void> onSeek(Duration duration) => plPlayerController.seekTo(duration);

  @override
  Widget buildItem(Object item, Animation<double> animation) {
    final theme = ThemeUtils.theme;
    return Align(
      alignment: Alignment.centerLeft,
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(
            begin: const Offset(-1.0, 0.0),
            end: Offset.zero,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: GestureDetector(
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (details.delta.dx < 0) {
                onRemoveItem(listData.indexOf(item), item);
              }
            },
            child: SearchText(
              bgColor: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.8,
              ),
              textColor: theme.colorScheme.onSecondaryContainer,
              padding: const .symmetric(horizontal: 8, vertical: 4),
              fontSize: 14,
              text: item is SegmentModel
                  ? '${item.canMute ? "静音" : "跳过"} · ${item.segmentType.shortTitle}'
                  : '上次看到第${(item as int) + 1}P，点击跳转',
              onTap: (_) {
                if (item is int) {
                  try {
                    final part = ugcIntroCtr.videoDetail.value.pages![item];
                    ugcIntroCtr.onChangeEpisode(part);
                    SmartDialog.showToast('已跳至第${item + 1}P');
                  } catch (e) {
                    if (kDebugMode) debugPrint('$e');
                    SmartDialog.showToast('跳转失败');
                  }
                  onRemoveItem(listData.indexOf(item), item);
                } else if (item is SegmentModel) {
                  onSkip(item);
                  onRemoveItem(listData.indexOf(item), item);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  ({int mode, int fontSize, Color color})? dmConfig;
  String? savedDanmaku;

  /// 发送弹幕
  Future<void> showShootDanmakuSheet() async {
    if (plPlayerController.dmState.contains(cid.value)) {
      SmartDialog.showToast('UP主已关闭弹幕');
      return;
    }
    final isPlaying =
        _autoPlay.value && plPlayerController.playerStatus.isPlaying;
    if (isPlaying) {
      await plPlayerController.pause();
    }
    await Get.key.currentState!.push(
      PublishRoute(
        pageBuilder: (buildContext, animation, secondaryAnimation) {
          final child = SendDanmakuPanel(
            cid: cid.value,
            bvid: bvid,
            progress: plPlayerController.positionInMilliseconds,
            initialValue: savedDanmaku,
            onSave: (danmaku) => savedDanmaku = danmaku,
            onSuccess: (danmakuModel) {
              savedDanmaku = null;
              plPlayerController.danmakuController?.addDanmaku(danmakuModel);
            },
            dmConfig: dmConfig,
            onSaveDmConfig: (dmConfig) => this.dmConfig = dmConfig,
          );
          if (plPlayerController.darkVideoPage) {
            return Theme(data: ThemeUtils.darkTheme, child: child);
          }
          return child;
        },
      ),
    );
    if (isPlaying) {
      plPlayerController.play();
    }
  }

  VideoItem findVideoByQa(int qa, {bool setCodecs = false}) {
    /// 根据currentVideoQa和currentDecodeFormats 重新设置videoUrl
    final videoList = data.dash!.video!.where((i) => i.id == qa).toList();
    if (videoList.isEmpty) return firstVideo;

    final currentCodes = currentDecodeFormats.codes;
    VideoItem? bestVideo;
    int bestIndex = preferCodecs.length;
    for (final video in videoList) {
      final codecs = video.codecs ?? '';
      if (currentCodes.any(codecs.startsWith)) {
        return video;
      }
      for (int i = 0; i < bestIndex; i++) {
        if (preferCodecs[i].codes.any(codecs.startsWith)) {
          bestIndex = i;
          bestVideo = video;
          break;
        }
      }
    }

    if (setCodecs) {
      if (bestIndex < preferCodecs.length) {
        currentDecodeFormats = preferCodecs[bestIndex];
      } else {
        currentDecodeFormats = VideoUtils.selectCodec(
          videoList.map((v) => v.codecs ?? ''),
          preferCodecs,
        );
      }
    }

    return bestVideo ?? videoList.first;
  }

  /// 更新画质、音质
  Future<void> updatePlayer() async {
    final currentVideoQa = this.currentVideoQa.value;
    if (currentVideoQa == null ||
        isFileSource ||
        data.dash?.video?.isNotEmpty != true) {
      return;
    }
    _autoPlay.value = true;
    playedTime = plPlayerController.videoPlayerController?.state.position;
    plPlayerController
      ..isBuffering.value = false
      ..buffered.value = 0;

    firstVideo = findVideoByQa(currentVideoQa.code, setCodecs: true);
    videoUrl = VideoUtils.getCdnUrl(firstVideo.playUrls);

    /// 根据currentAudioQa 重新设置audioUrl
    if (currentAudioQa != null && data.dash?.audio?.isNotEmpty == true) {
      final firstAudio = data.dash!.audio!.firstWhere(
        (i) => i.id == currentAudioQa!.code,
        orElse: () => data.dash!.audio!.first,
      );
      audioUrl = VideoUtils.getCdnUrl(firstAudio.playUrls, isAudio: true);
    }

    await playerInit(
      autoplay: PlatformUtils.isTV
          ? plPlayerController.tvPlayAfterChange
          : null,
    );
  }

  Future<void>? initPlayerIfNeeded(
    bool autoFullScreenFlag, {
    bool preservePlayback = false,
  }) {
    if (_autoPlay.value ||
        (plPlayerController.preInitPlayer && !plPlayerController.processing) &&
            (isFileSource
                ? true
                : videoPlayerKey.currentState?.mounted == true)) {
      if (preservePlayback && ownsPlayer) {
        playedTime =
            plPlayerController.videoPlayerController?.state.position ??
            playedTime;
      }
      return playerInit(
        autoplay: preservePlayback
            ? plPlayerController.tvPlayAfterChange
            : null,
        autoFullScreenFlag: autoFullScreenFlag && _autoPlay.value,
      );
    }
    return null;
  }

  NetworkSource _networkSource({void Function()? onVideoStable}) {
    final session = Accounts.videoSession;
    final request = _sourceRequest;
    final audio = data.dash?.audio
        ?.where((a) => a.id == currentAudioQa?.code)
        .firstOrNull;
    final parts = data.durl;
    final urls = <String, List<String>>{
      if (data.dash?.video?.isNotEmpty == true)
        videoUrl!: firstVideo.playUrls.toList(),
      if (audio != null && audioUrl != null) audioUrl!: audio.playUrls.toList(),
      if (parts != null && parts.length == 1)
        videoUrl!: parts.first.playUrls.toList(),
      if (parts != null && parts.length == _videoParts.length)
        for (final (i, part) in parts.indexed)
          _videoParts[i].url: part.playUrls.toList(),
    };
    return NetworkSource(
      videoSource: videoUrl!,
      audioSource: audioUrl,
      onVideoStable: onVideoStable,
      parts: _videoParts,
      videoCodec: firstVideo.codecs?.split('.').first,
      routes: PlatformUtils.isTV
          ? {
              'urls': urls,
              'bitrate': firstVideo.bandWidth ?? 0,
              'originalAudio': VideoUtils.disableAudioCDN,
              'smart': tvPref(
                'tv.smartCdn',
                VideoUtils.cdnService.name == 'backupUrl',
              ),
            }
          : null,
      recover: !PlatformUtils.isTV
          ? null
          : (reason, attempt, active) async {
              bool valid() =>
                  active() &&
                  !isClosed &&
                  !tvCovered &&
                  ownsPlayer &&
                  !isQuerying &&
                  request == _sourceRequest &&
                  session == Accounts.videoSession;
              if (!valid()) return null;
              var model = data;
              final quality = firstVideo.id;
              final decode =
                  reason.contains('DECOD') ||
                  reason.contains('FORMAT') ||
                  reason.contains('FRAME');
              if (!decode && attempt <= 2 || decode && attempt == 2) {
                final token = CancelToken();
                final fresh =
                    await _getVideoUrl(
                      VideoQuality.hdrVivid.code,
                      token,
                      currLang.value,
                      refresh: true,
                    ).timeout(
                      const Duration(seconds: 5),
                      onTimeout: () {
                        token.cancel();
                        return const Error('刷新播放地址超时');
                      },
                    );
                if (!valid()) return null;
                if (fresh case Success(:final response)) {
                  model = response;
                } else if (fresh case Error(:final errMsg)
                    when errMsg?.contains('验证') == true) {
                  return null;
                }
              }
              if (!valid()) return null;
              final videos = model.dash?.video;
              if (data.dash?.video?.isNotEmpty == true &&
                  (videos == null || videos.isEmpty)) {
                return null;
              }
              final automatic = tvPref('tv.autoCodec', true);
              final other = automatic && (decode || attempt >= 2);
              final lower = tvPref('tv.autoLower', false) && attempt >= 3;
              var q = quality;
              if (lower && videos != null) {
                final choices =
                    videos.map((v) => v.id).where((v) => v < quality).toList()
                      ..sort();
                q = choices.lastOrNull ?? quality;
              }
              if (videos != null && !videos.any((v) => v.id == q)) {
                if (!lower) model = data;
              }
              final order = tvCodecOrder(
                preferCodecs,
                automatic && Platform.isAndroid && tvUsesExo
                    ? await tvVideoCodecs.probe()
                    : const {},
                current: currentDecodeFormats,
                switchCodec: other,
              );
              if (!valid()) return null;
              final selected = VideoUtils.resolveStreams(
                model,
                quality: q,
                audioQuality:
                    currentAudioQa?.code ?? plPlayerController.cacheAudioQa,
                codecs: order,
              );
              if (!valid() || (!lower && selected.video.id != quality)) {
                return null;
              }
              final player = plPlayerController.videoPlayerController;
              final confirm =
                  automatic &&
                      decode &&
                      selected.video.id == quality &&
                      player is TvMedia3 &&
                      player.preferredDecoder == null &&
                      player.decoderMode == TvDecoderMode.preferred
                  ? tvCodecHints.afterRecovery(
                      cid: cid.value,
                      quality: quality,
                      decoder: player.decoderMode.index,
                      original: currentDecodeFormats,
                      working: selected.codec,
                      reason: reason,
                    )
                  : null;
              data = model;
              _videoParts = selected.parts;
              firstVideo = selected.video;
              currentAudioQa = selected.audio;
              currentDecodeFormats = selected.codec;
              currentVideoQa.value = firstVideo.quality;
              videoUrl = selected.videoUrl;
              audioUrl = selected.audioUrl;
              final next = _networkSource(onVideoStable: confirm);
              plPlayerController.dataSource = next;
              return next;
            },
    );
  }

  Future<void> playerInit({
    bool? autoplay,
    bool autoFullScreenFlag = false,
  }) async {
    if (isClosed || tvCovered || (!isFileSource && videoUrl == null)) return;
    final request = _sourceRequest;
    bool current() => !isClosed && !tvCovered && request == _sourceRequest;
    Duration? seek = defaultST ?? playedTime;
    if (seek == .zero) seek = null;
    seek ??= getFirstSegment();
    await plPlayerController.setDataSource(
      isFileSource
          ? FileSource(
              dir: entry.entryDirPath,
              typeTag: entry.typeTag!,
              isMp4: entry.mediaType == 1,
              hasDashAudio: entry.hasDashAudio,
              durations: entry.progressiveDurations,
            )
          : _networkSource(),
      seekTo: seek,
      duration: data.timeLength == null
          ? null
          : Duration(milliseconds: data.timeLength!),
      isVertical: isVertical.value,
      aid: aid,
      bvid: bvid,
      cid: cid.value,
      autoplay: autoplay ?? _autoPlay.value,
      epid: isUgc ? null : epId,
      seasonId: isUgc ? null : seasonId,
      pgcType: isUgc ? null : pgcType,
      videoType: videoType,
      onInit: () {
        if (!current()) return;
        videoState.value = true;
        if (isFileSource &&
            subtitles.isNotEmpty &&
            vttSubtitlesIndex.value == -1) {
          _setSubtitle(subtitles.toList());
        } else if (vttSubtitlesIndex.value >= 0) {
          setSubtitle(vttSubtitlesIndex.value);
        }
      },
      width: firstVideo.width,
      height: firstVideo.height,
      volume: volume,
      autoFullScreenFlag: autoFullScreenFlag,
      rotate: _rotate,
      stillWanted: current,
    );

    if (!current() || plPlayerController.dataStatus.value == .error) return;

    if (plPlayerController.enableBlock) {
      initSkip();
    }

    if (!isFileSource) {
      if (vttSubtitlesIndex.value == -1) {
        ensurePlayInfo();
      }

      if (plPlayerController.showDmChart && dmTrend.value == null) {
        loadDmTrend();
      }
    }

    defaultST = null;
  }

  final _querying = false.obs;
  bool get isQuerying => _querying.value;
  set isQuerying(bool value) => _querying.value = value;

  final languages = Rxn<List<LanguageItem>>();
  final currLang = Rxn<String>();
  void setLanguage(String language) {
    if ((currLang.value ?? '') == language) return;
    if (!isLoginVideo) {
      SmartDialog.showToast('账号未登录');
      return;
    }
    if (PlatformUtils.isTV && (isQuerying || !ownsPlayer)) return;
    if (!PlatformUtils.isTV) currLang.value = language;
    queryVideoUrl(
      fromReset: true,
      preservePlayback: PlatformUtils.isTV,
      language: language,
    );
  }

  Future<LoadingState<PlayUrlModel>> _getVideoUrl(
    int quality,
    CancelToken token,
    String? language, {
    bool supplemental = false,
    bool refresh = false,
  }) {
    if (PlatformUtils.isTV &&
        !supplemental &&
        (_actualVideoType ?? videoType) == .ugc &&
        epId == null) {
      return TvPlayInfo.get(
        bvid,
        cid.value,
        language,
        plPlayerController.tryLook,
        plPlayerController.enableAudioNormalization,
        token,
        refresh: refresh,
        target: plPlayerController.cacheVideoQa,
      );
    }
    return VideoHttp.videoUrl(
      cid: cid.value,
      bvid: bvid,
      qn: quality,
      epid: epId,
      seasonId: seasonId,
      tryLook: plPlayerController.tryLook,
      videoType: _actualVideoType ?? videoType,
      language: language,
      allowVerification: !supplemental,
      voiceBalance: plPlayerController.enableAudioNormalization,
      cancelToken: token,
    );
  }

  // A newer menu choice supersedes an outstanding request, even when the
  // second choice is already playable. A null result is a stale selection.
  Future<bool?> requestVideoQuality(int code) async {
    _manualQualityRequest?.cancel();
    final token = _manualQualityRequest = CancelToken();
    final source = _sourceRequest;
    final model = data;
    final session = Accounts.videoSession;
    final language = currLang.value;
    bool current() =>
        !isClosed &&
        !tvCovered &&
        !isQuerying &&
        source == _sourceRequest &&
        identical(token, _manualQualityRequest) &&
        session == Accounts.videoSession &&
        identical(data, model) &&
        currLang.value == language &&
        !token.isCancelled;
    final ready = await MysteryUnlock.ensureQuality(
      model,
      code,
      current: current,
      load: () async => (await _getVideoUrl(
        code,
        token,
        language,
        supplemental: true,
      )).dataOrNull?.dash?.video,
    );
    return current() ? ready : null;
  }

  int _preferredQuality(VideoItem video) {
    final portraitQa = PlatformUtils.isTV
        ? GStorage.setting.get('tv.portraitQuality')
        : null;
    final portrait = (video.height ?? 0) > (video.width ?? 0);
    return portrait &&
            portraitQa is int &&
            portraitQa > 0 &&
            args['tvManualQuality'] != true
        ? portraitQa
        : plPlayerController.cacheVideoQa ?? Pref.defaultVideoQa;
  }

  Volume? volume;

  // 视频链接
  /// TODO: merge [DownloadHttp.getVideoUrl].
  Future<void> queryVideoUrl({
    bool fromReset = false,
    bool autoFullScreenFlag = false,
    bool preservePlayback = false,
    String? language,
  }) async {
    if (isClosed || tvCovered || isQuerying) return;
    _manualQualityRequest?.cancel();
    final request = ++_sourceRequest;
    isQuerying = true;
    final previous = data;
    if (PlatformUtils.isTV &&
        !preservePlayback &&
        plPlayerController.dataStatus.value == .error) {
      plPlayerController.tvFailure = null;
      plPlayerController.dataStatus.value = .loading;
    }
    try {
      if (isFileSource) {
        await initPlayerIfNeeded(
          autoFullScreenFlag,
          preservePlayback: preservePlayback,
        );
      } else {
        await _queryVideoUrl(
          fromReset,
          autoFullScreenFlag,
          request,
          preservePlayback,
          language ?? currLang.value,
        );
      }
    } catch (e, stack) {
      if (isClosed || request != _sourceRequest) return;
      if (!PlatformUtils.isTV) rethrow;
      if (kDebugMode) debugPrint('video source: ${e.runtimeType}\n$stack');
      final message = switch (e) {
        FormatException(:final message) => tvSourceHint(message),
        _ when isFileSource => '无法读取视频，请检查离线缓存或存储权限',
        _ => '无法载入视频，请检查网络或切换画质',
      };
      _tvSourceFailure(message, preservePlayback && identical(previous, data));
    } finally {
      if (request == _sourceRequest) isQuerying = false;
    }
  }

  void _tvSourceFailure(String message, bool preservePlayback) {
    if (isClosed || tvCovered) return;
    if (preservePlayback &&
        ownsPlayer &&
        videoState.value &&
        plPlayerController.dataStatus.value == .loaded &&
        plPlayerController.videoPlayerController != null) {
      SmartDialog.showToast('已保留当前播放。$message');
      return;
    }
    videoState.value = false;
    if (plPlayerController.videoPlayerController != null) {
      unawaited(plPlayerController.pause());
    }
    plPlayerController.tvLoadFailed(message);
  }

  Future<void> _queryVideoUrl(
    bool fromReset,
    bool autoFullScreenFlag,
    int request,
    bool preservePlayback,
    String? language,
  ) async {
    bool stale() => isClosed || tvCovered || request != _sourceRequest;
    if (plPlayerController.enableSponsorBlock && isBlock && !fromReset) {
      querySponsorBlock(bvid: bvid, cid: cid.value);
    }
    if (PlatformUtils.isMobile || Platform.isLinux) {
      final isWiFi = await ConnectivityUtils.isWiFi;
      if (stale()) return;
      if (plPlayerController.cacheVideoQa == null) {
        plPlayerController
          ..cacheVideoQa = isWiFi
              ? Pref.defaultVideoQa
              : Pref.defaultVideoQaCellular
          ..cacheAudioQa = isWiFi
              ? Pref.defaultAudioQa
              : Pref.defaultAudioQaCellular;
      }
      preferCodecs = isWiFi ? Pref.preferCodecs : Pref.preferCodecsCellular;
    }

    _qualityRequest?.cancel();
    final token = _qualityRequest = CancelToken();
    final account = Accounts.videoSession;
    bool expired() {
      if (stale() || token.isCancelled) return true;
      if (!PlatformUtils.isTV || account == Accounts.videoSession) return false;
      _tvSourceFailure('播放账号已变更，请重新加载', false);
      return true;
    }

    final support = PlatformUtils.isTV &&
            Platform.isAndroid &&
            tvUsesExo &&
            tvPref('tv.autoCodec', true)
        ? tvVideoCodecs.probe()
        : null;
    final query = _getVideoUrl(
      VideoQuality.hdrVivid.code,
      token,
      language,
      refresh: fromReset,
    );
    final result = PlatformUtils.isTV
        ? await query.timeout(
            const Duration(seconds: 9),
            onTimeout: () {
              if (!stale()) {
                _tvSourceFailure('播放地址请求超时，请重新加载', preservePlayback);
              }
              token.cancel();
              return const Error('请求超时');
            },
          )
        : await query;
    if (expired()) return;
    if (result case Success(:final response)) {
      if (response.dash?.video?.isNotEmpty == true) {
        await VideoUtils.supplementQualities(
          response,
          _preferredQuality(response.dash!.video!.first),
          (code) async => (await _getVideoUrl(
            code,
            token,
            language,
            supplemental: true,
          )).dataOrNull?.dash?.video,
          current: () =>
              !stale() &&
              !token.isCancelled &&
              account == Accounts.videoSession,
          waitForAll: !PlatformUtils.isTV,
        );
        if (expired()) return;
      }
      if (response.dash?.video?.isNotEmpty != true &&
          response.durl?.isNotEmpty != true) {
        if (PlatformUtils.isTV) {
          _tvSourceFailure(
            tvSourceHint(response.message ?? '当前视频暂无可用播放地址'),
            preservePlayback,
          );
        } else {
          SmartDialog.showToast('视频资源不存在');
          _autoPlay.value = false;
          videoState.value = false;
          if (plPlayerController.isFullScreen.value) {
            plPlayerController.triggerFullScreen(status: false);
          }
        }
        return;
      }
      final candidate = response.dash?.video?.firstOrNull;
      final known = support == null
          ? const <VideoDecodeFormatType, bool>{}
          : await support;
      if (expired()) return;
      final codecs = support == null
          ? preferCodecs
          : tvCodecOrder(preferCodecs, known);
      ResolvedVideoStreams resolve(List<VideoDecodeFormatType> order) =>
          VideoUtils.resolveStreams(
            response,
            quality: candidate == null
                ? VideoQuality.clear480.code
                : _preferredQuality(candidate),
            audioQuality: plPlayerController.cacheAudioQa,
            codecs: order,
          );
      var stream = resolve(codecs);
      if (candidate != null && support != null && tvPref('tv.recover', true)) {
        final hint = tvCodecHints.lookup(
          cid: cid.value,
          quality: stream.video.id,
          decoder: TvDecoderMode.preferred.index,
          original: stream.codec,
        );
        if (hint != null && known[hint] != false) {
          // Resolve only from this response. Missing alternatives leave the
          // selected quality and the user's order unchanged.
          stream = resolve([hint, ...codecs]);
        }
      }
      data = response;
      _videoParts = stream.parts;
      currentAudioQa = stream.audio;
      firstVideo = stream.video;
      currentDecodeFormats = stream.codec;
      currentVideoQa.value = firstVideo.quality;
      videoUrl = stream.videoUrl;
      audioUrl = stream.audioUrl;
      _setVideoHeight();

      languages.value = data.language?.items;
      currLang.value = data.curLanguage ?? language;

      volume = data.volume;

      if (!fromReset) {
        final progress = args.remove('progress');
        if (progress is int) {
          defaultST = Duration(milliseconds: progress > 0 ? progress : 0);
        } else {
          defaultST = Duration(
            milliseconds:
                PlatformUtils.isTV &&
                    (GStorage.setting.get('tv.resume') == false ||
                        TvPrivacy.current.anonymousHistory)
                ? 0
                : data.lastPlayTime,
          );
        }
      }

      if (!isUgc && !fromReset && plPlayerController.enablePgcSkip) {
        if (data.clipInfoList case final clipInfoList?) {
          resetBlock();
          handleSBData(clipInfoList);
        }
      }

      if (data.acceptDesc?.contains('试看') == true) {
        SmartDialog.showToast(
          '该视频为专属视频，仅提供试看',
          displayTime: const Duration(seconds: 3),
        );
      }
      await initPlayerIfNeeded(
        autoFullScreenFlag,
        preservePlayback: preservePlayback,
      );
    } else {
      if (PlatformUtils.isTV) {
        final hint = switch (result) {
          Error(:final errMsg, :final code) => tvSourceHint(errMsg, code: code),
          _ => tvSourceHint(null),
        };
        _tvSourceFailure(hint, preservePlayback);
        return;
      }
      _autoPlay.value = false;
      videoState.value = false;
      if (plPlayerController.isFullScreen.value) {
        plPlayerController.triggerFullScreen(status: false);
      }
      result.toast();
    }
  }

  late final List<PostSegmentModel> postList = <PostSegmentModel>[];
  void onBlock(BuildContext context) {
    if (postList.isEmpty) {
      postList.add(
        PostSegmentModel(
          segment: Pair(
            first: 0,
            second: plPlayerController.positionInMilliseconds / 1000,
          ),
          category: SegmentType.sponsor,
          actionType: ActionType.skip,
        ),
      );
    }
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = PostPanel(
        enableSlide: false,
        videoDetailController: this,
        plPlayerController: plPlayerController,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => PostPanel(
          videoDetailController: this,
          plPlayerController: plPlayerController,
        ),
      );
    }
  }

  late final showVP = true.obs;
  late final viewPointList = <ViewPointSegment>[].obs;

  final RxList<Subtitle> subtitles = RxList<Subtitle>();
  final Map<int, SubtitleData> vttSubtitles = {};
  late final vttSubtitlesIndex = (-1).obs;
  Future<SubtitleData?> loadFileSubtitle({
    required String path,
    required String fileName,
    int? index,
  }) async {
    SubtitleData? data;
    final source = _sourceRequest;
    final length = index ?? subtitles.length;
    if (SubtitleUtils.isJson(fileName)) {
      final request = _subtitleRequest;
      final bytes = await File(path).readAsBytes();
      bool stale() =>
          isClosed ||
          tvCovered ||
          source != _sourceRequest ||
          request != _subtitleRequest;
      if (stale()) return null;
      final sub = await SubtitleUtils.decode(bytes);
      if (stale()) return null;
      data = (isData: true, id: sub);
      vttSubtitles[length] = data;
    } else {
      data = (isData: false, id: path);
      vttSubtitles[length] = data;
    }
    return data;
  }

  // 设定字幕轨道
  Future<void> setSubtitle(int index) async {
    if (isClosed || tvCovered || index > subtitles.length) return;
    _subtitleToken?.cancel();
    _subtitleToken = null;
    final request = ++_subtitleRequest;
    final source = _sourceRequest;
    final player = plPlayerController.videoPlayerController;
    bool stale() =>
        isClosed ||
        tvCovered ||
        request != _subtitleRequest ||
        source != _sourceRequest ||
        !identical(player, plPlayerController.videoPlayerController);
    try {
      if (index <= 0) {
        await player?.setSubtitleTrack(.no());
        if (!stale()) vttSubtitlesIndex.value = index;
        return;
      }

      final sub = subtitles[index - 1];
      var track = vttSubtitles[index - 1];
      if (track == null) {
        if (sub is LocalSubtitle) {
          track = await loadFileSubtitle(
            path: sub.path,
            fileName: PathUtils.subtitleExt,
            index: index - 1,
          );
        } else if (sub.subtitleUrl?.isNotEmpty == true) {
          final token = _subtitleToken = CancelToken();
          final result = await VideoHttp.getSubtitles(
            sub.subtitleUrl!,
            cancelToken: token,
          );
          if (result != null) track = (isData: true, id: result);
        }
      }
      if (stale() || subtitles.elementAtOrNull(index - 1) != sub) return;
      if (track == null) throw const FormatException('没有字幕内容');
      vttSubtitles[index - 1] = track;
      final uri = track.isData ? 'memory://${track.id}' : track.id;
      await player?.setSubtitleTrack(
        SubtitleTrack(uri, sub.lanDoc, sub.lan, uri: true),
      );
      if (!stale()) vttSubtitlesIndex.value = index;
    } catch (_) {
      if (!stale()) {
        if (index > 0) vttSubtitles.remove(index - 1);
        SmartDialog.showToast('字幕加载失败，可重新选择字幕');
      }
    } finally {
      if (request == _subtitleRequest) _subtitleToken = null;
    }
  }

  // interactive video
  int? graphVersion;
  EdgeInfoData? steinEdgeInfo;
  late final RxBool showSteinEdgeInfo = false.obs;

  Future<void>? pendingStein;
  int? currentEdge;
  int _edgeRequest = 0;

  Future<void> getSteinEdgeInfo([int? edgeId]) {
    currentEdge = edgeId;
    return pendingStein = _loadSteinEdge(edgeId, ++_edgeRequest);
  }

  Future<void> _loadSteinEdge(int? edgeId, int request) async {
    steinEdgeInfo = null;
    try {
      final res = await Request().get(
        '/x/stein/edgeinfo_v2',
        queryParameters: {
          'bvid': bvid,
          'graph_version': graphVersion,
          'edge_id': ?edgeId,
        },
      );
      if (isClosed || request != _edgeRequest) return;
      if (res.data['code'] == 0) {
        steinEdgeInfo = EdgeInfoData.fromJson(res.data['data']);
      } else {
        if (kDebugMode) {
          debugPrint('getSteinEdgeInfo error: ${res.data['message']}');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('getSteinEdgeInfo: $e');
    }
  }

  late bool continuePlayingPart = Pref.continuePlayingPart;

  final _playInfoRequest = PlayInfoRequest();

  Future<bool> ensurePlayInfo() {
    if (isClosed || tvCovered || isFileSource) return Future.value(false);
    return _playInfoRequest.ensure(_queryPlayInfo);
  }

  Future<bool> _queryPlayInfo(CancelToken token) async {
    final current = (bvid, cid.value);
    final account = Accounts.videoSession;
    bool stale() =>
        token.isCancelled ||
        isClosed ||
        tvCovered ||
        current != (bvid, cid.value) ||
        account != Accounts.videoSession;
    final res = await VideoHttp.playInfo(
      bvid: bvid,
      cid: cid.value,
      seasonId: seasonId,
      epId: epId,
      cancelToken: token,
    );
    if (stale()) return false;
    if (res case Success(:final response)) {
      // interactive video
      if (isUgc && graphVersion == null) {
        try {
          if ((PlatformUtils.isTV &&
                  (response.interaction?.graphVersion ?? 0) > 0) ||
              ugcIntroCtr.videoDetail.value.rights?.isSteinGate == 1) {
            graphVersion = response.interaction?.graphVersion;
            getSteinEdgeInfo();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('handle stein: $e');
        }
      }

      if (isUgc && continuePlayingPart) {
        continuePlayingPart = false;
        final lastCid = response.lastPlayCid;
        if (lastCid != null && lastCid != 0 && lastCid != cid.value) {
          try {
            final pages = ugcIntroCtr.videoDetail.value.pages;
            if (pages != null && pages.length > 1) {
              final index = pages.indexWhere((item) => item.cid == lastCid);
              if (index != -1) {
                onAddItem(index);
              }
            }
          } catch (_) {}
        }
      }

      if (stale()) return false;
      if (response.viewPoints case final points?
          when points.isNotEmpty && plPlayerController.showViewPoints) {
        final total = data.timeLength ?? 0;
        final duration = total > 0 ? total / 1000 : points.last.to!.toDouble();
        viewPointList.value = points
            .where((e) => (e.from ?? 0) < duration)
            .map((e) => e.toSegment(duration))
            .toList();
      }
      var tracks = response.subtitle?.subtitles;
      if ((tracks == null || tracks.isEmpty) && !Accounts.main.isLogin) {
        final dm = await DmGrpc.dmView(aid, cid.value, cancelToken: token);
        if (stale()) return false;
        if (dm case Success(:final response)) {
          tracks = DmGrpc.dmViewToSubtitle(response);
        } else {
          return false;
        }
      }
      if (tracks != null && tracks.isNotEmpty) {
        await _setSubtitle(tracks);
      } else if (response.subtitle?.incomplete == true) {
        return false;
      } else {
        vttSubtitlesIndex.value = 0;
      }
      return !stale();
    }
    return false;
  }

  Future<void> _setSubtitle(List<Subtitle> sub) async {
    subtitles.value = sub;
    if (PlatformUtils.isTV) {
      final rev = _subtitleRequest;
      final mode = Pref.subtitlePreferenceV2;
      final lang = GStorage.setting.get('tv.subtitleLanguage');
      var muted = false;
      if (mode == .auto) {
        try {
          muted = (await FlutterVolumeController.getVolume() ?? 1.0) == 0;
        } catch (_) {}
      }
      if (isClosed || tvCovered || rev != _subtitleRequest) return;
      await setSubtitle(
        tvSubtitleIndex(
          [for (final item in sub) item.lan],
          aiTracks: [for (final item in sub) item.isAi],
          preferred: lang is String ? lang : '',
          mode: mode.index,
          muted: muted,
        ),
      );
      return;
    }
    final idx = switch (Pref.subtitlePreferenceV2) {
      .off => 0,
      .on => 1,
      .withoutAi => sub.first.lan.startsWith('ai') ? 0 : 1,
      .auto =>
        !sub.first.lan.startsWith('ai') ||
                (PlatformUtils.isMobile &&
                    (await FlutterVolumeController.getVolume() ?? 0.0) <= 0.0)
            ? 1
            : 0,
    };
    await setSubtitle(idx);
  }

  void updateMediaListHistory(int aid) {
    if (args['sortField'] != null) {
      VideoHttp.medialistHistory(
        desc: _mediaDesc ? 1 : 0,
        oid: aid,
        upperMid: args['mediaId'],
      ).ignore();
    }
  }

  void makeHeartBeat() {
    if (plPlayerController.enableHeart &&
        !plPlayerController.playerStatus.isCompleted &&
        playedTime != null) {
      try {
        plPlayerController.makeHeartBeat(
          data.timeLength != null
              ? (data.timeLength! - playedTime!.inMilliseconds).abs() <= 1000
                    ? -1
                    : playedTime!.inSeconds
              : playedTime!.inSeconds,
          type: HeartBeatType.completed,
          isManual: true,
          aid: aid,
          bvid: bvid,
          cid: cid.value,
          epid: isUgc ? null : epId,
          seasonId: isUgc ? null : seasonId,
          pgcType: isUgc ? null : pgcType,
          videoType: videoType,
        );
      } catch (_) {}
    }
  }

  @override
  void onClose() {
    _playInfoRequest.reset();
    _qualityRequest?.cancel();
    _manualQualityRequest?.cancel();
    _sourceRequest++;
    _subtitleRequest++;
    _subtitleToken?.cancel();
    if (isFileSource) {
      cacheLocalProgress();
    }
    cid.close();
    introScrollCtr?.dispose();
    introScrollCtr = null;
    tabCtr.dispose();
    _scrollCtr?.dispose();
    subtitles.clear();
    vttSubtitles.clear();
    _toolbarAnimCtr?.dispose();
    _toolbarAnimCtr = null;
    onShowSettingSheet = null;
    super.onClose();
  }

  void onReset({bool isStein = false}) {
    _playInfoRequest.reset();
    _qualityRequest?.cancel();
    _manualQualityRequest?.cancel();
    _sourceRequest++;
    _subtitleRequest++;
    _subtitleToken?.cancel();
    isQuerying = false;
    _videoParts = const [];
    if (isFileSource) {
      cacheLocalProgress();
    }

    playedTime = null;
    data = PlayUrlModel();
    defaultST = null;
    videoUrl = null;
    audioUrl = null;

    // danmaku
    savedDanmaku = null;

    // subtitle
    subtitles.clear();
    vttSubtitlesIndex.value = -1;
    vttSubtitles.clear();

    // sponsor block
    if (blockConfig.enableBlock) {
      resetBlock();
    }

    // view point
    if (plPlayerController.showViewPoints) {
      viewPointList.clear();
    }

    // volume
    volume = null;

    if (!isFileSource) {
      // language
      languages.value = null;
      currLang.value = null;

      // dm trend
      _trendRequest++;
      dmTrend.value = null;

      // interactive video
      if (!isStein) {
        graphVersion = null;
      }
      _edgeRequest++;
      pendingStein = null;
      currentEdge = null;
      steinEdgeInfo = null;
      showSteinEdgeInfo.value = false;
    }
  }

  late final Rx<LoadingState<List<double>>?> dmTrend =
      Rx<LoadingState<List<double>>?>(null);
  late final RxBool showDmTrendChart = true.obs;

  int _trendRequest = 0;

  Future<void> loadDmTrend() async {
    if (isFileSource || !plPlayerController.showDmChart) return;
    final request = ++_trendRequest;
    final source = (bvid, cid.value);
    bool stale() =>
        isClosed || request != _trendRequest || source != (bvid, cid.value);
    dmTrend.value = LoadingState<List<double>>.loading();
    try {
      final res = await Request().get(
        'https://bvc.bilivideo.com/pbp/data',
        queryParameters: {
          'aid': aid,
          'bvid': bvid,
          'cid': cid.value,
          'r': 'loader',
        },
        options: Options(
          headers: {
            'user-agent': BrowserUa.pc,
            'origin': 'https://www.bilibili.com',
            'referer': 'https://www.bilibili.com/video/$bvid',
          },
        ),
      );
      if (stale()) return;
      dynamic json;
      try {
        json = (res.data['modules'] as List).first['params']['data'];
      } catch (_) {
        json = res.data;
      }
      final data = PbpData.fromJson(json);
      final stepSec = data.stepSec ?? 0;
      if (stepSec != 0 && data.events?.eDefault?.isNotEmpty == true) {
        dmTrend.value = Success(data.events!.eDefault!);
        return;
      }
      dmTrend.value = const Error(null);
    } catch (e) {
      if (stale()) return;
      dmTrend.value = const Error(null);
      if (kDebugMode) debugPrint('loadDmTrend: $e');
    }
  }

  void showNoteList(BuildContext context) {
    String? title;
    try {
      title = ugcIntroCtr.videoDetail.value.title;
    } catch (_) {}
    if (plPlayerController.isFullScreen.value || showVideoSheet) {
      final child = NoteListPage(
        oid: aid,
        enableSlide: false,
        heroTag: heroTag,
        isStein: graphVersion != null,
        title: title,
      );
      PageUtils.showVideoBottomSheet(
        context,
        child: plPlayerController.darkVideoPage
            ? Theme(data: ThemeUtils.darkTheme, child: child)
            : child,
      );
    } else {
      childKey.currentState?.showBottomSheet(
        constraints: const BoxConstraints(),
        (context) => NoteListPage(
          oid: aid,
          heroTag: heroTag,
          isStein: graphVersion != null,
          title: title,
        ),
      );
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  bool onSkipSegment() {
    try {
      if (plPlayerController.enableBlock) {
        if (listData.lastOrNull case final SegmentModel item) {
          onRemoveItem(listData.indexOf(item), item);
          if (!ownsPlayer ||
              !item.segment.contains(
                plPlayerController.positionInMilliseconds,
              )) {
            return false;
          }
          onSkip(item);
          return true;
        }
      }
    } catch (e, s) {
      Utils.reportError(e, s);
    }
    return false;
  }

  void toAudioPage() {
    int? id;
    int? extraId;
    PlaylistSource from = .UP_ARCHIVE;
    if (isPlayAll) {
      id = args['mediaId'];
      extraId = sourceType.extraId;
      from = sourceType.playlistSource!;
    } else if (isUgc) {
      try {
        id = ugcIntroCtr.videoDetail.value.ugcSeason?.id;
        if (id != null) {
          extraId = 8;
          from = .MEDIA_LIST;
        }
      } catch (_) {}
    }
    AudioPage.toAudioPage(
      itemType: 1,
      id: id,
      oid: aid,
      subId: [cid.value],
      from: from,
      heroTag: _autoPlay.value ? heroTag : null,
      start: playedTime,
      audioUrl: audioUrl,
      grpc: false,
      extraId: extraId,
      offline: isFileSource,
      playlist: isFileSource
          ? List<BiliDownloadEntryInfo>.from(localIntroCtr.list)
          : null,
      index: isFileSource ? localIntroCtr.index.rawValue : null,
    );
  }

  Future<void> onDownload(BuildContext context) async {
    VideoDetailData? videoDetail;
    List<ugc.BaseEpisodeItem>? episodes;
    PgcInfoModel? pgcItem;
    if (isUgc) {
      try {
        videoDetail = ugcIntroCtr.videoDetail.value;
        if (videoDetail.ugcSeason?.sections case final sections?) {
          episodes = <ugc.BaseEpisodeItem>[];
          for (final i in sections) {
            if (i.episodes case final e?) {
              episodes.addAll(e);
            }
          }
        } else {
          episodes = videoDetail.pages;
        }
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download ugc: $e\n\n$s');
        }
      }
    } else {
      try {
        pgcItem = pgcIntroCtr.pgcItem;
        episodes = pgcItem.episodes;
      } catch (e, s) {
        if (kDebugMode) {
          debugPrint('download pgc: $e\n\n$s');
        }
      }
    }
    if (episodes != null && episodes.isNotEmpty) {
      final downloadService = Get.find<DownloadService>();
      await downloadService.waitForInitialization;
      if (!context.mounted) {
        return;
      }
      final Set<int> cidSet = downloadService.downloadList
          .followedBy(downloadService.waitDownloadQueue)
          .map((e) => e.cid)
          .toSet();
      final targetCid = isUgc && videoDetail?.hasSeason == true
          ? ugcIntroCtr.seasonCid ?? cid.value
          : cid.value;
      final index = episodes.indexWhere((e) => e.cid == targetCid);

      showModalBottomSheet(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: const BoxConstraints(),
        builder: (context) {
          final maxChildSize =
              PlatformUtils.isMobile && !MediaQuery.isPortraitOf(context)
              ? 1.0
              : 0.7;
          final child = DraggableScrollableSheet(
            snap: true,
            expand: false,
            minChildSize: 0,
            snapSizes: [maxChildSize],
            maxChildSize: maxChildSize,
            initialChildSize: maxChildSize,
            builder: (context, scrollController) => DownloadPanel(
              index: index,
              videoDetail: videoDetail,
              pgcItem: pgcItem,
              episodes: episodes!,
              scrollController: scrollController,
              videoDetailController: this,
              heroTag: heroTag,
              ugcIntroController: isUgc ? ugcIntroCtr : null,
              cidSet: cidSet,
            ),
          );
          return ModalBottomSheetLayout.width(child: child);
        },
      );
    }
  }

  void editPlayUrl() {
    String videoUrl = this.videoUrl ?? '';
    String audioUrl = this.audioUrl ?? '';
    Widget textField({
      required String label,
      required String initialValue,
      required ValueChanged<String> onChanged,
    }) => TextFormField(
      minLines: 1,
      maxLines: 3,
      onChanged: onChanged,
      initialValue: initialValue,
      decoration: InputDecoration(
        label: Text(label),
        border: const OutlineInputBorder(),
      ),
    );
    showDialog(
      context: Get.context!,
      builder: (context) => AlertDialog(
        constraints: Style.dialogFixedConstraints,
        title: const Text('播放地址'),
        content: Column(
          spacing: 20,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            textField(
              label: 'Video Url',
              initialValue: videoUrl,
              onChanged: (value) => videoUrl = value,
            ),
            textField(
              label: 'Audio Url',
              initialValue: audioUrl,
              onChanged: (value) => audioUrl = value,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Get.back();
              this.videoUrl = videoUrl;
              this.audioUrl = audioUrl;
              playerInit();
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> onCast() async {
    SmartDialog.showLoading();
    final res = await VideoHttp.tvPlayUrl(
      cid: cid.value,
      objectId: epId ?? aid,
      playurlType: epId != null ? 2 : 1,
      qn: currentVideoQa.value?.code,
    );
    SmartDialog.dismiss();
    if (res case Success(:final response)) {
      final first = response.durl?.firstOrNull;
      if (first == null || first.playUrls.isEmpty) {
        SmartDialog.showToast('不支持投屏');
        return;
      }
      final url = VideoUtils.getCdnUrl(first.playUrls);

      String? title;
      try {
        if (isUgc) {
          title = Get.find<UgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        } else {
          title = Get.find<PgcIntroController>(
            tag: heroTag,
          ).videoDetail.value.title;
        }
      } catch (_) {}
      if (kDebugMode) {
        debugPrint(title);
      }
      Get.toNamed(
        '/dlna',
        parameters: {
          'url': url,
          'title': ?title,
        },
      );
    } else {
      res.toast();
    }
  }
}

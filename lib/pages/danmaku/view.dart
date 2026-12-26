import 'dart:convert';

import 'package:PiliPlus/pages/tv/danmaku_layer.dart';
import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/pages/danmaku/controller.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:get/get.dart' show Obx;
import 'package:material_ui/material_ui.dart';

/// 传入播放器控制器，监听播放进度，加载对应弹幕
class PlDanmaku extends StatefulWidget {
  final int cid;
  final PlPlayerController playerController;
  final bool isPipMode;
  final bool isFullScreen;
  final bool isFileSource;
  final double opacity;

  const PlDanmaku({
    super.key,
    required this.cid,
    required this.playerController,
    this.isPipMode = false,
    required this.isFullScreen,
    required this.isFileSource,
    this.opacity = 1,
  });

  @override
  State<PlDanmaku> createState() => _PlDanmakuState();

  bool get notFullscreen => !isFullScreen || isPipMode;
}

class _PlDanmakuState extends State<PlDanmaku> {
  PlPlayerController get playerController => widget.playerController;

  late final PlDanmakuController _plDanmakuController;
  DanmakuController<DanmakuExtra>? _controller;
  int latestAddedPosition = -1;

  @override
  void initState() {
    super.initState();
    _plDanmakuController = PlDanmakuController(
      widget.cid,
      playerController,
      widget.isFileSource,
    );
    if (playerController.enableShowDanmaku.value) {
      _plDanmakuController.segments.prime(
        playerController.positionInMilliseconds,
      );
    }
    playerController
      ..addStatusLister(playerListener)
      ..addPositionListener(videoPositionListen);
  }

  @override
  void didUpdateWidget(PlDanmaku oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notFullscreen != widget.notFullscreen &&
        !DanmakuOptions.sameFontScale) {
      _controller?.updateOption(
        DanmakuOptions.get(
          notFullscreen: widget.notFullscreen,
          speed: playerController.playbackSpeed,
        ),
      );
    }
    if (widget.cid != oldWidget.cid) {
      latestAddedPosition = -1;
      _controller?.clear();
      _plDanmakuController.reset(widget.cid);
      if (playerController.enableShowDanmaku.value &&
          playerController.cid == widget.cid) {
        _plDanmakuController.segments.prime(
          playerController.positionInMilliseconds,
        );
      }
    }
  }

  // 播放器状态监听
  void playerListener(PlayerStatus status) {
    if (_controller case final controller?) {
      if (status.isPlaying) {
        controller.resume();
      } else {
        controller.pause();
      }
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  void videoPositionListen(Duration position) {
    if (_controller == null ||
        (PlatformUtils.isTV && playerController.cid != widget.cid) ||
        !playerController.enableShowDanmaku.value ||
        (PlatformUtils.isTV && playerController.danmakuOpacity.value <= 0)) {
      return;
    }

    if (!playerController.showDanmaku && !widget.isPipMode) {
      return;
    }

    if (!playerController.playerStatus.isPlaying ||
        (PlatformUtils.isTV && playerController.isBuffering.value)) {
      return;
    }

    int currentPosition = position.inMilliseconds;
    currentPosition -= currentPosition % 100; //取整百的毫秒数
    if (currentPosition == latestAddedPosition) {
      return;
    }
    final previous = latestAddedPosition;
    latestAddedPosition = currentPosition;
    // Media3 can advance several 100 ms buckets per notification.
    final start =
        PlatformUtils.isTV &&
            previous >= 0 &&
            currentPosition > previous &&
            currentPosition - previous <= 900
        ? previous + 100
        : currentPosition;
    final markLikes = PlatformUtils.isTV && tvPref('tv.highLike', true);
    final blockColorful = DanmakuOptions.blockColorful;
    final danmakuWeight = DanmakuOptions.danmakuWeight;
    for (var t = start; t <= currentPosition; t += 100) {
      final currentDanmakuList = _plDanmakuController.getCurrentDanmaku(t);
      if (currentDanmakuList == null) continue;
      for (DanmakuElem e in currentDanmakuList) {
        if (e.weight < danmakuWeight) continue;
        if (e.mode == 7) {
          if (_controller!.option.hideSpecial) continue;
          try {
            _controller!.addDanmaku(
              SpecialDanmakuContentItem.fromList(
                DmUtils.decimalToColor(e.color),
                e.fontsize.toDouble(),
                jsonDecode(e.content.replaceAll('\n', '\\n')),
                extra: VideoDanmaku(
                  id: e.id.toInt(),
                  mid: e.midHash,
                  like: e.likeCount.toInt(),
                ),
              ),
            );
          } catch (_) {}
        } else {
          _controller!.addDanmaku(
            DanmakuContentItem(
              tvDanmakuText(e.content, e.attr, markLikes),
              color: blockColorful
                  ? Colors.white
                  : DmUtils.decimalToColor(e.color),
              type: DmUtils.getPosition(e.mode),
              isColorful:
                  playerController.showVipDanmaku &&
                  e.colorful == DmColorfulType.VipGradualColor,
              count: e.count > 1 ? e.count : null,
              selfSend: e.isSelf,
              extra: VideoDanmaku(
                id: e.id.toInt(),
                mid: e.midHash,
                like: e.likeCount.toInt(),
              ),
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    playerController
      ..removePositionListener(videoPositionListen)
      ..removeStatusLister(playerListener);
    if (identical(playerController.danmakuController, _controller)) {
      playerController.danmakuController = null;
    }
    _plDanmakuController.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final option = DanmakuOptions.get(
      notFullscreen: widget.notFullscreen,
      speed: playerController.playbackSpeed,
    );
    void bind(DanmakuController<DanmakuExtra> controller) {
      playerController.danmakuController = _controller = controller;
      playerController.danmakuSegments = _plDanmakuController.segments;
      if (PlatformUtils.isTV && !playerController.playerStatus.isPlaying) {
        controller.pause();
      }
    }

    if (PlatformUtils.isTV) {
      return Obx(
        () => TvDanmakuLayer<DanmakuExtra>(
          useNative: tvPref('tv.nativeDanmaku', true),
          visible: widget.opacity > 0,
          buffering: playerController.isBuffering.value,
          opacity: widget.opacity,
          createdController: bind,
          option: option,
        ),
      );
    }
    return DanmakuScreen<DanmakuExtra>(createdController: bind, option: option);
  }
}

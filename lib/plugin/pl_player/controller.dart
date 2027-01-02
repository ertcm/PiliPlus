import 'package:PiliPlus/utils/video_utils.dart';

import 'dart:async' show StreamSubscription, Timer, unawaited;
import 'dart:convert' show ascii, utf8;
import 'dart:io' show Platform;
import 'dart:math' show max, min;
import 'dart:ui' as ui;

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/double_tap_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/duration.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/heart_beat_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/screenshot_layout.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/android/android_helper.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/asset_utils.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/box_ext.dart';
import 'package:PiliPlus/utils/extension/native_geometry_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/pip_helper.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart'
    show DeviceOrientation, HapticFeedback, KeyDownEvent, MethodChannel;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:PiliPlus/pages/tv/media3.dart';
import 'package:PiliPlus/pages/tv/exit_history.dart';
import 'package:PiliPlus/pages/danmaku/segment_cache.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart'
    show
        TvBackgroundPlayback,
        TvHistoryWrites,
        TvLiveRecovery,
        TvSourceChanges,
        tvPlaybackHint,
        tvReachedEnd;
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/audio_focus.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:native_device_orientation/native_device_orientation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi show Size, Rectangle;
import 'package:path/path.dart' as path;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

typedef PlayCallback = Future<void>? Function();
typedef PlayOwner = ({String tag, Type? type});

class PlPlayerController with BlockConfigMixin, AudioNormalizationMixin {
  PlatformPlayer? _videoPlayerController;
  TvExitSession? _exitSession;
  VideoController? _videoController;

  static PlPlayerController? _instance;

  PlayerStatus playerStatus = .paused;

  final Rx<DataStatus> dataStatus = Rx(.none);
  String? tvFailure;

  void tvLoadFailed(String message) {
    if (_playerCount == 0) return;
    // A stopped native SurfaceView sits above Flutter's retry prompt. Do not
    // freeze the last frame of comments over the error message and action.
    danmakuController?.clear();
    tvFailure = message;
    isBuffering.value = false;
    dataStatus.value = .error;
  }

  Duration? seekToPos;
  bool hasToasted = false;
  final RxBool isSeeking = false.obs;

  final RxInt position = RxInt(0);
  final RxInt seekPosition = RxInt(0);
  int get progress =>
      isSeeking.value && hoverDx == null ? seekPosition.value : position.value;

  int get positionInMilliseconds =>
      videoPlayerController?.state.position.inMilliseconds ?? 0;

  final RxInt buffered = RxInt(0);

  final RxInt duration = RxInt(0);

  int durationInMilliseconds = 0;

  void updateDuration(Duration value) {
    duration.value = value.inSeconds;
    durationInMilliseconds = value.inMilliseconds;
  }

  int _playerCount = 0;

  late double lastPlaybackSpeed = 1.0;
  final RxDouble _playbackSpeed = Pref.playSpeedDefault.obs;
  late final RxDouble _longPressSpeed = Pref.longPressSpeedDefault.obs;

  final RxDouble volume = RxDouble(
    PlatformUtils.isDesktop ? Pref.desktopVolume : 1.0,
  );
  final setSystemBrightness = Pref.setSystemBrightness;

  final RxDouble brightness = (-1.0).obs;

  final RxBool showControls = false.obs;

  final RxBool showBrightnessStatus = false.obs;

  final RxBool longPressStatus = false.obs;

  final RxBool controlsLock = false.obs;

  final RxBool isFullScreen = false.obs;
  bool isLive = false;

  bool _isVertical = false;

  final Rx<VideoFitType> videoFit = Rx(.contain);

  late final RxBool continuePlayInBackground =
      Pref.continuePlayInBackground.obs;

  bool _autoPlay = false;

  // 记录历史记录
  int? _aid;
  int? get currentAid => _aid;
  String? _bvid;
  int? cid;
  int? _epid;
  int? _seasonId;
  int? _pgcType;
  VideoType _videoType = VideoType.ugc;
  int _heartDuration = 0;
  int _seekRequest = 0;
  bool _waitingForOffset = false;
  bool get acceptZero =>
      !_waitingForOffset && !_processing && dataStatus.value == .loaded;
  int? width;
  int? height;

  bool get tryLook => MysteryUnlock.useGuestPreview(
    loggedIn: Accounts.get(AccountType.video).isLogin,
    prefer1080: Pref.p1080,
  );

  late DataSource dataSource;

  Timer? _timer;

  Box setting = GStorage.setting;

  // final Durations durations;

  String get bvid => _bvid!;

  /// 视频播放速度
  double get playbackSpeed => _tvHeldRate ?? _playbackSpeed.value;

  // 长按倍速
  double get longPressSpeed => _longPressSpeed.value;

  /// [videoPlayerController] instance of Player
  PlatformPlayer? get videoPlayerController => _videoPlayerController;

  /// [videoController] instance of Player
  VideoController? get videoController => _videoController;

  bool isMuted = false;

  /// 听视频
  late final RxBool onlyPlayAudio = false.obs;

  /// 镜像
  late final RxBool flipX = false.obs;

  late final RxBool flipY = false.obs;

  final RxBool isBuffering = true.obs;

  /// 全屏方向
  // ignore: unnecessary_getters_setters
  bool get isVertical => _isVertical;

  set isVertical(bool value) {
    _isVertical = value;
  }

  /// 弹幕开关
  late final RxBool enableShowDanmaku = Pref.enableShowDanmaku.obs;
  late final RxBool enableShowLiveDanmaku = Pref.enableShowLiveDanmaku.obs;
  RxBool get enableShowDanmakuAdaptive =>
      isLive ? enableShowLiveDanmaku : enableShowDanmaku;

  late final bool autoPiP = Pref.autoPiP;
  bool get isPipMode =>
      (Platform.isAndroid && AndroidHelper.isPipMode) ||
      (PlatformUtils.isDesktop && isDesktopPip);
  late bool isDesktopPip = false;
  late nativeapi.Rectangle _lastWindowBounds;
  static nativeapi.Rectangle? _lastPipBounds;

  nativeapi.Rectangle _adjustPipBounds(
    nativeapi.Rectangle lastRect,
    nativeapi.Size size,
    double aspectRatio,
  ) {
    final lastSize = lastRect.size;
    final lastOrientation = lastSize.orientation;
    final orientation = size.orientation;

    if (lastOrientation != orientation) {
      final double width, height;
      switch (orientation) {
        case .portrait:
          if (lastSize.width > size.height) {
            height = min(lastSize.width, _lastWindowBounds.size.height);
            width = height * aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
        case .landscape:
          if (lastSize.height > size.width) {
            width = lastSize.height;
            height = width / aspectRatio;
          } else {
            height = size.height;
            width = size.width;
          }
      }

      return _lastPipBounds = nativeapi.Rectangle(
        x: lastRect.x,
        y: lastRect.y,
        width: width,
        height: height,
      );
    }
    return _lastPipBounds = nativeapi.Rectangle(
      x: lastRect.x,
      y: lastRect.y,
      width: lastSize.width,
      height: lastSize.width / aspectRatio,
    );
  }

  bool updatePipBounds(Window window) {
    if (isDesktopPip) {
      _lastPipBounds = window.bounds;
      return true;
    }
    return false;
  }

  late final showWindowTitleBar = Pref.showWindowTitleBar;
  late final RxBool isAlwaysOnTop = false.obs;
  void setAlwaysOnTop(bool value, {Window? window}) {
    window ??= WindowController.instance.window;
    if (window == null) return;

    isAlwaysOnTop.value = value;
    window.isAlwaysOnTop = value;
  }

  void exitDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    isDesktopPip = false;
    isFullScreen.value = false;
    if (showWindowTitleBar) window.titleBarStyle = .normal;
    window
      ..minimumSize = DeviceUtils.desktopMinSize
      ..bounds = _lastWindowBounds
      ..aspectRatio = 0;
    setAlwaysOnTop(false, window: window);
  }

  void enterDesktopPip() {
    final window = WindowController.instance.window;
    if (window == null) return;

    if (isFullScreen.value) return;

    isDesktopPip = true;
    isFullScreen.value = true;

    _lastWindowBounds = window.bounds;

    if (showWindowTitleBar) window.titleBarStyle = .hidden;

    const shortSide = 280.0;
    const minShortSide = 160.0;
    final nativeapi.Size size;
    final nativeapi.Size minimumSize;
    final state = videoPlayerController!.state;
    int width = state.width;
    int height = state.height;
    if (width == 0) width = this.width ?? 16;
    if (height == 0) height = this.height ?? 9;
    final aspectRatio = width / height;
    if (height > width) {
      size = nativeapi.Size(width: shortSide, height: shortSide / aspectRatio);
      minimumSize = nativeapi.Size(
        width: minShortSide,
        height: minShortSide / aspectRatio,
      );
    } else {
      size = nativeapi.Size(width: shortSide * aspectRatio, height: shortSide);
      minimumSize = nativeapi.Size(
        width: minShortSide * aspectRatio,
        height: minShortSide,
      );
    }

    window.minimumSize = minimumSize;
    setAlwaysOnTop(true, window: window);
    if (_lastPipBounds != null) {
      window.bounds = _adjustPipBounds(_lastPipBounds!, size, aspectRatio);
    } else {
      window.contentSize = size;
    }
    window.aspectRatio = aspectRatio;
  }

  void toggleDesktopPip() {
    if (isDesktopPip) {
      exitDesktopPip();
    } else {
      enterDesktopPip();
    }
  }

  late bool _isAutoEnterPip = false;
  bool get isAutoEnterPip => _isAutoEnterPip;

  static bool get _isCurrVideoPage {
    final routing = Get.routing;
    if (routing.route is! GetPageRoute) {
      return false;
    }
    return _isVideoPage(routing.current);
  }

  static bool _isVideoPage(String routeName) {
    return routeName == '/videoV' || routeName == '/liveRoom';
  }

  void enterPip({bool autoEnter = false}) {
    if (videoPlayerController case NativePlayer(:final state)) {
      if (Platform.isIOS) {
        if (videoController?.id.value case final textureId?) {
          IOSPipHelper.enter(
            textureId,
            width: state.width == 0 ? width : state.width,
            height: state.height == 0 ? height : state.height,
            autoEnter: autoEnter,
            state: _iosPipState(state),
          );
        }
        return;
      }
      PageUtils.enterPip(
        autoEnter: autoEnter,
        width: state.width == 0 ? width : state.width,
        height: state.height == 0 ? height : state.height,
        isLive: isLive,
        isPlaying: playerStatus.isPlaying,
      );
    }
  }

  void _disableAutoEnterPip() {
    if (_isAutoEnterPip) {
      if (Platform.isIOS) {
        IOSPipHelper.disableAutoEnter();
      } else {
        PiliAndroidHelper.disableAutoEnterPip();
      }
    }
  }

  Map<String, Object> _iosPipState(PlayerState state, [Duration? position]) {
    return {
      'isPlaying': playerStatus.isPlaying,
      'isBuffering': isBuffering.value,
      'isLive': isLive,
      'position': (position ?? state.position).inMilliseconds,
      'duration': durationInMilliseconds,
      'speed': state.rate,
    };
  }

  void _updateIOSPip([Duration? position]) {
    if (Platform.isIOS && IOSPipHelper.needsUpdate) {
      if (_videoPlayerController case final player?) {
        IOSPipHelper.update(_iosPipState(player.state, position));
      }
    }
  }

  // 弹幕相关配置
  late final enableTapDm = PlatformUtils.isMobile && Pref.enableTapDm;
  late RuleFilter filters = PlatformUtils.isTV
      ? RuleFilter.empty()
      : Pref.danmakuFilterRule;
  // 关联弹幕控制器
  DanmakuController<DanmakuExtra>? danmakuController;
  DanmakuSegments? danmakuSegments;
  bool showDanmaku = true;
  Set<int> dmState = <int>{};
  late final mergeDanmaku = Pref.mergeDanmaku;
  late final String midHash = getCrc32(
    ascii.encode(Accounts.main.mid.toString()),
    0,
  ).toRadixString(16);
  late final RxDouble danmakuOpacity = Pref.danmakuOpacity.obs;

  late List<double> speedList = Pref.speedList;
  late bool enableAutoLongPressSpeed = Pref.enableAutoLongPressSpeed;
  late final showControlDuration = Pref.enableLongShowControl
      ? const Duration(seconds: 30)
      : const Duration(seconds: 3);
  // 字幕
  late double subtitleFontScale = Pref.subtitleFontScale;
  late double subtitleFontScaleFS = Pref.subtitleFontScaleFS;
  late int subtitlePaddingH = Pref.subtitlePaddingH;
  int? tmpSubtitlePaddingB;
  late int subtitlePaddingB = Pref.subtitlePaddingB;
  late double subtitleBgOpacity = Pref.subtitleBgOpacity;
  final bool showVipDanmaku =
      MysteryUnlock.forceVipDanmaku || Pref.showVipDanmaku;
  late double subtitleStrokeWidth = Pref.subtitleStrokeWidth;
  late int subtitleFontWeight = Pref.subtitleFontWeight;

  // settings
  late final showFSActionItem = Pref.showFSActionItem;
  late final enableShrinkVideoSize = Pref.enableShrinkVideoSize;
  late final darkVideoPage = Pref.darkVideoPage;
  late final enableSlideVolumeBrightness = Pref.enableSlideVolumeBrightness;
  late final enableSlideFS = Pref.enableSlideFS;
  late final enableScrollVolume = Pref.enableScrollVolume;
  late final enableDragSubtitle = Pref.enableDragSubtitle;
  late final fastForBackwardInSeconds = Pref.fastForBackwardDuration;
  late final fastForBackwardDuration = Duration(
    seconds: fastForBackwardInSeconds,
  );

  late final horizontalSeasonPanel = Pref.horizontalSeasonPanel;
  late final preInitPlayer = Pref.preInitPlayer;
  late final showRelatedVideo = Pref.showRelatedVideo;
  late final showVideoReply = Pref.showVideoReply;
  late final showBangumiReply = Pref.showBangumiReply;
  late final reverseFromFirst = Pref.reverseFromFirst;
  late final horizontalPreview = Pref.horizontalPreview;
  late bool showDmChart = Pref.showDmChart;
  late final showViewPoints = Pref.showViewPoints;
  late final showFsScreenshotBtn = Pref.showFsScreenshotBtn;
  late final showFsLockBtn = Pref.showFsLockBtn;
  late final keyboardControl = Pref.keyboardControl;
  late final uiScale = Pref.uiScale;

  late final bool autoEnterFullScreen = Pref.autoEnterFullScreen;
  late final bool autoExitFullscreen = Pref.autoExitFullscreen;
  late final bool autoPlayEnable = Pref.autoPlayEnable;
  late final bool enableVerticalExpand = Pref.enableVerticalExpand;
  late final bool pipNoDanmaku = Pref.pipNoDanmaku;

  late final bool tempPlayerConf = PlatformUtils.isTV
      ? !tvPref('tv.global', false)
      : Pref.tempPlayerConf;

  late int? cacheVideoQa = PlatformUtils.isMobile || Platform.isLinux
      ? null
      : Pref.defaultVideoQa;
  late int cacheAudioQa = Pref.defaultAudioQa;
  static final _historyWrites = TvHistoryWrites.shared;
  final _heartbeatOwner = Accounts.heartbeat;
  bool get enableHeart =>
      _heartbeatOwner.isLogin &&
      identical(_heartbeatOwner, Accounts.heartbeat) &&
      !Pref.historyPause;
  late final bool tvSoftwareSession = PlatformUtils.isTV && tvMpv.forceSoftware;
  late String? hwdec =
      Pref.enableHA &&
          !tvSoftwareSession &&
          (!PlatformUtils.isTV || Pref.hardwareDecoding != 'no')
      ? Pref.hardwareDecoding
      : null;

  late final progressType = Pref.btmProgressBehavior;
  late final enableQuickDouble = Pref.enableQuickDouble;
  late final fullScreenGestureReverse = Pref.fullScreenGestureReverse;

  late final isRelative = Pref.useRelativeSlide;
  late final offset = isRelative
      ? Pref.sliderDuration / 100
      : Pref.sliderDuration * 1000;

  num get sliderScale => isRelative ? durationInMilliseconds * offset : offset;

  // 播放顺序相关
  late PlayRepeat playRepeat = Pref.playRepeat;

  TextStyle get subTitleStyle => TextStyle(
    height: 1.5,
    fontSize:
        16 * (isFullScreen.value ? subtitleFontScaleFS : subtitleFontScale),
    letterSpacing: 0.1,
    wordSpacing: 0.1,
    color: Colors.white,
    fontWeight: FontWeight.values[subtitleFontWeight],
    backgroundColor: subtitleBgOpacity == 0
        ? null
        : Colors.black.withValues(alpha: subtitleBgOpacity),
  );

  late final Rx<SubtitleViewConfiguration> subtitleConfig = getSubConfig.obs;

  SubtitleViewConfiguration get getSubConfig {
    final subTitleStyle = this.subTitleStyle;
    return SubtitleViewConfiguration(
      style: subTitleStyle,
      strokeStyle: subtitleBgOpacity == 0
          ? subTitleStyle.copyWith(
              color: null,
              background: null,
              backgroundColor: null,
              foreground: Paint()
                ..color = Colors.black
                ..style = PaintingStyle.stroke
                ..strokeWidth = subtitleStrokeWidth,
            )
          : null,
      padding: EdgeInsets.only(
        left: subtitlePaddingH.toDouble(),
        right: subtitlePaddingH.toDouble(),
        bottom: subtitlePaddingB.toDouble(),
      ),
      textScaleFactor: 1,
    );
  }

  void updateSubtitleStyle() {
    subtitleConfig.value = getSubConfig;
  }

  void onUpdatePadding(EdgeInsets padding) {
    tmpSubtitlePaddingB = null;
    subtitlePaddingB = padding.bottom.round().clamp(0, 200);
    updateSubtitleStyle();
    putSubtitleSettings();
  }

  static PlPlayerController? get instance => _instance;

  static bool instanceExists() {
    return _instance != null;
  }

  static void setPlayCallBack(
    PlayCallback? playCallBack, {
    PlayOwner? playOwner,
  }) {
    _playCallBack = playCallBack;
    _playOwner = playOwner;
  }

  static PlayOwner? _playOwner;
  static PlayOwner? get playOwner => _playOwner;
  static PlayCallback? _playCallBack;

  static Future<void>? playIfExists() {
    return _playCallBack?.call();
  }

  // try to get PlayerStatus
  static PlayerStatus? getPlayerStatusIfExists() {
    return _instance?.playerStatus;
  }

  static Future<void>? pauseIfExists({
    bool notify = true,
    bool isInterrupt = false,
  }) {
    if (_instance?.playerStatus.isPlaying == true ||
        _instance?.tvAudioFocus.interrupted == true ||
        (PlatformUtils.isTV && _instance?._background.requested == true)) {
      return _instance?.pause(notify: notify, isInterrupt: isInterrupt);
    }
    return null;
  }

  static Future<void>? seekToIfExists(Duration position) {
    return _instance?.seekTo(position);
  }

  static double? getVolumeIfExists() {
    return _instance?.volume.value;
  }

  static Future<void>? setVolumeIfExists(
    double volumeNew, {
    bool showIndicator = true,
  }) {
    return _instance?.setVolume(volumeNew, showIndicator: showIndicator);
  }

  Box video = GStorage.video;

  bool visible = true;

  DeviceOrientation? _orientation;
  late final checkIsAutoRotate = Platform.isAndroid && mode != .gravity;
  StreamSubscription<OrientationParams>? _orientationListener;

  void _stopOrientationListener() {
    _orientationListener?.cancel();
    _orientationListener = null;
  }

  void _onOrientationChanged(OrientationParams param) {
    _orientation = param.orientation;
    if (Platform.isIOS && !visible) return;
    if (controlsLock.value) return;
    final orientation = param.orientation;
    final isFullScreen = this.isFullScreen.value;
    if (checkIsAutoRotate &&
        param.isAutoRotate != true &&
        (!isFullScreen ||
            _isVertical ||
            orientation == .portraitUp ||
            orientation == .portraitDown)) {
      return;
    }
    switch (orientation) {
      case .portraitUp:
        if (!horizontalScreen && !_isVertical && isFullScreen) {
          if (!isManualFS) {
            triggerFullScreen(status: false, orientation: orientation);
          }
        } else {
          portraitUpMode();
        }
      case .portraitDown:
        if (!horizontalScreen) return;
        portraitDownMode();
      case .landscapeLeft:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeLeftMode();
        }
      case .landscapeRight:
        if (!horizontalScreen && !isFullScreen) {
          triggerFullScreen(orientation: orientation, isManualFS: false);
        } else {
          landscapeRightMode();
        }
    }
  }

  static const _activity = MethodChannel('piliplus.tv/lifecycle');
  final _background = TvBackgroundPlayback();
  final tvAudioFocus = TvAudioFocus();

  bool get tvWantsPlayback => _background.requested;
  bool get tvMayPlayNow => _background.canPlayNow;

  bool get tvPlayAfterChange => _background.afterChange(
    playing: _requestingPlay || playerStatus.isPlaying,
    failed: dataStatus.value == .error,
  );

  Future<void> pauseForTvTimer() {
    _autoPlay = false;
    return pause();
  }

  AppLifecycleListener? _lifecycle;
  int _playCommand = 0;
  bool _requestingPlay = false;

  void _appStateChanged(AppLifecycleState state) {
    if (_playerCount == 0 && state == .resumed) return;
    _background.update(
      state,
      playing:
          _requestingPlay ||
          playerStatus.isPlaying ||
          _videoPlayerController?.state.playing == true,
      allowBackground: continuePlayInBackground.value,
      pause: () => pause(temporary: true),
      resume: () {
        if (_playerCount > 0 &&
            _videoPlayerController != null &&
            dataStatus.value != .error &&
            !isCompleted) {
          play();
        }
      },
    );
  }

  // 添加一个私有构造函数
  PlPlayerController._() {
    if (PlatformUtils.isTV) {
      _lifecycle = AppLifecycleListener(onStateChange: _appStateChanged);
      _activity.setMethodCallHandler((call) async {
        if (call.method == 'leaving' &&
            _playerCount > 0 &&
            !autoPiP &&
            identical(this, _instance)) {
          _appStateChanged(.hidden);
        }
      });
      if (WidgetsBinding.instance.lifecycleState case final initial?) {
        _appStateChanged(initial);
      }
    } else if (PlatformUtils.isMobile && !DeviceUtils.isChromeOS) {
      _orientationListener = NativeDeviceOrientationPlatform.instance
          .onOrientationChanged(
            checkIsAutoRotate: checkIsAutoRotate,
            angleDegrees: Platform.isAndroid ? Pref.angleDegrees : null,
          )
          .listen(_onOrientationChanged);
    }

    if (Platform.isAndroid && autoPiP) {
      if (DeviceUtils.sdkInt < 31) {
        final func = Runnable.implement($Runnable(run: _onUserLeaveHint));
        AndroidHelper$ToDart.onUserLeaveHint = func;
        func.release();
      } else {
        _isAutoEnterPip = true;
      }
    } else if (Platform.isIOS && autoPiP && IOSPipHelper.isAvailable) {
      _isAutoEnterPip = true;
    }
  }

  void _onUserLeaveHint() {
    if (playerStatus.isPlaying && _isCurrVideoPage) {
      enterPip();
    }
  }

  // 获取实例 传参
  static PlPlayerController getInstance({bool isLive = false}) {
    // 如果实例尚未创建，则创建一个新实例
    return (_instance ??= PlPlayerController._())
      ..isLive = isLive
      .._playerCount += 1;
  }

  final _sourceChanges = TvSourceChanges();
  int get sourceRevision => _sourceChanges.revision;
  Timer? _streamRetry;
  bool _retriedStream = false;
  ({TvLiveRecovery session, bool Function() interrupt})? _liveRecovery;
  bool _processing = false;
  bool get processing => _processing;

  // offline
  bool get isFileSource => dataSource is FileSource;

  // 初始化资源
  Future<void> setDataSource(
    DataSource dataSource, {
    bool isLive = false,
    bool autoplay = true,
    // 初始化播放位置
    Duration? seekTo,
    // 初始化播放速度
    double speed = 1.0,
    int? width,
    int? height,
    Duration? duration,
    // 方向
    bool? isVertical,
    // 记录历史记录
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
    VoidCallback? onInit,
    Volume? volume,
    bool autoFullScreenFlag = false,
    int? rotate,
    bool Function()? stillWanted,
    ({TvLiveRecovery session, bool Function() interrupt})? liveRecovery,
  }) async {
    if (_playerCount == 0) return;
    _shaderRevision++;
    _streamRetry?.cancel();
    _retriedStream = false;
    _liveRecovery = null;
    _background.beginSource(autoplay: autoplay);
    _autoPlay = autoplay;
    tvAudioFocus.cancel();
    _playCommand++;
    _requestingPlay = false;
    _processing = true;
    _seekRequest++;
    ++_rateCommand;
    _tvHeldRate = null;
    await _sourceChanges.replace((isLatest) async {
      bool current() =>
          isLatest() && _playerCount > 0 && (stillWanted?.call() ?? true);
      try {
        if (!current()) return;
        this.isLive = isLive;
        _videoType = videoType ?? VideoType.ugc;
        this.width = width;
        this.height = height;
        this.dataSource = dataSource;
        // 初始化数据加载状态
        tvFailure = null;
        dataStatus.value = DataStatus.loading;
        // 初始化全屏方向
        _isVertical = isVertical ?? false;
        _aid = aid;
        _bvid = bvid;
        this.cid = cid;
        _epid = epid;
        _seasonId = seasonId;
        _pgcType = pgcType;

        if (showSeekPreview) {
          _clearPreview();
        }
        cancelLongPressTimer();
        if (_videoPlayerController != null &&
            _videoPlayerController!.state.playing) {
          // Stop the previous URL without cancelling the incoming autoplay.
          await pause(notify: false, temporary: true);
        }

        if (!current()) return;
        _liveRecovery = liveRecovery;
        _liveRecovery?.session.requested = false;
        // 配置Player 音轨、字幕等等
        await _createVideoController(
          dataSource,
          seekTo,
          volume,
          rotate,
          duration,
          current,
        );

        if (_playerCount == 0) {
          _removeListeners();
          _videoPlayerController?.dispose();
          _videoPlayerController = null;
          _videoController = null;
          return;
        }

        if (!current()) return;
        updateDuration(duration ?? _videoPlayerController!.state.duration);
        position.value = buffered.value = seekTo?.inSeconds ?? 0;

        if (dataStatus.value == .error) return;
        dataStatus.value = .loaded;

        if (autoFullScreenFlag && autoEnterFullScreen) {
          triggerFullScreen(status: true);
        }

        await _initializePlayer(current);
        if (current() && dataStatus.value != .error) onInit?.call();
      } catch (err, stackTrace) {
        if (!current()) return;
        tvLoadFailed(tvPlaybackHint(err.runtimeType.toString()));
        if (kDebugMode) {
          debugPrint(stackTrace.toString());
          debugPrint('plPlayer err: ${err.runtimeType}');
        }
      } finally {
        if (isLatest()) _processing = false;
      }
    });
  }

  String? shadersDirPath;
  Future<String> get copyShadersToExternalDirectory async {
    if (shadersDirPath != null) {
      return shadersDirPath!;
    }

    return shadersDirPath = await AssetUtils.getOrCopy(
      'assets/shaders',
      Assets.mpvAnime4KShaders.followedBy(Assets.mpvAnime4KShadersLite),
      path.join(appSupportDirPath, 'anime_shaders'),
    );
  }

  bool get isAnim => SuperResolutionType.isAnime(_pgcType);
  final superResolutionType = SuperResolutionType.disable.obs;
  int _shaderRevision = 0;
  SuperResolutionType? _animeOverride;
  (String?, SuperResolutionType)? _videoOverride;
  SuperResolutionType? _appliedShader = SuperResolutionType.disable;

  Future<void> setShader([SuperResolutionType? selection]) async {
    final player = _videoPlayerController;
    if (player is! NativePlayer) {
      if (selection != null) SmartDialog.showToast('超分辨率仅在 mpv 内核可用');
      return;
    }
    final revision = ++_shaderRevision;
    bool current() =>
        revision == _shaderRevision &&
        _playerCount > 0 &&
        identical(player, _videoPlayerController);
    final mode = SuperResolutionType.forSource(
      hardware: hwdec != null,
      live: isLive,
      pgcType: _pgcType,
      saved: isAnim ? Pref.superResolutionType : SuperResolutionType.disable,
      manual:
          selection ??
          (isAnim
              ? _animeOverride
              : _videoOverride?.$1 == _bvid
              ? _videoOverride?.$2
              : null),
    );
    if (mode != _appliedShader) {
      final shaders = mode == .disable
          ? ''
          : PathUtils.buildShadersAbsolutePath(
              await copyShadersToExternalDirectory,
              mode == .efficiency
                  ? Assets.mpvAnime4KShadersLite
                  : Assets.mpvAnime4KShaders,
            );
      if (!current()) return;
      _appliedShader = null; // A superseding source must restore a known state.
      await player.command([
        'change-list',
        'glsl-shaders',
        mode == .disable ? 'clr' : 'set',
        shaders,
      ]);
      if (!current()) return;
      _appliedShader = mode;
    }
    superResolutionType.value = mode;
    if (selection == null) return;
    if (isAnim) {
      _animeOverride = mode;
      if (!tempPlayerConf) {
        await setting.put(SettingBoxKey.superResolutionType, mode.index);
      }
    } else {
      _videoOverride = (_bvid, mode);
    }
  }

  Future<PlatformPlayer> _initPlayer() async {
    assert(_videoPlayerController == null);
    if (PlatformUtils.isTV && Platform.isAndroid && tvMpv.selectExo()) {
      final media = TvMedia3(BrowserUa.pc);
      _startListeners(media);
      return media;
    }
    final opt = {
      'video-sync': Pref.videoSync,
      if (Platform.isAndroid) 'ao': Pref.audioOutput,
    };
    final autosync = Pref.autosync;
    if (autosync != '0') {
      opt['autosync'] = autosync;
    }

    final player = await Player.create(
      configuration: PlayerConfiguration(
        logLevel: kDebugMode ? .warn : .error,
        options: opt,
      ),
    );

    // >100% 的音量走 af 增益+限幅，避免直接放大 mpv volume 导致削波
    try {
      await setVolumeCapped(
        player,
        PlatformUtils.isMobile ? Pref.playerVolume / 100 : volume.value,
      );

      assert(_videoController == null);

      _videoController = await VideoController.create(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hwdec != null,
          androidAttachSurfaceAfterVideoParameters: false,
          hwdec: hwdec,
        ),
      );

      if (Platform.isAndroid) {
        // Avoid sizing the surface using mpv's idle window between media loads.
        player.setProperty('force-window', 'no');
      }

      player.setMediaHeader(
        userAgent: BrowserUa.pc,
        referer: HttpString.baseUrl,
      );

      _startListeners(player);
      return player;
    } catch (_) {
      _removeListeners();
      _videoController = null;
      await player.dispose();
      rethrow;
    }
  }

  late final buffer = Pref.initBuffer(_playbackSpeed.value);
  late final liveBuffer = Pref.initLiveBuffer();

  // 配置播放器
  Future<void> _createVideoController(
    DataSource dataSource,
    Duration? seekTo,
    Volume? volume,
    int? rotate,
    Duration? duration,
    bool Function() current,
  ) async {
    isBuffering.value = false;
    _heartDuration = 0;
    _waitingForOffset = (seekTo?.inMilliseconds ?? 0) > 0;
    danmakuController?.clear();

    var player = _videoPlayerController;

    if (player == null) {
      player = await _initPlayer();
      if (_playerCount == 0) {
        _removeListeners();
        player.dispose();
        player = null;
        _videoController = null;
        return;
      }
      _videoPlayerController = player;
      if (PlatformUtils.isTV && Platform.isAndroid && Pref.enableLog) {
        _exitSession = TvExitSession();
        unawaited(_exitSession!.start(exo: player is TvMedia3));
      }
      _appliedShader = SuperResolutionType.disable;
    }
    if (!current()) return;
    if (player is NativePlayer) {
      try {
        await setShader();
      } catch (_) {
        // An optional mpv filter must never prevent opening a video.
        if (!current()) return;
        _appliedShader = null;
        superResolutionType.value = SuperResolutionType.disable;
        SmartDialog.showToast('无法应用超分辨率，已继续播放');
      }
      if (!current()) return;
    }
    if (player is TvMedia3) {
      player.state.rate = isLive ? 1.0 : playbackSpeed;
      String uri(String value) =>
          dataSource is FileSource ? Uri.file(value).toString() : value;
      await player.open(
        Media(
          dataSource.parts.isNotEmpty
              ? dataSource.parts.first.url
              : uri(dataSource.videoSource),
          start: seekTo,
          extras: {
            if (dataSource.audioSource case final audio? when audio.isNotEmpty)
              'audio': uri(audio),
            if (duration != null)
              'durationMs': duration.inMilliseconds.toString(),
            if (isLive) 'live': '1',
            if (dataSource case NetworkSource(videoCodec: final codec?))
              'videoCodec': codec,
          },
        ),
        play: false,
        parts: dataSource.parts,
        vod: !isLive && dataSource is NetworkSource ? dataSource : null,
      );
      return;
    }
    final Map<String, String> extras = {
      if (dataSource is FileSource)
        'cache': 'no'
      else if (isLive)
        ...liveBuffer
      else
        ...buffer,
      'video-rotate': ?rotate?.toString(),
    };

    // Per-open mpv options only. Media3 has its own HTTP data source.
    if (!isLive &&
        dataSource is NetworkSource &&
        VideoUtils.boundedAkamai(
          dataSource.videoSource,
          dataSource.audioSource,
        )) {
      extras['stream-lavf-o'] = 'request_size=4194304';
    }
    String video = dataSource is FileSource && dataSource.parts.isNotEmpty
        ? progressivePlaylist(dataSource.parts)
        : dataSource.videoSource;
    if (dataSource.audioSource case final audio? when (audio.isNotEmpty)) {
      if (onlyPlayAudio.value) {
        video = audio;
      } else {
        // dely_open need provide length
        video =
            ('edl://'
            '!no_chapters;'
            // '!delay_open,media_type=video;'
            '%${utf8.encode(video).length}%$video;'
            '!new_stream;!no_chapters;'
            // '!delay_open,media_type=audio;'
            '%${utf8.encode(audio).length}%$audio');
      }
      audioFilterExtras(volume, map: extras);
    }

    assert(!isLive || seekTo == null);
    await player.open(
      Media(
        video,
        start: seekTo,
        extras: extras.isEmpty ? null : extras,
      ),
      play: false,
    );
  }

  Future<void>? refreshPlayer() {
    if (dataSource is FileSource) {
      return null;
    }
    final resume = !PlatformUtils.isTV || tvMayPlayNow;
    if (_videoPlayerController case final TvMedia3 media) {
      return media.reload(play: resume);
    }
    if (_videoPlayerController case final NativePlayer ctr
        when (ctr.current.isNotEmpty)) {
      var media = ctr.current.last;
      if (!isLive) media = media.copyWith(start: ctr.state.position);
      return ctr.open(media, play: resume);
    }
    return null;
  }

  // 开始播放
  Future<void> _initializePlayer(bool Function() current) async {
    if (_instance == null) return;
    // 设置倍速
    if (_videoPlayerController != null) {
      final speed = isLive ? 1.0 : playbackSpeed;
      if (_videoPlayerController!.state.rate != speed) {
        await setPlaybackSpeed(speed);
      }
    }
    if (!current() || dataStatus.value == .error) return;
    _initVideoFit();

    // 自动播放
    if (_autoPlay) {
      await playIfExists();
    }
  }

  List<StreamSubscription>? _subscriptions;
  final Set<ValueChanged<Duration>> _positionListeners = {};
  final Set<ValueChanged<PlayerStatus>> _statusListeners = {};

  Timer? _wakeLockTimer;

  void _startWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = Timer(
      const Duration(milliseconds: 500),
      _stopWakeLock,
    );
  }

  void _stopWakeLockTimer() {
    _wakeLockTimer?.cancel();
    _wakeLockTimer = null;
  }

  void _stopWakeLock() {
    WakelockPlus.disable();
    if (!PlatformUtils.isTV) _updatePlaybackState(debugLabel: 'onVideoPaused');
  }

  void syncTvMediaState() {
    if (PlatformUtils.isTV && dataStatus.value == .loaded) {
      _updatePlaybackState();
    }
  }

  void _updatePlaybackState({Duration? position, String? debugLabel}) {
    if (_playerCount == 0 || _videoPlayerController == null) return;
    videoPlayerServiceHandler?.onUpdateState(
      playerStatus,
      isBuffering.value,
      isLive,
      position: position ?? _videoPlayerController!.state.position,
      speed: isLive ? 1 : playbackSpeed,
      debugLabel: debugLabel,
    );
    _updateIOSPip(position);
  }

  /// 播放事件监听
  void _startListeners(PlatformPlayer player) {
    assert(_subscriptions == null);
    final stream = player.stream;
    _subscriptions = [
      /// playing
      stream.playing.listen((bool playing) {
        if (_playerCount == 0 || !identical(player, _videoPlayerController)) {
          return;
        }
        if (playing && PlatformUtils.isTV && !tvMayPlayNow) {
          pause(temporary: true, isInterrupt: tvAudioFocus.interrupted);
          return;
        }
        if (playing) {
          playerStatus = .playing;
          _stopWakeLockTimer();
          _updatePlaybackState();
          WakelockPlus.enable();

          if (_isAutoEnterPip) {
            if (_isCurrVideoPage) {
              enterPip(autoEnter: true);
            } else {
              _disableAutoEnterPip();
            }
          }
        } else {
          playerStatus = .paused;
          if (PlatformUtils.isTV) {
            _updatePlaybackState(debugLabel: 'onVideoPaused');
          }
          _startWakeLockTimer();
          _disableAutoEnterPip();
          _updateIOSPip();
        }

        for (final element in _statusListeners) {
          element(playing ? .playing : .paused);
        }

        final seconds = videoPlayerController!.state.position.inSeconds;
        if (seconds != 0) {
          makeHeartBeat(seconds, type: .status);
        }
      }),

      ///completed
      stream.completed.listen((bool completed) {
        if (completed &&
            _playerCount > 0 &&
            identical(player, _videoPlayerController)) {
          // Live EOF can be a temporary loss of the current stream.
          if (_liveRecovery == null) _background.cancel();
          playerStatus = .completed;
          if (PlatformUtils.isTV) _updatePlaybackState();
          _startWakeLockTimer();

          for (final element in _statusListeners) {
            element(.completed);
          }

          if (_liveRecovery case final live?) {
            if (!live.interrupt()) tvLoadFailed('直播流已中断，请重新加载');
          } else {
            makeHeartBeat(-1, type: .completed);
          }
        }
      }),

      /// position
      stream.position.listen((Duration position) {
        if (_playerCount == 0 || !identical(player, _videoPlayerController)) {
          return;
        }
        if (!_processing && position > Duration.zero) _waitingForOffset = false;
        _liveRecovery?.session.progress(position);
        final posInSeconds = position.inSeconds;

        if (posInSeconds != this.position.value) {
          if (posInSeconds == 0 && playerStatus.isPlaying) {
            _updatePlaybackState(position: position);
          }

          this.position.value = posInSeconds;

          makeHeartBeat(posInSeconds);
        }

        for (final element in _positionListeners) {
          element(position);
        }
      }),
      stream.duration.listen((Duration duration) {
        updateDuration(duration);
        _updateIOSPip();
      }),
      stream.buffer.listen((Duration buffer) {
        buffered.value = buffer.inSeconds;
      }),
      stream.buffering.listen((bool buffering) {
        isBuffering.value = buffering;
        if (!playerStatus.isCompleted) {
          if (playerStatus.isPlaying || !PlatformUtils.isTV) {
            _stopWakeLockTimer();
          }
          _updatePlaybackState();
        }
      }),
      if (kDebugMode)
        stream.log.listen(((PlayerLog log) {
          if (log.level == 'error' || log.level == 'fatal') {
            Utils.reportError(
              '${log.level}: ${log.prefix}: ${log.text}\n${player.state.playlist}',
              null,
            );
          } else {
            debugPrint(log.toString());
          }
        })),
      stream.error.listen((String event) {
        if (player is TvMedia3) {
          if (player == _videoPlayerController && player.lastFailure == event) {
            if (!isLive &&
                visible &&
                _playerCount > 0 &&
                !_processing &&
                dataStatus.value == .loaded &&
                player.tryRecoverDecoder(
                  event,
                  play:
                      tvWantsPlayback &&
                      tvMayPlayNow &&
                      !tvAudioFocus.interrupted,
                )) {
              return;
            }
            if (isLive &&
                !event.contains('DECOD') &&
                !event.contains('FORMAT_UNSUPPORTED') &&
                _liveRecovery?.interrupt() == true) {
              return;
            }
            tvLoadFailed(tvPlaybackHint(event));
          }
          return;
        }
        if (PlatformUtils.isTV &&
            player == _videoPlayerController &&
            (event.startsWith('Failed to open https://') ||
                event.startsWith('Can not open external file https://') ||
                event.startsWith('tcp: ffurl_read returned '))) {
          if (_liveRecovery case final live?) {
            if (!live.interrupt()) tvLoadFailed(tvPlaybackHint('NETWORK'));
            return;
          }
          // A delayed reconnect from an old episode must never restart its
          // successor. A second failure exposes the normal retry action.
          if (_streamRetry?.isActive == true) return;
          if (_retriedStream) {
            tvLoadFailed(tvPlaybackHint('NETWORK'));
            return;
          }
          final source = dataSource;
          _streamRetry = Timer(const Duration(seconds: 3), () async {
            if (!identical(player, _videoPlayerController) ||
                !identical(dataSource, source) ||
                _playerCount == 0 ||
                dataStatus.value == .error ||
                !visible) {
              return;
            }
            if (!isLive && !isBuffering.value && player.state.playing) return;
            _retriedStream = true;
            try {
              await refreshPlayer();
            } catch (_) {
              if (identical(dataSource, source)) {
                tvLoadFailed(tvPlaybackHint('NETWORK'));
              }
            }
          });
          return;
        }
        if (dataSource is FileSource &&
            event.startsWith("Failed to open file")) {
          if (PlatformUtils.isTV && player == _videoPlayerController) {
            tvLoadFailed(tvPlaybackHint('FILE_NOT_FOUND'));
          }
          return;
        }
        if (isLive) {
          if (event.startsWith('tcp: ffurl_read returned ') ||
              event.startsWith("Failed to open https://") ||
              event.startsWith("Can not open external file https://")) {
            Timer(const Duration(milliseconds: 3000), refreshPlayer);
          }
          return;
        }
        if (event.startsWith("Failed to open https://") ||
            event.startsWith("Can not open external file https://") ||
            //tcp: ffurl_read returned 0xdfb9b0bb
            //tcp: ffurl_read returned 0xffffff99
            event.startsWith('tcp: ffurl_read returned ')) {
          EasyThrottle.throttle(
            'controllerStream.error.listen',
            const Duration(milliseconds: 10000),
            () => Timer(const Duration(milliseconds: 3000), () {
              // if (kDebugMode) {
              //   debugPrint("isBuffering.value: ${isBuffering.value}");
              // }
              // if (kDebugMode) {
              //   debugPrint("_buffered.value: ${_buffered.value}");
              // }
              if (isBuffering.value && buffered.value == 0) {
                SmartDialog.showToast(
                  '视频链接打开失败，重试中',
                  displayTime: const Duration(milliseconds: 500),
                );
                refreshPlayer();
              }
            }),
          );
        } else if (event.startsWith('Could not open codec')) {
          SmartDialog.showToast('无法加载解码器, $event，可能会切换至软解');
        } else if (!onlyPlayAudio.value) {
          if (event.startsWith("error running") ||
              event.startsWith("Failed to open .") ||
              event.startsWith("Cannot open") ||
              event.startsWith("Can not open")) {
            return;
          }
          if (!kDebugMode) {
            Utils.reportError(
              PlatformUtils.isTV
                  ? 'mpv: ${tvPlaybackHint(event)}'
                  : '$event\n${player.state.playlist}',
            );
          }
          // SmartDialog.showToast('视频加载错误, $event');
        }
      }),
    ];
  }

  /// 移除事件监听
  void _removeListeners() {
    _subscriptions?.forEach((e) => e.cancel());
    _subscriptions?.clear();
    _subscriptions = null;
  }

  /// 跳转至指定位置
  Future<void> seekTo(Duration position) async {
    final player = _videoPlayerController;
    if (_playerCount == 0 || player == null || isLive) return;
    final target = position.isNegative
        ? Duration.zero
        : durationInMilliseconds > 0 &&
              position.inMilliseconds > durationInMilliseconds
        ? Duration(milliseconds: durationInMilliseconds)
        : position;
    final request = ++_seekRequest;
    final previous = _heartDuration;
    _heartDuration = target.inSeconds;
    danmakuController?.clear();
    try {
      await player.seek(target);
      if (request != _seekRequest ||
          _playerCount == 0 ||
          !identical(player, _videoPlayerController)) {
        return;
      }
      _waitingForOffset = false;
      if (PlatformUtils.isTV) {
        _updatePlaybackState(position: target);
      } else {
        _updateIOSPip(target);
      }
    } catch (e) {
      if (request == _seekRequest) _heartDuration = previous;
      if (kDebugMode) debugPrint('seek failed: ${e.runtimeType}');
    }
  }

  // A press belongs only to the current source. Replacing the URL or setting
  // a permanent rate supersedes both the press and its eventual pointer-up.
  int _rateCommand = 0;
  double? _tvHeldRate;

  VoidCallback? holdTvRate(double speed) {
    if (_playerCount == 0 ||
        _processing ||
        isLive ||
        !playerStatus.isPlaying ||
        _videoPlayerController == null ||
        _tvHeldRate != null ||
        !speed.isFinite ||
        speed <= 0 ||
        speed == playbackSpeed) {
      return null;
    }
    _tvHeldRate = speed;
    final command = ++_rateCommand;
    _applyRate(speed, command, temporary: true);
    return () {
      if (command != _rateCommand) return;
      _tvHeldRate = null;
      _applyRate(_playbackSpeed.value, ++_rateCommand, temporary: true);
    };
  }

  /// 设置倍速
  Future<void> setPlaybackSpeed(double speed) {
    lastPlaybackSpeed = _playbackSpeed.value;
    _tvHeldRate = null;
    return _applyRate(speed, ++_rateCommand, temporary: false);
  }

  Future<void> _applyRate(
    double speed,
    int command, {
    required bool temporary,
  }) async {
    final target = _videoPlayerController;
    if (!speed.isFinite || speed <= 0) return;
    try {
      if (target != null && (target.state.rate != speed || temporary)) {
        await target.setRate(speed);
      }
    } catch (_) {
      if (!PlatformUtils.isTV) rethrow;
      if (command == _rateCommand && _playerCount > 0) {
        _tvHeldRate = null;
        SmartDialog.showToast('当前播放内核未能切换倍速');
      }
      return;
    }
    if (command != _rateCommand ||
        _playerCount == 0 ||
        !identical(target, _videoPlayerController)) {
      return;
    }
    if (!isLive && !temporary) _playbackSpeed.value = speed;
    _updatePlaybackState();
    if (danmakuController != null) {
      try {
        danmakuController?.updateOption(
          danmakuController!.option.copyWith(
            duration: DanmakuOptions.danmakuDuration / speed,
            staticDuration: DanmakuOptions.danmakuStaticDuration / speed,
          ),
        );
      } catch (_) {}
    }
  }

  /// 播放视频
  Future<void> play({bool repeat = false, bool hideControls = true}) async {
    if (_playerCount == 0) return;
    if (tvAudioFocus.interrupted) tvAudioFocus.cancel();
    if (PlatformUtils.isTV && _processing && dataStatus.value != .loaded) {
      // The outgoing backend may still be attached until the new URL opens.
      _autoPlay = true;
      _background.beginSource(autoplay: true);
      return;
    }
    final command = ++_playCommand;
    // 播放时自动隐藏控制条
    if (hideControls) controls = false;
    final target = _videoPlayerController;
    if (target == null || !_background.requestPlay()) return;
    // repeat为true，将从头播放
    if (repeat) {
      // Seeking away from ENDED may synchronously restore playWhenReady.
      // Record the play request first or the late-play guard pauses replay.
      await seekTo(Duration.zero);
      if (command != _playCommand ||
          !identical(target, _videoPlayerController) ||
          !_background.canPlayNow) {
        return;
      }
    }

    _liveRecovery?.session.requested = true;
    _requestingPlay = true;
    try {
      await target.play();
    } finally {
      if (command == _playCommand) _requestingPlay = false;
    }
    if (_playerCount == 0 ||
        command != _playCommand ||
        !identical(target, _videoPlayerController) ||
        dataStatus.value == .error) {
      return;
    }

    audioSessionHandler?.setActive(true);

    playerStatus = .playing;
  }

  /// 暂停播放
  Future<void> pause({
    bool notify = true,
    bool isInterrupt = false,
    bool temporary = false,
  }) async {
    _liveRecovery?.session.requested = false;
    if (!temporary) {
      _background.cancel();
      if (PlatformUtils.isTV) _autoPlay = false;
    }
    if (!isInterrupt) tvAudioFocus.cancel();
    final command = ++_playCommand;
    _requestingPlay = false;
    final target = _videoPlayerController;
    await target?.pause();
    if (_playerCount == 0 ||
        command != _playCommand ||
        !identical(target, _videoPlayerController)) {
      return;
    }
    playerStatus = .paused;

    // 主动暂停时让出音频焦点
    if (!isInterrupt) {
      audioSessionHandler?.setActive(false);
    }
  }

  bool tripling = false;

  /// 隐藏控制条
  void hideTaskControls() {
    _timer?.cancel();
    _timer = Timer(showControlDuration, () {
      if (!isSeeking.value && !tripling && hoverDx == null) {
        controls = false;
      }
      _timer = null;
    });
  }

  void onSeekStart(int seekFrom) {
    seekPosition.value = seekFrom;
    isSeeking.value = true;
  }

  void onSeekEnd() {
    hidePreviewIfNeeded();
    hasToasted = false;
    isSeeking.value = false;
    hideTaskControls();
  }

  final RxBool volumeIndicator = false.obs;
  Timer? volumeTimer;
  bool volumeInterceptEventStream = false;

  final double maxVolume = PlatformUtils.isDesktop ? Pref.maxVolume : 1.0;
  Future<void> setVolume(double volume, {bool showIndicator = true}) async {
    if (this.volume.value != volume) {
      this.volume.value = volume;
      try {
        if (PlatformUtils.isDesktop) {
          await setVolumeCapped(_videoPlayerController, volume);
        } else {
          FlutterVolumeController.updateShowSystemUI(false);
          await FlutterVolumeController.setVolume(volume);
        }
      } catch (err) {
        if (kDebugMode) debugPrint(err.toString());
      }
    }
    if (showIndicator) {
      volumeIndicator.value = true;
    }
    volumeInterceptEventStream = true;
    volumeTimer?.cancel();
    volumeTimer = Timer(const Duration(milliseconds: 200), () {
      volumeIndicator.value = false;
      volumeInterceptEventStream = false;
      if (PlatformUtils.isDesktop) {
        setting.put(SettingBoxKey.desktopVolume, volume.toPrecision(3));
      }
    });
  }

  /// Toggle Change the videofit accordingly
  void toggleVideoFit(VideoFitType value) {
    _prefFit = videoFit.value = value;
    if (!PlatformUtils.isTV || !tempPlayerConf) {
      video.put(VideoBoxKey.cacheVideoFit, value.index);
    }
  }

  /// 读取fit
  var _prefFit = VideoFitType.values[Pref.cacheVideoFit];
  void _initVideoFit() {
    if (_prefFit == .fill && _isVertical) {
      videoFit.value = .contain;
    } else {
      videoFit.value = _prefFit;
    }
  }

  /// 设置后台播放
  void setBackgroundPlay(bool val) {
    videoPlayerServiceHandler?.enableBackgroundPlay = val;
    if (!tempPlayerConf) {
      setting.put(SettingBoxKey.enableBackgroundPlay, val);
    }
  }

  set controls(bool visible) {
    showControls.value = visible;
    _timer?.cancel();
    if (visible) {
      hideTaskControls();
    }
  }

  Timer? longPressTimer;
  void cancelLongPressTimer() {
    longPressTimer?.cancel();
    longPressTimer = null;
  }

  /// 设置长按倍速状态 live模式下禁用
  Future<void> setLongPressStatus(bool val) async {
    if (isLive) {
      return;
    }
    if (controlsLock.value) {
      return;
    }
    if (longPressStatus.value == val) {
      return;
    }
    if (val) {
      if (playerStatus.isPlaying) {
        longPressStatus.value = val;
        HapticFeedback.lightImpact();
        await setPlaybackSpeed(
          enableAutoLongPressSpeed ? playbackSpeed * 2 : longPressSpeed,
        );
      }
    } else {
      // if (kDebugMode) debugPrint('$playbackSpeed');
      longPressStatus.value = val;
      await setPlaybackSpeed(lastPlaybackSpeed);
    }
  }

  bool get isCompleted =>
      videoPlayerController?.state.completed == true ||
      tvReachedEnd(
        live: isLive,
        duration: durationInMilliseconds,
        position: positionInMilliseconds,
      );

  // 双击播放、暂停
  Future<void> onDoubleTapCenter() async {
    final target = videoPlayerController;
    if (target == null) return;
    if (!isLive && isCompleted) {
      await play(repeat: true, hideControls: false);
    } else if (PlatformUtils.isTV ? tvWantsPlayback : target.state.playing) {
      await pause();
    } else {
      await play(hideControls: false);
    }
  }

  final RxBool mountSeekBackwardButton = false.obs;
  final RxBool mountSeekForwardButton = false.obs;

  void onDoubleTapSeekBackward() {
    mountSeekBackwardButton.value = true;
  }

  void onDoubleTapSeekForward() {
    mountSeekForwardButton.value = true;
  }

  void onForward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position + duration);
  }

  void onBackward(Duration duration) {
    onForwardBackward(videoPlayerController!.state.position - duration);
  }

  void multiBackwardStart([_]) {
    isSeeking.value = true;
    seekPosition.value = max(0, seekPosition.value - fastForBackwardInSeconds);
  }

  void multiBackwardEnd() {
    if (isSeeking.value) {
      isSeeking.value = false;
      onForwardBackward(Duration(seconds: seekPosition.value));
    } else {
      onBackward(fastForBackwardDuration);
    }
  }

  void onForwardBackward(Duration duration) {
    seekTo(
      duration.clamp(Duration.zero, videoPlayerController!.state.duration),
    ).whenComplete(play);
  }

  void doubleTapFuc(DoubleTapType type) {
    if (!enableQuickDouble) {
      onDoubleTapCenter();
      return;
    }
    switch (type) {
      case DoubleTapType.left:
        // 双击左边区域 👈
        onDoubleTapSeekBackward();
        break;
      case DoubleTapType.center:
        onDoubleTapCenter();
        break;
      case DoubleTapType.right:
        // 双击右边区域 👈
        onDoubleTapSeekForward();
        break;
    }
  }

  /// 关闭控制栏
  void onLockControl(bool val) {
    feedBack();
    controlsLock.value = val;
    if (!val && showControls.value) {
      showControls.refresh();
    }
    controls = !val;
  }

  void _setFullScreen(bool val) {
    isFullScreen.value = val;
    updateSubtitleStyle();
  }

  double screenRatio = 0.0;
  bool isManualFS = true;
  late final FullScreenMode mode = Pref.fullScreenMode;
  late final horizontalScreen = GlobalData().horizontalScreen;
  late final removeSafeArea = Pref.removeSafeArea;

  Future<void>? changeOrientation({
    required bool isVertical,
    DeviceOrientation? orientation,
  }) {
    if (orientation == null && (mode == .none || mode == .gravity)) {
      return null;
    }
    if (orientation == null &&
        (mode == .vertical ||
            (mode == .auto && isVertical) ||
            (mode == .ratio && (isVertical || screenRatio < kScreenRatio)))) {
      return portraitUpMode();
    } else {
      // https://github.com/flutter/flutter/issues/73651
      // https://github.com/flutter/flutter/issues/183708
      if (Platform.isAndroid) {
        if ((orientation ?? _orientation) == .landscapeRight) {
          return landscapeRightMode();
        } else {
          return landscapeLeftMode();
        }
      } else {
        if (orientation == .landscapeLeft) {
          return landscapeLeftMode();
        } else {
          return landscapeRightMode();
        }
      }
    }
  }

  // 全屏
  bool _fsProcessing = false;
  Future<void> triggerFullScreen({
    bool status = true,
    bool inAppFullScreen = false,
    DeviceOrientation? orientation,
    bool isManualFS = true,
  }) async {
    if (isDesktopPip) return;
    if (isFullScreen.value == status) return;

    if (_fsProcessing) return;
    _fsProcessing = true;
    this.isManualFS = isManualFS;
    try {
      if (status) {
        if (PlatformUtils.isMobile) {
          hideSystemBar();
          await changeOrientation(
            isVertical: isVertical,
            orientation: orientation,
          );
        } else {
          enterDesktopFullScreen(inAppFullScreen: inAppFullScreen);
        }
      } else {
        if (PlatformUtils.isMobile) {
          if (!removeSafeArea) {
            showSystemBar();
          }
          if (orientation == null && mode == .none) {
            return;
          }
          await resetScreenRotation();
        } else {
          exitDesktopFullScreen();
        }
      }
    } finally {
      _setFullScreen(status);
      _fsProcessing = false;
    }
  }

  void addPositionListener(ValueChanged<Duration> listener) {
    if (_playerCount == 0) return;
    _positionListeners.add(listener);
  }

  void removePositionListener(ValueChanged<Duration> listener) =>
      _positionListeners.remove(listener);

  void addStatusLister(ValueChanged<PlayerStatus> listener) {
    if (_playerCount == 0) return;
    _statusListeners.add(listener);
  }

  void removeStatusLister(ValueChanged<PlayerStatus> listener) =>
      _statusListeners.remove(listener);

  // 记录播放记录
  Future<void>? makeHeartBeat(
    int progress, {
    HeartBeatType type = .playing,
    bool isManual = false,
    int? aid,
    String? bvid,
    int? cid,
    int? epid,
    int? seasonId,
    int? pgcType,
    VideoType? videoType,
  }) {
    final explicit = isManual && cid != null;
    final part = cid ?? this.cid;
    if (isLive && !explicit ||
        PlatformUtils.isTV &&
            !isManual &&
            (_processing || dataStatus.value != .loaded) ||
        !enableHeart ||
        part == null ||
        part <= 0 ||
        progress == 0 ||
        progress < -1 ||
        type == .playing && !playerStatus.isPlaying) {
      return null;
    }
    final owner = _heartbeatOwner;
    bool allowed() =>
        owner.isLogin &&
        identical(owner, Accounts.heartbeat) &&
        !Pref.historyPause;
    if (!allowed()) return null;

    switch (type) {
      case .playing:
        if (progress - _heartDuration < 5) return null;
        _heartDuration = progress;
      case .status:
        if ((progress - _heartDuration).abs() < 2) return null;
        _heartDuration = progress;
      case .completed:
        if ((!explicit || part == this.cid) &&
            playerStatus.isCompleted &&
            durationInMilliseconds > 0 &&
            (durationInMilliseconds - positionInMilliseconds).abs() <= 1000) {
          progress = -1;
        }
    }

    // Capture the entire source now. The shared player can be on another
    // video by the time this request starts, including a different type.
    final movie = videoType ?? _videoType;
    final av = explicit ? aid : _aid;
    final bv = explicit ? bvid : _bvid;
    final ep = explicit ? epid : _epid;
    final season = explicit ? seasonId : _seasonId;
    final subtype = explicit ? pgcType : _pgcType;
    return _historyWrites.enqueue(
      uid: owner.mid,
      cid: part,
      bvid: bv,
      seconds: progress,
      allowed: allowed,
      report: () => VideoHttp.heartBeat(
        account: owner,
        aid: av,
        bvid: bv,
        cid: part,
        progress: progress,
        epid: movie == .ugc ? null : ep,
        seasonId: movie == .ugc ? null : season,
        subType: movie == .ugc ? null : subtype,
        videoType: movie,
      ),
    );
  }

  void setPlayRepeat(PlayRepeat type) {
    playRepeat = type;
    if (!tempPlayerConf) video.put(VideoBoxKey.playRepeat, type.index);
  }

  void putSubtitleSettings() {
    setting.putAllNE({
      SettingBoxKey.subtitleFontScale: subtitleFontScale,
      SettingBoxKey.subtitleFontScaleFS: subtitleFontScaleFS,
      SettingBoxKey.subtitlePaddingH: subtitlePaddingH,
      SettingBoxKey.subtitlePaddingB: subtitlePaddingB,
      SettingBoxKey.subtitleBgOpacity: subtitleBgOpacity,
      SettingBoxKey.subtitleStrokeWidth: subtitleStrokeWidth,
      SettingBoxKey.subtitleFontWeight: subtitleFontWeight,
    });
  }

  bool _isCloseAll = false;
  bool get isCloseAll => _isCloseAll;

  Future<void>? resetScreenRotation() {
    if (horizontalScreen) {
      return fullMode();
    } else {
      return portraitUpMode();
    }
  }

  void onCloseAll() {
    _isCloseAll = true;
    if (PlatformUtils.isDesktop) exitDesktopFullScreen();
    dispose();
    Get.until((route) => route.isFirst);
  }

  void dispose() {
    // 每次减1，最后销毁
    resetScreenRotation();
    cancelLongPressTimer();
    if (!_isCloseAll && _playerCount > 1) {
      _playerCount -= 1;
      _heartDuration = 0;
      return;
    }

    _playerCount = 0;
    ++_rateCommand;
    _tvHeldRate = null;
    _sourceChanges.close();
    tvAudioFocus.cancel();
    if (PlatformUtils.isTV) audioSessionHandler?.setActive(false);
    _liveRecovery = null;
    _background.cancel();
    if (_lifecycle != null) _activity.setMethodCallHandler(null);
    _lifecycle?.dispose();
    _lifecycle = null;
    _streamRetry?.cancel();
    volumeTimer?.cancel();
    _processing = false;
    if (removeSafeArea) {
      showSystemBar();
    }
    danmakuController = null;
    danmakuSegments?.dispose();
    danmakuSegments = null;
    if (PlatformUtils.isTV && tempPlayerConf) DanmakuOptions.reload();
    _stopOrientationListener();
    _disableAutoEnterPip();
    setPlayCallBack(null);
    dmState.clear();
    if (showSeekPreview) {
      _clearPreview();
    }
    if (Platform.isAndroid) {
      AndroidHelper$ToDart.onUserLeaveHint = null;
    } else if (Platform.isIOS) {
      IOSPipHelper.dispose();
    }
    _timer?.cancel();
    // _position.close();
    // _playerEventSubs?.cancel();
    // _sliderPosition.close();
    // _sliderTempPosition.close();
    // _isSliderMoving.close();
    // _duration.close();
    // _buffered.close();
    // _showControls.close();
    // _controlsLock.close();

    // playerStatus.close();
    // dataStatus.close();

    if (PlatformUtils.isDesktop && isAlwaysOnTop.value) {
      WindowController.instance.window?.isAlwaysOnTop = false;
    }

    _removeListeners();
    _positionListeners.clear();
    _statusListeners.clear();
    _stopWakeLockTimer();
    WakelockPlus.disable();
    if (kDebugMode) {
      debugPrint('dispose player');
    }
    final diagnostic = _exitSession;
    _exitSession = null;
    final release = _videoPlayerController?.dispose();
    if (diagnostic != null) {
      if (release == null) {
        unawaited(diagnostic.end());
      } else {
        unawaited(release.whenComplete(diagnostic.end));
      }
    }
    _videoPlayerController = null;
    _videoController = null;
    _instance = null;
    videoPlayerServiceHandler?.clear();
  }

  static void updatePlayCount() {
    if (_instance?._playerCount == 1) {
      _instance?.dispose();
    } else {
      _instance?._playerCount -= 1;
    }
  }

  void setContinuePlayInBackground() {
    continuePlayInBackground.toggle();
    if (!tempPlayerConf) {
      setting.put(
        SettingBoxKey.continuePlayInBackground,
        continuePlayInBackground.value,
      );
    }
  }

  late final Map<String, ui.Image?> previewCache = {};
  LoadingState<VideoShotData>? videoShot;
  double? hoverDx;
  late final RxBool showPreview = false.obs;
  late final showSeekPreview = Pref.showSeekPreview;
  late final previewIndex = RxnInt();

  void updatePreviewIndex(int seconds) {
    if (videoShot == null) {
      videoShot = LoadingState.loading();
      getVideoShot();
      return;
    }
    if (videoShot case Success(:final response)) {
      showPreview.value = true;
      final index = max(
        0,
        (response.index.where((item) => item <= seconds).length - 2),
      );
      if (previewIndex.value != index) {
        previewIndex.value = index;
      } else if (hoverDx != null) {
        previewIndex.refresh();
      }
    }
  }

  void hidePreviewIfNeeded() {
    if (showSeekPreview) {
      hidePreview();
    }
  }

  void hidePreview() {
    hoverDx = null;
    showPreview.value = false;
  }

  void _clearPreview() {
    hidePreview();
    previewIndex.value = null;
    videoShot = null;
    for (final i in previewCache.values) {
      i?.dispose();
    }
    previewCache.clear();
  }

  Future<void> getVideoShot() async {
    videoShot = await VideoHttp.videoshot(bvid: bvid, cid: cid!);
  }

  int _screenshotState = 0;
  Future<void> takeScreenshot() async {
    if (_screenshotState > 0) return;
    _screenshotState = 1;
    SmartDialog.showToast('截图中');
    final image = await videoPlayerController?.screenshot();
    if (image != null) {
      SmartDialog.showToast('点击弹窗或按 Enter 保存截图');
      await showDialog(
        context: Get.context!,
        requestFocus: true,
        builder: (context) {
          Future<void> save() async {
            if (_screenshotState > 1) return;
            _screenshotState = 2;
            final bytes = await image.toByteData(format: .png);
            if (bytes != null) {
              final time = DurationUtils.formatDuration(
                positionInMilliseconds / 1000,
              ).replaceAll(':', '-');
              ImageUtils.saveByteImg(
                bytes: bytes.buffer.asUint8List(),
                fileName: 'screenshot_${cid}_$time',
              );
            } else {
              SmartDialog.showToast('保存失败');
            }
            Get.back();
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent) {
                final key = event.logicalKey;
                if (key == .keyS || key == .enter || key == .numpadEnter) {
                  save();
                  return .handled;
                }
              }
              return .ignored;
            },
            child: GestureDetector(
              onTap: save,
              child: ScreenshotLayout(
                color: ColorScheme.of(context).onInverseSurface,
                child: RawImage(image: image),
              ),
            ),
          );
        },
      );
      image.dispose();
    } else {
      SmartDialog.showToast('截图失败');
    }
    _screenshotState = 0;
  }

  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (didPop) {
      if (playerStatus.isPlaying) {
        pause();
      }

      setPlayCallBack(null);

      if (Platform.isAndroid && _playerCount <= 1) {
        _disableAutoEnterPip();
        if (!setSystemBrightness) {
          ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
        }
      }

      return;
    }

    if (controlsLock.value) {
      onLockControl(false);
      return;
    }
    if (isDesktopPip) {
      exitDesktopPip();
      return;
    }
    if (isFullScreen.value) {
      triggerFullScreen(status: false);
      return;
    }
    Get.back();
  }
}

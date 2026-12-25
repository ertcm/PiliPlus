import 'dart:io';

import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart'
    show deviceTouchSlop;
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/models/common/bar_hide_type.dart';
import 'package:PiliPlus/models/common/dynamic/dynamic_badge_mode.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/common/follow_order_type.dart';
import 'package:PiliPlus/models/common/member/tab_type.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/msg/msg_unread_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models/common/super_chat_type.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/theme/theme_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/subtitle_pref_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/pages/setting/pages/fullscreen_sc.dart'
    show kFullScreenSCWidth;
import 'package:PiliPlus/plugin/pl_player/models/audio_output_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart' show FlexSchemeVariant;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Pref {
  static final Box _setting = GStorage.setting;
  static final Box _video = GStorage.video;
  static final Box _localCache = GStorage.localCache;

  static T _enumValue<T>(List<T> values, Object? index, T fallback) =>
      index is int && index >= 0 && index < values.length
      ? values[index]
      : fallback;

  static T _read<T>(String key, T fallback) {
    final value = _setting.get(key);
    return value is T ? value : fallback;
  }

  static int _boundedInt(String key, int fallback, int max, {int min = 0}) {
    final value = _setting.get(key);
    return value is int && value >= min && value <= max ? value : fallback;
  }

  static double _number(
    Box box,
    String key,
    double fallback,
    num min,
    num max,
  ) {
    final value = box.get(key);
    return value is num && value >= min && value <= max
        ? value.toDouble()
        : fallback;
  }

  static UserInfoData? get userInfoCache =>
      GStorage.userInfo.get('userInfoCache');

  static double get dynamicDetailRatioV2 =>
      _setting.get(SettingBoxKey.dynamicDetailRatioV2, defaultValue: 0.6);

  static Set<int> get blackMids =>
      _localCache.get(LocalCacheKey.blackMids, defaultValue: <int>{});

  static set blackMids(Set<int> blackMidsSet) =>
      _localCache.put(LocalCacheKey.blackMids, blackMidsSet);

  static RuleFilter get danmakuFilterRule => _localCache.get(
    LocalCacheKey.danmakuFilterRules,
    defaultValue: RuleFilter.empty(),
  );

  static void setBlackMid(int mid) => _localCache.put(
    LocalCacheKey.blackMids,
    GlobalData().blackMids..add(mid),
  );

  static void removeBlackMid(int mid) => _localCache.put(
    LocalCacheKey.blackMids,
    GlobalData().blackMids..remove(mid),
  );

  static MemberTabType get memberTab =>
      MemberTabType.values[_setting.get(
        SettingBoxKey.memberTab,
        defaultValue: 0,
      )];

  static int get _themeTypeInt => _boundedInt(
    SettingBoxKey.themeMode,
    ThemeType.system.index,
    ThemeType.values.length - 1,
  );

  static ThemeType get themeType => ThemeType.values[_themeTypeInt];

  static ThemeMode get themeMode => switch (_themeTypeInt) {
    0 => ThemeMode.light,
    1 => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static List<double> get springDescription => List<double>.from(
    _setting.get(SettingBoxKey.springDescription) ??
        // duration: 0.3, bounce: 0.0
        const [1.0, 438.64908449286037, 41.88790204786391],
  );
  //   [0.5, 100.0, 2.2 * math.sqrt(50)], // [mass, stiffness, damping]

  static const defaultSpeeds = <double>[
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
    3.0,
  ];

  static List<double> get speedList {
    final values = _video.get(VideoBoxKey.speedsList);
    if (values is List) {
      final speeds = <double>{
        for (final n in values)
          if (n is num && n >= .1 && n <= 8) n.toDouble(),
      };
      if (speeds.isNotEmpty) {
        if (PlatformUtils.isTV && speeds.add(1)) return speeds.toList()..sort();
        return speeds.toList();
      }
    }
    return defaultSpeeds.toList();
  }

  static List<Pair<SegmentType, SkipType>> get blockSettings {
    final list = _setting.get(SettingBoxKey.blockSettings);
    if (list is! List || list.length > SegmentType.values.length) {
      return SegmentType.values
          .map((i) => Pair(first: i, second: SkipType.skipOnce))
          .toList();
    }
    return SegmentType.values
        .map(
          (item) => Pair<SegmentType, SkipType>(
            first: item,
            second: item.index < list.length
                ? _enumValue(
                    SkipType.values,
                    list[item.index],
                    SkipType.skipOnce,
                  )
                : .skipOnce,
          ),
        )
        .toList();
  }

  static List<Color> get blockColor {
    final list = _setting.get(SettingBoxKey.blockColor);
    if (list is! List || list.length != SegmentType.values.length) {
      return SegmentType.values.map((i) => i.color).toList();
    }
    return SegmentType.values.map(
      (item) {
        final e = list[item.index];
        if (e is! String) return item.color;
        final color = e.isNotEmpty ? int.tryParse('FF$e', radix: 16) : null;
        return color != null ? Color(color) : item.color;
      },
    ).toList();
  }

  static bool get feedBackEnable =>
      _setting.get(SettingBoxKey.feedBackEnable, defaultValue: false);

  static int get picQuality =>
      _setting.get(SettingBoxKey.defaultPicQa, defaultValue: 10);

  static DynamicBadgeMode get dynamicBadgeType =>
      DynamicBadgeMode.values[_setting.get(
        SettingBoxKey.dynamicBadgeMode,
        defaultValue: DynamicBadgeMode.number.index,
      )];

  static DynamicBadgeMode get msgBadgeMode =>
      DynamicBadgeMode.values[_setting.get(
        SettingBoxKey.msgBadgeMode,
        defaultValue: DynamicBadgeMode.number.index,
      )];

  static Set<MsgUnReadType> get msgUnReadTypeV2 =>
      (_setting.get(SettingBoxKey.msgUnReadTypeV2) as List?)
          ?.map((index) => MsgUnReadType.values[index])
          .toSet() ??
      MsgUnReadType.values.toSet();

  static NavigationBarType get defaultHomePage =>
      NavigationBarType.values[defaultHomePageIndex];

  static int get defaultHomePageIndex => _setting.get(
    SettingBoxKey.defaultHomePage,
    defaultValue: NavigationBarType.home.index,
  );

  static int get previewQ =>
      _setting.get(SettingBoxKey.previewQuality, defaultValue: 100);

  static double get smallCardWidth =>
      _setting.get(SettingBoxKey.smallCardWidth, defaultValue: 240.0);

  static double get recommendCardWidth =>
      _setting.get(SettingBoxKey.recommendCardWidth, defaultValue: 240.0);

  static UpPanelPosition get upPanelPosition =>
      UpPanelPosition.values[_setting.get(
        SettingBoxKey.upPanelPosition,
        defaultValue: UpPanelPosition.leftFixed.index,
      )];

  static FullScreenMode get fullScreenMode {
    final index = _setting.get(SettingBoxKey.fullScreenMode);
    if (index == null) {
      final FullScreenMode mode = horizontalScreen && DeviceUtils.isTablet
          ? .none
          : .auto;
      _setting.put(SettingBoxKey.fullScreenMode, mode.index);
      return mode;
    }
    return _enumValue(FullScreenMode.values, index, FullScreenMode.auto);
  }

  static BtmProgressBehavior get btmProgressBehavior => _enumValue(
    BtmProgressBehavior.values,
    _setting.get(SettingBoxKey.btmProgressBehavior),
    BtmProgressBehavior.alwaysShow,
  );

  static SubtitlePrefType get subtitlePreferenceV2 => _enumValue(
    SubtitlePrefType.values,
    _setting.get(SettingBoxKey.subtitlePreferenceV2),
    SubtitlePrefType.off,
  );

  static bool get useRelativeSlide =>
      _read(SettingBoxKey.useRelativeSlide, false);

  static int get sliderDuration =>
      _setting.get(SettingBoxKey.sliderDuration, defaultValue: 90);

  static int get defaultVideoQa => _boundedInt(
    SettingBoxKey.defaultVideoQa,
    VideoQuality.super8k.code,
    VideoQuality.hdrVivid.code,
    min: 1,
  );

  static int get defaultVideoQaCellular => _boundedInt(
    SettingBoxKey.defaultVideoQaCellular,
    VideoQuality.high1080.code,
    VideoQuality.hdrVivid.code,
    min: 1,
  );

  static int get defaultAudioQa => _boundedInt(
    SettingBoxKey.defaultAudioQa,
    AudioQuality.hiRes.code,
    40000,
    min: 1,
  );

  static int get defaultAudioQaCellular => _boundedInt(
    SettingBoxKey.defaultAudioQaCellular,
    AudioQuality.k192.code,
    40000,
    min: 1,
  );

  static List<VideoDecodeFormatType>? _codecs(String key) {
    final values = _setting.get(key);
    if (values is! List) return null;
    final allowed = VideoDecodeFormatType.values.asNameMap();
    final codecs = <VideoDecodeFormatType>{
      for (final value in values) ?allowed[value],
    };
    return codecs.isEmpty ? null : codecs.toList();
  }

  static List<VideoDecodeFormatType> get preferCodecs =>
      _codecs(SettingBoxKey.preferCodecs) ?? const [.AVC, .AV1];

  static List<VideoDecodeFormatType> get preferCodecsCellular =>
      _codecs(SettingBoxKey.preferCodecsCellular) ?? preferCodecs;

  static String get hardwareDecoding =>
      _read(SettingBoxKey.hardwareDecoding, HwDecType.kHwdec);

  static String get videoSync =>
      _read(SettingBoxKey.videoSync, 'display-resample');

  static String get autosync =>
      _read(SettingBoxKey.autosync, Platform.isAndroid ? '30' : '0');

  static CDNService get defaultCDNService {
    if (_setting.get(SettingBoxKey.CDNService) case final String cdnName) {
      return CDNService.values.asNameMap()[cdnName] ?? CDNService.backupUrl;
    }
    return CDNService.backupUrl;
  }

  static String get banWordForRecommend =>
      _read(SettingBoxKey.banWordForRecommend, '');

  static String get banWordForReply =>
      _setting.get(SettingBoxKey.banWordForReply, defaultValue: '');

  static String get banWordForZone => _read(SettingBoxKey.banWordForZone, '');

  static bool get appRcmd => _read(SettingBoxKey.appRcmd, true);

  /// 首页推荐来源。新键优先，旧版本只存了 [appRcmd] 布尔值，按原语义映射。
  static RcmdSource get rcmdSource {
    final index = _setting.get(
      SettingBoxKey.rcmdSource,
      defaultValue: -1,
    );
    if (index is int && index >= 0 && index < RcmdSource.values.length) {
      return RcmdSource.values[index];
    }
    return appRcmd ? RcmdSource.app : RcmdSource.web;
  }

  static String get systemProxyHost => _read(SettingBoxKey.systemProxyHost, '');

  static String get systemProxyPort => _read(SettingBoxKey.systemProxyPort, '');

  static DynamicsTabType get defaultDynamicType =>
      DynamicsTabType.values[defaultDynamicTypeIndex];

  static int get defaultDynamicTypeIndex => _setting.get(
    SettingBoxKey.defaultDynamicType,
    defaultValue: DynamicsTabType.all.index,
  );

  static bool get showDynInteraction =>
      _setting.get(SettingBoxKey.showDynInteraction, defaultValue: true);

  static double get blockLimit {
    final value = _setting.get(SettingBoxKey.blockLimit);
    return value is num && value.isFinite && value >= 0 ? value.toDouble() : 0;
  }

  static double get refreshDisplacement => _setting.get(
    SettingBoxKey.refreshDisplacement,
    defaultValue: PlatformUtils.isMobile ? 20.0 : 40.0,
  );

  static String get blockUserID {
    String? blockUserID = _setting.get(SettingBoxKey.blockUserID);
    if (blockUserID == null || blockUserID.isEmpty) {
      blockUserID = Digest(
        List.generate(16, (_) => Utils.random.nextInt(256)),
      ).toString();
      _setting.put(SettingBoxKey.blockUserID, blockUserID);
    }
    return blockUserID;
  }

  static bool get blockToast => _read(SettingBoxKey.blockToast, true);

  static String get blockServer {
    final server = _read<String?>(
      SettingBoxKey.blockServer,
      null,
    )?.trim().replaceFirst(RegExp(r'/+$'), '');
    return server == null || server.isEmpty || server == 'https://www.bsbsb.top'
        ? HttpString.sponsorBlockBaseUrl
        : server;
  }

  static bool get blockTrack => _read(SettingBoxKey.blockTrack, !kDebugMode);

  static bool get checkDynamic =>
      _setting.get(SettingBoxKey.checkDynamic, defaultValue: true);

  static int get dynamicPeriod =>
      _setting.get(SettingBoxKey.dynamicPeriod, defaultValue: 5);

  static FlexSchemeVariant get schemeVariant => _enumValue(
    FlexSchemeVariant.values,
    _setting.get(SettingBoxKey.schemeVariant),
    FlexSchemeVariant.material3Legacy,
  );

  static double get danmakuFontScaleFS => _number(
    _setting,
    SettingBoxKey.danmakuFontScaleFS,
    PlatformUtils.isMobile ? 1.2 : 1.7,
    0.1,
    4,
  );

  static bool get danmakuMassiveMode =>
      _read(SettingBoxKey.danmakuMassiveMode, false);

  static bool get danmakuFixedV => _read(SettingBoxKey.danmakuFixedV, false);

  static bool get danmakuStatic2Scroll =>
      _read(SettingBoxKey.danmakuStatic2Scroll, false);

  static double get subtitleFontScale =>
      _number(_setting, SettingBoxKey.subtitleFontScale, 1.0, 0.1, 4);

  static double get subtitleFontScaleFS =>
      _number(_setting, SettingBoxKey.subtitleFontScaleFS, 1.5, 0.1, 4);

  static bool get showViewPoints => _read(SettingBoxKey.showViewPoints, true);

  static bool get showRelatedVideo =>
      _read(SettingBoxKey.showRelatedVideo, true);

  static bool get showVideoReply => _read(SettingBoxKey.showVideoReply, true);

  static bool get showBangumiReply =>
      _read(SettingBoxKey.showBangumiReply, true);

  static bool get alwaysExpandIntroPanel =>
      _setting.get(SettingBoxKey.alwaysExpandIntroPanel, defaultValue: false);

  static bool get expandIntroPanelH =>
      _setting.get(SettingBoxKey.expandIntroPanelH, defaultValue: false);

  static bool get horizontalSeasonPanel =>
      _read(SettingBoxKey.horizontalSeasonPanel, horizontalScreen);

  static bool get horizontalMemberPage => _setting.get(
    SettingBoxKey.horizontalMemberPage,
    defaultValue: horizontalScreen,
  );

  static int? get replyLengthLimit {
    int length = _setting.get(SettingBoxKey.replyLengthLimit, defaultValue: 6);
    if (length <= 0) {
      return null;
    }
    return length;
  }

  static int get defaultPicQa =>
      _setting.get(SettingBoxKey.defaultPicQa, defaultValue: 10);

  static double get danmakuLineHeight =>
      _number(_setting, SettingBoxKey.danmakuLineHeight, 1.6, 0.5, 4);

  static bool get showArgueMsg =>
      _setting.get(SettingBoxKey.showArgueMsg, defaultValue: true);

  static bool get reverseFromFirst =>
      _read(SettingBoxKey.reverseFromFirst, true);

  static int get subtitlePaddingH =>
      _boundedInt(SettingBoxKey.subtitlePaddingH, 24, 500);

  static int get subtitlePaddingB =>
      _boundedInt(SettingBoxKey.subtitlePaddingB, 24, 500);

  static double get subtitleBgOpacity =>
      _number(_setting, SettingBoxKey.subtitleBgOpacity, 0.67, 0, 1);

  static double get subtitleStrokeWidth =>
      _number(_setting, SettingBoxKey.subtitleStrokeWidth, 2.0, 0, 12);

  static int get subtitleFontWeight =>
      _boundedInt(SettingBoxKey.subtitleFontWeight, 5, 8);

  static bool get badCertificateCallback =>
      _read(SettingBoxKey.badCertificateCallback, false);

  static bool get continuePlayingPart =>
      _read(SettingBoxKey.continuePlayingPart, true);

  static bool get cdnSpeedTest => _read(SettingBoxKey.cdnSpeedTest, true);

  static bool get autoUpdate =>
      _setting.get(SettingBoxKey.autoUpdate, defaultValue: true);

  static bool get horizontalPreview =>
      _read(SettingBoxKey.horizontalPreview, false);

  static bool get openInBrowser =>
      _setting.get(SettingBoxKey.openInBrowser, defaultValue: false);

  static bool get savedRcmdTip => _read(SettingBoxKey.savedRcmdTip, true);

  static bool get showVipDanmaku => _read(SettingBoxKey.showVipDanmaku, true);

  static bool get mergeDanmaku => _read(SettingBoxKey.mergeDanmaku, false);

  static bool get showHotRcmd =>
      _setting.get(SettingBoxKey.showHotRcmd, defaultValue: false);

  static String get audioNormalization =>
      _read(SettingBoxKey.audioNormalization, '0');

  static String get fallbackNormalization =>
      _read(SettingBoxKey.fallbackNormalization, '0');

  static SuperResolutionType get superResolutionType {
    SuperResolutionType? superResolutionType;
    final index = _setting.get(SettingBoxKey.superResolutionType);
    if (index is int && index >= 0) {
      superResolutionType = SuperResolutionType.values.elementAtOrNull(index);
    }
    return superResolutionType ?? SuperResolutionType.disable;
  }

  static bool get preInitPlayer => _read(SettingBoxKey.preInitPlayer, false);

  static bool get mainTabBarView =>
      _setting.get(SettingBoxKey.mainTabBarView, defaultValue: false);

  static bool get searchSuggestion =>
      _read(SettingBoxKey.searchSuggestion, true);

  static bool get showDecorate =>
      _setting.get(SettingBoxKey.showDecorate, defaultValue: true);

  static bool get showMedal =>
      _setting.get(SettingBoxKey.showMedal, defaultValue: true);

  static bool get enableLivePhoto => _read(SettingBoxKey.enableLivePhoto, true);

  static bool get showSeekPreview => _read(SettingBoxKey.showSeekPreview, true);

  static bool get showDmChart =>
      _read(SettingBoxKey.showDmChart, PlatformUtils.isTV);

  static bool get enableCommAntifraud =>
      _read(SettingBoxKey.enableCommAntifraud, PlatformUtils.isTV);

  static bool get biliSendCommAntifraud =>
      Platform.isAndroid &&
      _setting.get(SettingBoxKey.biliSendCommAntifraud, defaultValue: false);

  static bool get enableCreateDynAntifraud =>
      _read(SettingBoxKey.enableCreateDynAntifraud, false);

  static bool get coinWithLike =>
      _setting.get(SettingBoxKey.coinWithLike, defaultValue: false);

  static bool get isPureBlackTheme =>
      _setting.get(SettingBoxKey.isPureBlackTheme, defaultValue: false);

  static bool get antiGoodsDyn => _read(SettingBoxKey.antiGoodsDyn, false);

  static bool get antiGoodsReply => _read(SettingBoxKey.antiGoodsReply, false);

  static bool get expandDynLivePanel =>
      _setting.get(SettingBoxKey.expandDynLivePanel, defaultValue: false);

  static bool get slideDismissReplyPage => _setting.get(
    SettingBoxKey.slideDismissReplyPage,
    defaultValue: Platform.isIOS,
  );

  static bool get showFSActionItem =>
      _read(SettingBoxKey.showFSActionItem, true);

  static bool get enableShrinkVideoSize =>
      _read(SettingBoxKey.enableShrinkVideoSize, true);

  static bool get showDynActionBar =>
      _setting.get(SettingBoxKey.showDynActionBar, defaultValue: true);

  static bool get darkVideoPage => _read(SettingBoxKey.darkVideoPage, false);

  static bool get enableSlideVolumeBrightness =>
      _read(SettingBoxKey.enableSlideVolumeBrightness, true);

  static bool get enableScrollVolume =>
      _read(SettingBoxKey.enableScrollVolume, true);

  static bool get enableSlideFS => _read(SettingBoxKey.enableSlideFS, true);

  static int get retryCount => _read(SettingBoxKey.retryCount, 2).clamp(0, 10);

  static int get retryDelay =>
      _read(SettingBoxKey.retryDelay, 500).clamp(0, 30000);

  static int get liveQuality => _boundedInt(
    SettingBoxKey.liveQuality,
    LiveQuality.origin.code,
    40000,
    min: 1,
  );

  static int get liveQualityCellular => _boundedInt(
    SettingBoxKey.liveQualityCellular,
    LiveQuality.superHD.code,
    40000,
    min: 1,
  );

  static FontWeight get appFontWeight {
    // TODO: remove next 2 version
    const appFontWeightV1 = 'appFontWeight';
    final valV1 = _setting.get(appFontWeightV1);
    if (valV1 != null) {
      _setting.delete(appFontWeightV1);
      if (valV1 is! int || valV1 < 0 || valV1 >= FontWeight.values.length) {
        return .normal;
      } else {
        _setting.put(SettingBoxKey.appFontWeightV2, valV1);
        return .values[valV1];
      }
    }

    return _enumValue(
      FontWeight.values,
      _setting.get(SettingBoxKey.appFontWeightV2),
      FontWeight.normal,
    );
  }

  static bool get enableDragSubtitle =>
      _read(SettingBoxKey.enableDragSubtitle, false);

  static int get fastForBackwardDuration =>
      _boundedInt(SettingBoxKey.fastForBackwardDuration, 10, 120, min: 1);

  static bool get recordSearchHistory =>
      _read(SettingBoxKey.recordSearchHistory, true);

  static String get webdavUri =>
      _setting.get(SettingBoxKey.webdavUri, defaultValue: '');

  static String get webdavUsername =>
      _setting.get(SettingBoxKey.webdavUsername, defaultValue: '');

  static String get webdavPassword =>
      _setting.get(SettingBoxKey.webdavPassword, defaultValue: '');

  static String get webdavDirectory =>
      _setting.get(SettingBoxKey.webdavDirectory, defaultValue: '/');

  static bool get showPgcTimeline =>
      _setting.get(SettingBoxKey.showPgcTimeline, defaultValue: true);

  static num get maxCacheSize {
    final size = _setting.get(SettingBoxKey.maxCacheSize);
    return size is num && size.isFinite && size >= 0 ? size : 1 << 30;
  }

  static bool get optTabletNav =>
      _setting.get(SettingBoxKey.optTabletNav, defaultValue: true);

  static bool get horizontalScreen {
    if (PlatformUtils.isTV) return true;
    bool? horizontalScreen = _setting.get(SettingBoxKey.horizontalScreen);
    if (horizontalScreen == null) {
      final isTablet = DeviceUtils.isTablet;
      _setting.put(SettingBoxKey.horizontalScreen, isTablet);
      return isTablet;
    }
    return horizontalScreen;
  }

  static String get banWordForDyn => _read(SettingBoxKey.banWordForDyn, '');

  static bool get enableLog => _read(SettingBoxKey.enableLog, true);

  static bool get disableAudioCDN =>
      _read(SettingBoxKey.disableAudioCDN, false);

  static int get minDurationForRcmd =>
      _boundedInt(SettingBoxKey.minDurationForRcmd, 0, 2147483647);

  static int get minPlayForRcmd =>
      _boundedInt(SettingBoxKey.minPlayForRcmd, 0, 2147483647);

  static int get minLikeRatioForRecommend =>
      _boundedInt(SettingBoxKey.minLikeRatioForRecommend, 0, 100);

  static bool get exemptFilterForFollowed =>
      _read(SettingBoxKey.exemptFilterForFollowed, true);

  static bool get applyFilterToRelatedVideos =>
      _read(SettingBoxKey.applyFilterToRelatedVideos, true);

  static bool get enableBackgroundPlay =>
      _read(SettingBoxKey.enableBackgroundPlay, true);

  static bool get disableLikeMsg =>
      _setting.get(SettingBoxKey.disableLikeMsg, defaultValue: false);

  static bool get enableWordRe =>
      _setting.get(SettingBoxKey.enableWordRe, defaultValue: false);

  static bool get autoExitFullscreen =>
      !PlatformUtils.isTV &&
      _setting.get(SettingBoxKey.enableAutoExit, defaultValue: true);

  static bool get autoPlayEnable =>
      PlatformUtils.isTV ||
      _setting.get(SettingBoxKey.autoPlayEnable, defaultValue: false);

  static bool get pipNoDanmaku => _read(SettingBoxKey.pipNoDanmaku, false);

  static bool get enableVerticalExpand =>
      _read(SettingBoxKey.enableVerticalExpand, false);

  static double get defaultTextScale =>
      _setting.get(SettingBoxKey.defaultTextScale, defaultValue: 1.0);

  static double get uiScale =>
      _number(_setting, SettingBoxKey.uiScale, 1.0, 0.25, 4);

  static bool get dynamicsWaterfallFlow => _setting.get(
    SettingBoxKey.dynamicsWaterfallFlow,
    defaultValue: horizontalScreen,
  );

  static bool get hideTopBar => _setting.get(
    SettingBoxKey.hideTopBar,
    defaultValue: PlatformUtils.isMobile,
  );

  static bool get hideBottomBar => _setting.get(
    SettingBoxKey.hideBottomBar,
    defaultValue: PlatformUtils.isMobile,
  );

  static BarHideType get barHideType =>
      BarHideType.values[_setting.get(
        SettingBoxKey.barHideType,
        defaultValue: BarHideType.sync.index,
      )];

  static bool get enableSearchWord =>
      _setting.get(SettingBoxKey.enableSearchWord, defaultValue: false);

  static bool get useSideBar =>
      _setting.get(SettingBoxKey.useSideBar, defaultValue: false);

  static bool get hideSideBarLabel =>
      _setting.get(SettingBoxKey.hideSideBarLabel, defaultValue: false);

  static bool get dynamicsShowAllFollowedUp => _setting.get(
    SettingBoxKey.dynamicsShowAllFollowedUp,
    defaultValue: false,
  );

  static bool get enableShowDanmaku =>
      _read(SettingBoxKey.enableShowDanmaku, true);

  static bool get enableShowLiveDanmaku =>
      _read(SettingBoxKey.enableShowLiveDanmaku, true);

  static bool get enableQuickFav =>
      _setting.get(SettingBoxKey.enableQuickFav, defaultValue: false);

  static bool get p1080 => _read(SettingBoxKey.p1080, true);

  static int get customColor {
    final color = _setting.get(SettingBoxKey.customColor);
    if (color is int &&
        color >= 0 &&
        color <= 0xffffffff &&
        (color < 19 || color >= 0xff000000)) {
      return color;
    }
    return PlatformUtils.isTV ? 17 : 0;
  }

  static bool get dynamicColor =>
      !Platform.isIOS && _read(SettingBoxKey.dynamicColor, !PlatformUtils.isTV);

  static bool get enableSystemProxy =>
      _read(SettingBoxKey.enableSystemProxy, false);

  static bool get enableHttp2 => _read(SettingBoxKey.enableHttp2, false);

  static ReplySortType get replySortType =>
      ReplySortType.values[_setting.get(
        SettingBoxKey.replySortType,
        defaultValue: ReplySortType.hot.index,
      )];

  static ReplySortType get reply2SortType =>
      ReplySortType.values[_setting.get(
        SettingBoxKey.reply2SortType,
        defaultValue: ReplySortType.time.index,
      )];

  static DynamicBadgeMode get dynamicBadgeMode =>
      DynamicBadgeMode.values[_setting.get(
        SettingBoxKey.dynamicBadgeMode,
        defaultValue: DynamicBadgeMode.number.index,
      )];

  static bool get enableMYBar =>
      _setting.get(SettingBoxKey.enableMYBar, defaultValue: true);

  static Transition get pageTransition =>
      Transition.values[_setting.get(
        SettingBoxKey.pageTransition,
        defaultValue: Transition.native.index,
      )];

  static bool get enableQuickDouble =>
      _read(SettingBoxKey.enableQuickDouble, true);

  static bool get fullScreenGestureReverse =>
      _read(SettingBoxKey.fullScreenGestureReverse, false);

  static bool get autoPiP => _read(SettingBoxKey.autoPiP, false);

  static bool get enableSponsorBlock =>
      _read(SettingBoxKey.enableSponsorBlock, PlatformUtils.isTV);

  static bool get enableHA => _read(SettingBoxKey.enableHA, true);

  static Set<int> get danmakuBlockType {
    final value = _setting.get(SettingBoxKey.danmakuBlockType);
    return value is Iterable ? value.whereType<int>().toSet() : <int>{};
  }

  static int get danmakuWeight =>
      _boundedInt(SettingBoxKey.danmakuWeight, 0, 11);

  static double get danmakuShowArea =>
      _number(_setting, SettingBoxKey.danmakuShowArea, 0.5, 0, 1);

  static double get danmakuOpacity =>
      _number(_setting, SettingBoxKey.danmakuOpacity, 1.0, 0, 1);

  static double get danmakuFontScale => _number(
    _setting,
    SettingBoxKey.danmakuFontScale,
    PlatformUtils.isMobile ? 1.0 : 1.4,
    0.1,
    4,
  );

  static double get danmakuDuration =>
      _number(_setting, SettingBoxKey.danmakuDuration, 7.0, 1, 120);

  static double get danmakuStaticDuration =>
      _number(_setting, SettingBoxKey.danmakuStaticDuration, 4.0, 1, 120);

  static double get danmakuStrokeWidth => _number(
    _setting,
    SettingBoxKey.danmakuStrokeWidth,
    PlatformUtils.isMobile ? 1.5 : 2.5,
    0,
    12,
  );

  static int get danmakuFontWeight => _boundedInt(
    SettingBoxKey.danmakuFontWeight,
    PlatformUtils.isMobile ? 5 : 6,
    8,
  );

  static bool get enableLongShowControl =>
      _read(SettingBoxKey.enableLongShowControl, false);

  static double get bufferSize =>
      _number(_setting, SettingBoxKey.bufferSize, 4.0, 0, 4096);

  static double get bufferSec => _number(
    _setting,
    SettingBoxKey.bufferSec,
    PlatformUtils.isTV ? 40.0 : 16.0,
    0,
    3600,
  );

  /// 直播流前向缓冲区大小（MB），0 表示跟随 [bufferSize] 的两倍
  static double get liveBufferSize =>
      _number(_setting, SettingBoxKey.liveBufferSize, 0.0, 0, 4096);

  /// 直播流缓冲时长上限（s），0 表示不限制
  static double get liveBufferSec =>
      _number(_setting, SettingBoxKey.liveBufferSec, 0.0, 0, 3600);

  static Map<String, String> initBuffer([double playbackSpeed = 1.0]) {
    final bufSec = Pref.bufferSec * playbackSpeed;
    final bufSiz = (Pref.bufferSize * 0x100000).toStringAsFixed(0);
    return {
      'cache': 'yes',
      'cache-secs': bufSec.toStringAsFixed(3),
      'demuxer-hysteresis-secs': (bufSec / 1.5).toStringAsFixed(3),
      'demuxer-max-bytes': bufSiz,
      'demuxer-max-back-bytes': bufSiz,
    };
  }

  static Map<String, String> initLiveBuffer() {
    final liveBufMb = liveBufferSize;
    final effectiveSizeMb = liveBufMb > 0 ? liveBufMb : bufferSize * 2;
    final buffer = {
      'cache': 'yes',
      'demuxer-max-bytes': (effectiveSizeMb * 0x100000).toStringAsFixed(0),
      'demuxer-max-back-bytes': '0',
    };
    final sec = Pref.liveBufferSec;
    if (sec > 0) {
      buffer['cache-secs'] = sec.toStringAsFixed(3);
      buffer['demuxer-hysteresis-secs'] = (sec / 1.5).toStringAsFixed(3);
    }
    return buffer;
  }

  static String get audioOutput =>
      _read(SettingBoxKey.audioOutput, AudioOutput.defaultValue);

  static bool get enableAi =>
      _setting.get(SettingBoxKey.enableAi, defaultValue: false);

  static bool get enableOnlineTotal =>
      _setting.get(SettingBoxKey.enableOnlineTotal, defaultValue: false);

  static bool get autoEnterFullScreen =>
      _read(SettingBoxKey.enableAutoEnter, false);

  static bool get enableAutoLongPressSpeed =>
      _read(SettingBoxKey.enableAutoLongPressSpeed, false);

  static double get playSpeedDefault =>
      _number(_video, VideoBoxKey.playSpeedDefault, 1.0, 0.1, 8);

  static double get longPressSpeedDefault =>
      _number(_video, VideoBoxKey.longPressSpeedDefault, 3.0, 0.1, 8);

  static bool get defaultShowComment =>
      _read(SettingBoxKey.defaultShowComment, false);

  static bool get enableTrending =>
      _setting.get(SettingBoxKey.enableHotKey, defaultValue: true);

  static bool get enableSearchRcmd =>
      _read(SettingBoxKey.enableSearchRcmd, true);

  static bool get enableSaveLastData =>
      _read(SettingBoxKey.enableSaveLastData, true);

  static double get defaultToastOp =>
      _setting.get(SettingBoxKey.defaultToastOp, defaultValue: 1.0);

  static PlayRepeat get playRepeat => _enumValue(
    PlayRepeat.values,
    _video.get(VideoBoxKey.playRepeat),
    PlayRepeat.pause,
  );

  static int get cacheVideoFit => _enumValue(
    VideoFitType.values,
    _video.get(VideoBoxKey.cacheVideoFit),
    VideoFitType.contain,
  ).index;

  static bool get continuePlayInBackground =>
      _read(SettingBoxKey.continuePlayInBackground, false);

  static bool get directExitOnBack =>
      _setting.get(SettingBoxKey.directExitOnBack, defaultValue: false);

  static bool get historyPause => historyPausedFor(Accounts.history.mid);
  static bool historyPausedFor(int mid) {
    final scoped = _localCache.get('${LocalCacheKey.historyPause}:$mid');
    // Preserve an older pause during migration until the first successful
    // status read. A login must never inherit a different UID's scoped value.
    return scoped is bool
        ? scoped
        : _localCache.get(LocalCacheKey.historyPause) == true;
  }

  static Future<void> cacheHistoryPause(int mid, bool paused) async {
    if (mid <= 0) return;
    await _localCache.put('${LocalCacheKey.historyPause}:$mid', paused);
    if (_localCache.containsKey(LocalCacheKey.historyPause)) {
      await _localCache.delete(LocalCacheKey.historyPause);
    }
  }

  static int? get quickFavId => _setting.get(SettingBoxKey.quickFavId);

  static bool get tempPlayerConf => _read(SettingBoxKey.tempPlayerConf, false);

  static Color? get reduceLuxColor {
    final int? color = _setting.get(SettingBoxKey.reduceLuxColor);
    if (color != null && color != 0xFFFFFFFF) {
      return Color(color);
    }
    return null;
  }

  static bool get showFsScreenshotBtn =>
      _read(SettingBoxKey.showFsScreenshotBtn, true);

  static bool get showFsLockBtn => _read(SettingBoxKey.showFsLockBtn, true);

  static bool get silentDownImg =>
      _setting.get(SettingBoxKey.silentDownImg, defaultValue: false);

  static String get buvid {
    String? value = _setting.get(SettingBoxKey.buvid);
    if (value != null) return value;

    value = _localCache.get(SettingBoxKey.buvid);
    if (value != null) {
      _setting.put(SettingBoxKey.buvid, value);
      _localCache.delete(SettingBoxKey.buvid);
    } else {
      value = LoginUtils.generateBuvid();
      GStorage.setting.put(SettingBoxKey.buvid, value);
    }

    return value;
  }

  static bool get showMemberShop =>
      _setting.get(SettingBoxKey.showMemberShop, defaultValue: false);

  static SuperChatType get superChatType => _enumValue(
    SuperChatType.values,
    _setting.get(SettingBoxKey.superChatType),
    SuperChatType.valid,
  );

  static double get fullScreenSCWidth => _setting.get(
    SettingBoxKey.fullScreenSCWidth,
    defaultValue: kFullScreenSCWidth,
  );

  static bool get enableFullScreenSC =>
      _setting.get(SettingBoxKey.enableFullScreenSC, defaultValue: true);

  static double get fullScreenSCOpacity =>
      _setting.get(SettingBoxKey.fullScreenSCOpacity, defaultValue: 1.0);

  static double get fullScreenSCScale =>
      _setting.get(SettingBoxKey.fullScreenSCScale, defaultValue: 1.0);

  static bool get minimizeOnExit =>
      _setting.get(SettingBoxKey.minimizeOnExit, defaultValue: true);

  static Size get windowSize {
    final List<double>? size = (_setting.get(SettingBoxKey.windowSize) as List?)
        ?.fromCast<double>();
    return size == null ? const Size(1180.0, 720.0) : Size(size[0], size[1]);
  }

  static List<double>? get windowPosition =>
      (_setting.get(SettingBoxKey.windowPosition) as List?)?.fromCast<double>();

  static bool get isWindowMaximized =>
      _read(SettingBoxKey.isWindowMaximized, false);

  static bool get keyboardControl => _read(SettingBoxKey.keyboardControl, true);

  static bool get pauseOnMinimize =>
      _setting.get(SettingBoxKey.pauseOnMinimize, defaultValue: false);

  static bool get showWindowTitleBar =>
      _read(SettingBoxKey.showWindowTitleBar, true);

  static double get desktopVolume =>
      _setting.get(SettingBoxKey.desktopVolume, defaultValue: 1.0);

  static SkipType get pgcSkipType => _enumValue(
    SkipType.values,
    _setting.get(SettingBoxKey.pgcSkipType),
    SkipType.skipOnce,
  );

  static PlayRepeat get audioPlayMode =>
      PlayRepeat.values[_setting.get(SettingBoxKey.audioPlayMode) ??
          PlayRepeat.listOrder.index];

  static bool get enablePlayAll =>
      _setting.get(SettingBoxKey.enablePlayAll, defaultValue: true);

  static bool get enableTapDm => _read(SettingBoxKey.enableTapDm, true);

  static bool get showTrayIcon =>
      _setting.get(SettingBoxKey.showTrayIcon, defaultValue: true);

  static bool get setSystemBrightness =>
      _read(SettingBoxKey.setSystemBrightness, false);

  static String? get downloadPath =>
      _read<String?>(SettingBoxKey.downloadPath, null);

  static String? get imageSavePath => _setting.get(SettingBoxKey.imageSavePath);

  static String? get liveCdnUrl =>
      _read<String?>(SettingBoxKey.liveCdnUrl, null);

  static bool get showBatteryLevel => _setting.get(
    SettingBoxKey.showBatteryLevel,
    defaultValue: PlatformUtils.isMobile,
  );

  static FollowOrderType get followOrderType => _enumValue(
    FollowOrderType.values,
    _setting.get(SettingBoxKey.followOrderType),
    FollowOrderType.def,
  );

  static bool get enableImgMenu =>
      _setting.get(SettingBoxKey.enableImgMenu, defaultValue: false);

  static bool get showDynDispute =>
      _setting.get(SettingBoxKey.showDynDispute, defaultValue: false);

  static double get touchSlopH => _setting.get(
    SettingBoxKey.touchSlopH,
    defaultValue: deviceTouchSlop + 6.0,
  );

  static bool get saveReply => _read(SettingBoxKey.saveReply, true);

  static bool get floatingNavBar =>
      _setting.get(SettingBoxKey.floatingNavBar, defaultValue: false);

  static bool get removeSafeArea => _read(SettingBoxKey.removeSafeArea, false);

  static int get angleDegrees =>
      _setting.get(SettingBoxKey.angleDegrees, defaultValue: 30);

  static double get playerVolume => // mobile
      _setting.get(SettingBoxKey.playerVolume, defaultValue: 100.0);

  static double get maxVolume => // desktop
      _setting.get(SettingBoxKey.maxVolume, defaultValue: 2.0);

  static List? get liveStream => _setting.get(SettingBoxKey.liveStream);

  static bool get enableDocProvider =>
      _setting.get(SettingBoxKey.enableDocProvider, defaultValue: false);

  static bool get enableEmoteTooltip =>
      _setting.get(SettingBoxKey.enableEmoteTooltip, defaultValue: false);

  static Set<MineTabType> get mineTabs =>
      (_setting.get(SettingBoxKey.mineTabs) as List?)
          ?.map<MineTabType>((index) => .values[index])
          .toSet() ??
      MineTabType.kDefault;

  static bool get blockAtOnlyReply =>
      _setting.get(SettingBoxKey.blockAtOnlyReply, defaultValue: false);

  static int? get blockReplyAtCount =>
      _setting.get(SettingBoxKey.blockReplyAtCount);

  static bool get filterIntro =>
      _setting.get(SettingBoxKey.filterIntro, defaultValue: false);

  static int get foldDepth =>
      _setting.get(SettingBoxKey.foldDepth, defaultValue: 0);

  static bool get showRefreshFAB =>
      _setting.get(SettingBoxKey.showRefreshFAB, defaultValue: true);

  static bool get cachePlayInfo => _read(SettingBoxKey.cachePlayInfo, true);

  static bool get autoWearMedal => _read(SettingBoxKey.autoWearMedal, false);
}

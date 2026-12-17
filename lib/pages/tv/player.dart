import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:PiliPlus/pages/tv/social.dart';

import 'dart:async';

import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/verification.dart';
import 'package:PiliPlus/pages/tv/media3.dart';
import 'package:PiliPlus/pages/tv/touch.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

import 'package:PiliPlus/pages/tv/saved_queue.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';

import 'package:PiliPlus/pages/tv/reviews.dart';

import 'dart:math' as math;

import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/video_actions.dart';
import 'package:PiliPlus/pages/tv/video_details.dart';

import 'package:PiliPlus/pages/tv/live_chat.dart';
import 'package:PiliPlus/models/common/super_chat_type.dart';

import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models_new/video/video_shot/data.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/playback_corners.dart';
import 'package:PiliPlus/pages/tv/buffering.dart';
import 'package:PiliPlus/pages/tv/danmaku_panel.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/pages/tv/series.dart';
import 'package:PiliPlus/pages/tv/episode_panel.dart';
import 'package:PiliPlus/pages/tv/timeline.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/offline.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';

import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/local/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/segments.dart';
import 'package:PiliPlus/pages/tv/segment_logic.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

part 'player_actions.dart';
part 'player_remote.dart';
part 'player_header.dart';
part 'player_danmaku.dart';
part 'player_info.dart';
part 'player_media.dart';
part 'seek_preview.dart';
part 'player_queue.dart';

class TvPlayer extends StatefulWidget {
  const TvPlayer({
    super.key,
    required this.player,
    required this.child,
    this.video,
    this.intro,
    this.live,
    this.onReverse,
  });
  final void Function({required bool isSeason, int? sectionIndex})? onReverse;
  final PlPlayerController player;
  final VideoDetailController? video;
  final CommonIntroController? intro;
  final LiveRoomController? live;
  final Widget child;
  @override
  State<TvPlayer> createState() => TvPlayerState();
}

typedef _Action = ({String title, IconData icon, VoidCallback run});

class TvPlayerState extends State<TvPlayer> {
  PlPlayerController get player => widget.player;
  VideoDetailController? get video => widget.video;
  CommonIntroController? get intro => widget.intro;
  LiveRoomController? get live => widget.live;
  bool get streaming => live != null;
  bool get playing => player.playerStatus.isPlaying;
  bool get failed =>
      player.dataStatus.value == .error || video?.autoPlay == false;
  Timer? hideTimer, seekTimer, sleepTimer, previewTimer;
  int? previewSecond;
  (String, int)? previewSource;
  Future<VideoShotData?>? previewData;
  bool previewEnabled = Pref.showSeekPreview;
  DateTime? sleepUntil;
  bool finishEpisode = false;
  int? pendingSeconds;
  int? selected;
  bool visible = true, authorFocus = false;
  bool showOnline = tvPref('tv.online', true);
  bool showClock = tvPref('tv.clock', true);
  final liveFollow = <int, bool>{}.obs;
  final _checkedAuthors = <int>{};
  Future<void> _readLiveRelation(int id) async {
    if (!mounted ||
        !streaming ||
        !Accounts.main.isLogin ||
        id == Accounts.main.mid ||
        !_checkedAuthors.add(id)) {
      return;
    }
    final owner = Accounts.main;
    try {
      final result = await UserHttp.userRelation(id);
      if (!mounted ||
          !result.isSuccess ||
          owner != Accounts.main ||
          live?.ruid != id ||
          liveFollow.containsKey(id)) {
        return;
      }
      liveFollow[id] = const {1, 2, 6}.contains(result.data.attribute);
    } catch (_) {
      // Recheck the relation on confirmation even when the preview is unavailable.
    }
  }

  bool get _countEnabled =>
      showOnline && (streaming || video?.isFileSource == false);
  BtmProgressBehavior bottomProgress = Pref.btmProgressBehavior;
  bool get pinned => bottomProgress.visibleOnTv;
  bool panelOpen = false;
  bool switching = false, pgcReversed = tvPref('tv.pgcReverse', false);
  DateTime? backTime;
  int _seekOrigin = 0, _seekDir = 0, _stepFactor = 0;
  final _held = Stopwatch();
  bool quiet = false;
  TvPlaylist? queue;
  final String? savedQueue = TvPrivacy.active ? null : tvQueueKey;
  bool _completionPending = false;
  bool _leaving = false, _surfaceClosed = false;
  Timer? _completionTimer;
  bool handleCompletion() {
    if (_leaving) return true;
    if (streaming || !mounted || !player.visible) return false;
    if (!finishEpisode && !_hasStory && !_playlistAdvances) return false;
    if (_completionPending || switching) return true;
    final id = (video!.bvid, video!.cid.value);
    _completionPending = true;
    // The player may reach the end while an action sheet has focus.
    void proceed() {
      if (!mounted) return;
      if (id != (video!.bvid, video!.cid.value) ||
          player.videoPlayerController == null ||
          (!player.playerStatus.isCompleted && !player.isCompleted)) {
        _completionPending = false;
        return;
      }
      if (panelOpen || ModalRoute.isCurrentOf(context) != true) {
        _completionTimer = Timer(const Duration(milliseconds: 280), proceed);
        return;
      }
      _completionPending = false;
      if (finishEpisode) {
        finishEpisode = false;
        _leavePlayer();
        return;
      }
      if (_hasStory) {
        _story(auto: true);
      } else if (_playlistAdvances) {
        _moveInQueue(true);
      }
    }

    _completionTimer = Timer(Duration.zero, proceed);
    return true;
  }

  final drafts = <(String, int), List<SegmentDraft>>{};
  bool get hasBlocks =>
      !streaming &&
      (player.enableSponsorBlock || !video!.isUgc && player.enablePgcSkip);

  @override
  void initState() {
    super.initState();
    queue = video?.args['tvPlaylist'] as TvPlaylist?;
    // A deliberate Play all starts a sequential session without changing the default.
    if (queue != null) player.playRepeat = PlayRepeat.listOrder;
    player.addStatusLister(_status);
    _autoHide();
  }

  @override
  void dispose() {
    if (queue != null &&
        video != null &&
        !TvPrivacy.active &&
        savedQueue == tvQueueKey) {
      final current = queue!.indexOf(video!.bvid), cid = video!.cid.value;
      if (current >= 0 && cid > 0) {
        GStorage.setting.put(
          savedQueue!,
          TvQueueSnapshot(
            queue!,
            current,
            cid,
            math.max(0, player.positionInMilliseconds),
          ).record,
        );
      }
    }
    player.removeStatusLister(_status);
    sleepTimer?.cancel();
    hideTimer?.cancel();
    seekTimer?.cancel();
    previewTimer?.cancel();
    _completionTimer?.cancel();
    super.dispose();
  }

  void _status(PlayerStatus status) {
    if (!mounted || panelOpen || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    if (quiet && !status.isCompleted) {
      quiet = false;
      return;
    }
    if (status.isCompleted ||
        !status.isPlaying && player.dataStatus.value == .loaded) {
      _show();
    } else if (status.isPlaying) {
      if (visible) setState(() {});
      _autoHide();
    }
  }

  void _autoHide() {
    hideTimer?.cancel();
    hideTimer = Timer(Duration(seconds: tvPref('tv.timeout', 4)), () {
      if (mounted && playing && !panelOpen) _hide();
    });
  }

  void _show({int? control}) {
    setState(() {
      visible = true;
      authorFocus = false;
      selected = control;
    });
    _autoHide();
  }

  void _hide() {
    setState(() {
      visible = false;
      authorFocus = false;
      previewSecond = null;
      selected = null;
    });
    hideTimer?.cancel();
  }

  void _play() {
    if (failed) {
      _retry();
    } else if (player.videoPlayerController != null) {
      quiet = !tvPref('tv.toggleOsd', true);
      player.onDoubleTapCenter();
    }
    if (tvPref('tv.toggleOsd', true) || failed) {
      _show();
    } else {
      _hide();
    }
  }

  Future<void> _retry() async {
    if (!streaming && TvVerification.current?.playback == true) {
      if (!await TvVerification.verify(context) || !mounted) return;
    }
    if (streaming) {
      live!.queryLiveUrl();
    } else {
      video!
        ..autoPlay = true
        ..queryVideoUrl(fromReset: true);
    }
  }

  void _clearSeekPreview() {
    if (mounted && previewSecond != null) setState(() => previewSecond = null);
  }

  void _seek(int direction, {bool repeat = false, bool remote = false}) {
    if (streaming ||
        player.videoPlayerController == null ||
        player.duration.value <= 0) {
      return;
    }
    final source = (video!.bvid, video!.cid.value);
    final pos =
        (previewSource == source ? pendingSeconds : null) ??
        player.positionInMilliseconds ~/ 1000;
    final fast = repeat && direction == _seekDir && previewSource == source;
    final mode = tvPref('tv.holdMode', 3);
    _stepFactor = 0;
    if (!fast) {
      _seekDir = direction;
      _held
        ..stop()
        ..reset();
    }
    if (fast && (mode == 2 || mode == 3)) {
      if (!_held.isRunning) {
        _seekOrigin = pos;
        _held.start();
      }
      final elapsed = _held.elapsedMilliseconds;
      final int offset;
      if (mode == 3) {
        final result = tvAcceleratedSeek(
          player.duration.value,
          elapsed,
          Pref.fastForBackwardDuration * (1 << tvPref('tv.scrub', 0)),
        );
        _stepFactor = result.factor * (1 << tvPref('tv.scrub', 0));
        offset = result.distance;
      } else {
        offset = tvRelativeStep(
          player.duration.value,
          elapsed,
          tvPref('tv.traverse', 30),
        );
      }
      pendingSeconds = (_seekOrigin + direction * offset).clamp(
        0,
        player.duration.value,
      );
    } else {
      final step = !fast
          ? Pref.fastForBackwardDuration
          : mode == 1
          ? tvPref('tv.holdStep', 15)
          : (1 << tvPref('tv.scrub', 0)) * Pref.fastForBackwardDuration;
      pendingSeconds = (pos + direction * step).clamp(0, player.duration.value);
    }
    _startSeekPreview(source, pendingSeconds!);
    _show();
    if (!remote) _releaseSeek();
  }

  void _releaseSeek() {
    _held.stop();
    seekTimer?.cancel();
    final source = previewSource;
    if (!mounted || pendingSeconds == null || source == null) return;
    seekTimer = Timer(const Duration(milliseconds: 115), () {
      final target = pendingSeconds;
      if (!mounted || target == null) return;
      if (video != null &&
          source == (video!.bvid, video!.cid.value) &&
          player.videoPlayerController != null) {
        player.seekTo(Duration(seconds: target));
      }
      setState(() => pendingSeconds = null);
    });
  }

  void _switchEpisode(bool next) {
    if (intro == null) return;
    if (queue != null) {
      _moveInQueue(next);
      return;
    }
    final ok = next ? intro!.nextPlay() : intro!.prevPlay();
    if (!ok) SmartDialog.showToast(next ? '已是最后一集' : '已是第一集');
    _show();
  }

  void _danmaku() {
    final enabled = player.enableShowDanmakuAdaptive;
    enabled.value = !enabled.value;
    if (tvPref('tv.global', false)) {
      GStorage.setting.put(
        streaming
            ? SettingBoxKey.enableShowLiveDanmaku
            : SettingBoxKey.enableShowDanmaku,
        enabled.value,
      );
    }
    SmartDialog.showToast(enabled.value ? '弹幕已开启' : '弹幕已关闭');
    _show(control: selected);
  }

  Map<int, _Action> get _buttons => {
    0: (
      title: playing ? '暂停' : '播放',
      icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      run: _play,
    ),
    if (!streaming)
      1: (
        title: queue == null ? '选集' : '播放列表',
        icon: Icons.playlist_play_rounded,
        run: _episodes,
      ),
    2: (
      title: player.enableShowDanmakuAdaptive.value ? '弹幕 开' : '弹幕 关',
      icon: Icons.subtitles_outlined,
      run: _danmaku,
    ),
    3: (
      title:
          video?.currentVideoQa.value?.shortDesc ??
          live?.currentQn.value?.desc ??
          '画质',
      icon: Icons.hd_outlined,
      run: _quality,
    ),
    if (!streaming)
      4: (title: '${player.playbackSpeed} ×', icon: Icons.speed, run: _speed),
    if (!streaming)
      5: (title: '评论', icon: Icons.chat_bubble_outline_rounded, run: _comments),
    if (hasBlocks)
      6: (title: '空降助手', icon: Icons.shield_outlined, run: _segments),
    if (streaming)
      7: (title: '发弹幕', icon: Icons.send_rounded, run: _sendDanmaku)
    else if ((video!.isUgc ||
            intro is PgcIntroController &&
                (intro as PgcIntroController).isPgc) &&
        !video!.isFileSource)
      8: (title: '互动', icon: Icons.thumb_up_outlined, run: _interact),
    if (streaming)
      9: (
        title: '醒目留言',
        icon: Icons.chat_bubble_outline_rounded,
        run: _superChats,
      ),
    10: (title: '更多设置', icon: Icons.more_horiz, run: _menu),
    if (!streaming && video!.isUgc && !video!.isFileSource)
      11: (title: '详情', icon: Icons.info_outline_rounded, run: _videoDetails),
  };

  void _leavePlayer() {
    if (_leaving || ModalRoute.isCurrentOf(context) != true) return;
    // Hybrid-composed video does not inherit the Flutter route's opacity.
    // Fade it under a black layer before the surrounding page fades away.
    if (player.videoPlayerController is TvMedia3) {
      setState(() => _leaving = true);
    } else {
      Navigator.pop(context);
    }
  }

  void _closeSurface() {
    if (!mounted || _surfaceClosed) return;
    if (ModalRoute.isCurrentOf(context) != true) {
      setState(() => _leaving = false);
      return;
    }
    setState(() => _surfaceClosed = true);
    Navigator.pop(context);
  }

  void _key(TvKey key) {
    if (panelOpen || _leaving) return;
    final current = selected;
    if (authorFocus) {
      switch (key) {
        case TvKey.ok:
          if (_canFollow) _quickFollow();
          return;
        case TvKey.up || TvKey.menu:
          _menu();
          return;
        case TvKey.left:
          _member();
          return;
        case TvKey.down || TvKey.right:
          _show();
          return;
        default:
          break;
      }
    }
    if (current == null &&
        _shortcut(switch (key) {
          TvKey.up => 0,
          TvKey.down => 1,
          TvKey.menu => 3,
          TvKey.previous => 4,
          TvKey.next => 5,
          _ => -1,
        })) {
      return;
    }
    if (key == TvKey.back) {
      if (current != null || visible && playing) {
        _hide();
      } else {
        final now = DateTime.now();
        if (tvPref('tv.doubleBack', false) &&
            (backTime == null || now.difference(backTime!).inSeconds >= 2)) {
          backTime = now;
          SmartDialog.showToast('再按一次返回键退出播放');
          return;
        }
        _leavePlayer();
      }
      return;
    }
    switch (key) {
      case TvKey.menu:
        _menu();
      case TvKey.ok:
        if (current != null) {
          _controls[current].run();
        } else if (video?.onSkipSegment() != true) {
          _play();
        }
      case TvKey.left || TvKey.right:
        final dx = key == TvKey.left ? -1 : 1;
        if (current == null && !streaming) {
          _seek(dx, remote: true);
        } else {
          _show(control: ((current ?? 0) + dx).clamp(0, _controls.length - 1));
        }
      case TvKey.up:
        if (current != null) {
          _show();
        } else if (visible && _canFollow) {
          setState(() => authorFocus = true);
          _autoHide();
        } else {
          _menu();
        }
      case TvKey.down:
        _show(control: current ?? _downTarget);
      case TvKey.toggle:
        _play();
      case TvKey.play:
        if (!playing) _play();
      case TvKey.pause:
        if (playing) _play();
      case TvKey.next:
        _switchEpisode(true);
      case TvKey.previous:
        _switchEpisode(false);
      case TvKey.back:
        break;
    }
  }

  Future<int?> _panel(
    String title,
    List<String> options, {
    int initial = 0,
  }) async {
    if (!mounted || panelOpen) return null;
    _hide();
    panelOpen = true;
    try {
      return await chooseTv(context, title, options, initial: initial);
    } finally {
      panelOpen = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _superResolution() async {
    final i = await _panel('超分辨率', [
      for (final mode in SuperResolutionType.values) mode.label,
    ], initial: player.superResolutionType.value.index);
    if (!mounted || i == null || player.videoPlayerController == null) return;
    final mode = SuperResolutionType.values[i];
    if (mode != SuperResolutionType.disable && !Pref.enableHA) {
      SmartDialog.showToast('超分辨率需要在「音视频设置」中启用硬解');
      return;
    }
    try {
      await player.setShader(mode);
    } catch (_) {
      if (mounted) SmartDialog.showToast('当前设备无法应用超分辨率');
    }
  }

  Future<void> _speed() async {
    final speeds = Pref.speedList;
    final i = await _panel('倍速', [
      for (final speed in speeds) '$speed ×',
      '自定义倍速',
    ], initial: speeds.indexOf(player.playbackSpeed));
    if (mounted && i != null) {
      if (i == speeds.length) {
        await editTvSpeeds(context);
        if (mounted) {
          player.speedList = Pref.speedList;
          await _speed();
        }
        return;
      }
      await player.setPlaybackSpeed(speeds[i]);
      if (tvPref('tv.global', false)) {
        await GStorage.video.put(VideoBoxKey.playSpeedDefault, speeds[i]);
      }
      if (mounted) _show();
    }
  }

  Future<void> _quality() async {
    if (live case final room?) {
      final values = room.acceptQnList;
      if (values.isEmpty) {
        SmartDialog.showToast('暂无可选画质');
        return;
      }
      final i = await _panel('选择画质', [
        for (final q in values) q.desc,
      ], initial: values.indexWhere((q) => q == room.currentQn.value));
      if (i != null && mounted) {
        room.changeQn(values[i]);
        if (tvPref('tv.global', false)) {
          await GStorage.setting.putAll({
            SettingBoxKey.liveQuality: values[i].code,
            SettingBoxKey.liveQualityCellular: values[i].code,
          });
        }
      }
      return;
    }
    final ctr = video!;
    if (ctr.currentVideoQa.value == null || ctr.isFileSource) return;
    final codes = ctr.data.dash?.video?.availableVideoQualities.toList() ?? [];
    if (codes.isEmpty) {
      SmartDialog.showToast('当前视频仅提供一种画质');
      return;
    }
    codes.sort((a, b) => b.compareTo(a));
    final i = await _panel('选择画质', [
      for (final code in codes)
        VideoQuality.fromFormat(code, ctr.data.supportFormats).desc,
    ], initial: codes.indexOf(ctr.currentVideoQa.value!.code));
    if (!mounted || i == null || codes[i] == ctr.currentVideoQa.value?.code) {
      return;
    }
    ctr.args['tvManualQuality'] = true;
    if (tvPref('tv.global', false)) {
      await GStorage.setting.putAll({
        SettingBoxKey.defaultVideoQa: codes[i],
        SettingBoxKey.defaultVideoQaCellular: codes[i],
      });
    }
    if (!mounted || video != ctr) return;
    player.cacheVideoQa = codes[i];
    ctr
      ..currentVideoQa.value = VideoQuality.fromCode(codes[i])
      ..updatePlayer();
    _show();
  }

  Future<void> _episodes() async {
    final ctr = intro!;
    if (ctr is LocalIntroController) {
      final selected = await _panel(
        '离线选集 · ${ctr.list.length} 个',
        [for (final item in ctr.list) item.showTitle],
        initial: ctr.index.value,
      );
      if (mounted && selected != null && selected != ctr.index.value) {
        ctr.playIndex(selected);
        _show();
      }
      return;
    }
    await _episodeBrowser();
  }

  Future<void> _subtitles() async {
    final ctr = video!;
    if (ctr.subtitles.isEmpty) {
      SmartDialog.showToast('当前视频未提供字幕');
      return;
    }
    final i = await _panel('字幕', [
      '关闭字幕',
      for (final sub in ctr.subtitles) sub.lanDoc ?? sub.lan,
    ], initial: ctr.vttSubtitlesIndex.value);
    if (i == null || !mounted || video != ctr || i > ctr.subtitles.length) {
      return;
    }
    await ctr.setSubtitle(i);
    if (tvPref('tv.global', false)) {
      await GStorage.setting.putAll({
        SettingBoxKey.subtitlePreferenceV2: i == 0 ? 0 : 1,
        if (i > 0)
          'tv.subtitleLanguage': ctr.subtitles[i - 1].lan.toLowerCase(),
      });
    }
  }

  Future<void> _videoDetails() async {
    final source = video;
    if (panelOpen || source == null || !source.isUgc || source.isFileSource) {
      return;
    }
    final detail = intro?.videoDetail.value;
    _hide();
    panelOpen = true;
    try {
      await openTvVideoDetails(
        context,
        TvItem(
          _title,
          bvid: source.bvid,
          aid: source.aid,
          cid: source.cid.value,
          by: detail?.owner?.name,
          mid: detail?.owner?.mid,
          cover: detail?.pic ?? source.args['cover'] as String?,
          duration: player.duration.value,
          progress: player.position.value * 1000,
        ),
        fromPlayer: true,
      );
    } finally {
      panelOpen = false;
      if (mounted) {
        if (intro case final UgcIntroController ctr) ctr.queryFollowStatus();
        _show();
      }
    }
  }

  Future<void> _related() async {
    try {
      final list = (await VideoHttp.relatedVideoList(bvid: video!.bvid)).data;
      if (list == null || list.isEmpty) {
        SmartDialog.showToast('暂无相关视频');
        return;
      }
      final i = await _panel('相关视频', [for (final item in list) item.title]);
      if (!mounted || i == null) return;
      final item = list[i];
      final cid = item.cid ?? await SearchHttp.ab2c(bvid: item.bvid);
      if (!mounted || cid == null) return;
      await PageUtils.toVideoPage(
        bvid: item.bvid,
        aid: item.aid,
        cid: cid,
        title: item.title,
        cover: item.cover,
      );
    } catch (_) {
      SmartDialog.showToast('获取相关视频失败');
    }
  }

  Future<void> _segments({bool submit = false}) async {
    if (panelOpen || !mounted || !hasBlocks) return;
    final source = video!;
    if (player.durationInMilliseconds < 500 ||
        player.videoPlayerController == null ||
        source.cid.value <= 0) {
      SmartDialog.showToast('视频尚未加载完成');
      return;
    }
    _hide();
    panelOpen = true;
    try {
      if (playing) await player.pause();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.transparent,
        builder: (_) => TvSegments(
          source: source,
          startSubmission: submit,
          drafts: drafts.putIfAbsent((source.bvid, source.cid.value), () => []),
        ),
      );
    } finally {
      panelOpen = false;
      if (mounted) _show();
    }
  }

  Future<void> _comments() async {
    if (panelOpen || !mounted || streaming) return;
    final source = video!;
    final oid = source.videoType == .pugv ? source.epId : source.aid;
    if (oid == null || oid <= 0) {
      SmartDialog.showToast('视频信息尚未就绪');
      return;
    }
    _hide();
    panelOpen = true;
    try {
      if (playing) await player.pause();
      if (!mounted) return;
      final discussion = TvDiscussion(
        oid: oid,
        type: source.videoType.replyType,
        upMid: source.isUgc ? intro?.videoDetail.value.owner?.mid : null,
      );
      await showDialog<void>(
        context: context,
        builder: (_) => TvComments(discussion: discussion),
      );
    } finally {
      panelOpen = false;
      if (mounted) _show();
    }
  }

  Future<void> _read(String title, String text) async {
    if (text.isEmpty) {
      SmartDialog.showToast('暂无内容');
      return;
    }
    final scroll = ScrollController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Remote(
        onKey: (key) {
          if (key == TvKey.ok || key == TvKey.back || key == TvKey.left) {
            Navigator.pop(ctx);
          } else if (scroll.hasClients &&
              (key == TvKey.down || key == TvKey.up)) {
            scroll.animateTo(
              (scroll.offset + (key == TvKey.down ? 112 : -112)).clamp(
                0.0,
                scroll.position.maxScrollExtent,
              ),
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
            );
          }
        },
        child: TvStage(
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: 440,
              decoration: tvPanel(context),
              padding: const EdgeInsets.all(32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scroll,
                      child: Text(text, style: const TextStyle(height: 1.7)),
                    ),
                  ),
                  const Text(
                    '↑ ↓ 滚动    返回 关闭',
                    style: TextStyle(color: soft, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    scroll.dispose();
  }

  Future<void> _interact() async {
    if (intro case final PgcIntroController series) {
      final label = series.pgcType;
      final which = await _panel('番剧互动', [label, '一键三连', '评分点评', '关联系列']);
      if (!mounted || which == null || intro != series) return;
      if (which == 2) {
        await _reviews(series);
        return;
      }
      if (which == 3) {
        await _relations(series);
        return;
      }
      if (which == 1 && Accounts.main.isLogin) {
        await _triple(series);
        return;
      }
      if (!Accounts.main.isLogin) {
        if (await _panel('视频互动', ['返回', '登录后互动']) == 1 && mounted) {
          if (playing) await player.pause();
          if (mounted) await Get.toNamed<void>('/loginPage');
        }
        return;
      }
      _hide();
      panelOpen = true;
      try {
        final result = await manageTvSeries(
          context,
          series.seasonId,
          series.pgcItem.title ?? _title,
          label,
        );
        if (result != null && mounted && !series.isClosed) {
          series.isFollowed.value = result.status > 0;
          series.followStatus.value = result.status;
        }
      } finally {
        panelOpen = false;
        if (mounted) _show();
      }
      return;
    }
    if (!Accounts.main.isLogin) {
      final option = await _panel('视频互动', ['查看主页', '登录后点赞、投币和收藏']);
      if (!mounted || option == null) return;
      if (option == 0) {
        await _member();
      } else {
        if (playing) await player.pause();
        if (mounted) await Get.toNamed<void>('/loginPage');
      }
      return;
    }
    final ctr = intro!;
    final i = await _panel('视频互动', [
      ctr.hasLike.value ? '取消点赞' : '点赞',
      ctr.hasFav.value ? '管理收藏夹' : '收藏至…',
      ctr.hasLater.value ? '移出稍后再看' : '加入稍后再看',
      if (ctr is UgcIntroController) ...[
        '投币    已投 ${ctr.coinNum.value} 枚',
        '一键三连',
        if (ctr.videoDetail.value.owner?.mid != null) '关注 / 取消关注',
        if (ctr.videoDetail.value.owner?.mid != null) '查看主页',
      ],
    ]);
    if (!mounted) return;
    switch (i) {
      case 0:
        ctr.actionLikeVideo();
      case 1:
        await _chooseFolders(ctr);
      case 2:
        ctr.viewLater();
      case 3:
        if (ctr is UgcIntroController) await _coin(ctr);
      case 4:
        if (ctr is UgcIntroController) await _triple(ctr);
      case 5:
        if (ctr is UgcIntroController) await _follow(ctr);
      case 6:
        await _member();
    }
  }

  Future<void> _repeat() async {
    final i = await _panel('播放顺序', [
      for (final mode in PlayRepeat.values) mode.label,
    ], initial: player.playRepeat.index);
    if (i != null && mounted) player.setPlayRepeat(PlayRepeat.values[i]);
  }

  Future<void> _menu() async {
    final actions = <(String, VoidCallback)>[
      if (streaming) ('醒目留言', _superChats),
      if (streaming) ...[
        ('直播弹幕屏蔽', _liveRules),
        (
          '直播高码率   ${live!.highRate ? "开" : "关"}',
          () async {
            final room = live!;
            room.highRate = !room.highRate;
            if (tvPref('tv.global', false)) {
              await GStorage.setting.put('tv.highRate', room.highRate);
            }
            if (mounted && live == room) await room.queryLiveUrl();
          },
        ),
        ('主播主页', _member),
        ('关注 / 取消关注主播', () => _follow(null)),
      ],
      ('画质', _quality),
      ('弹幕   ${player.enableShowDanmakuAdaptive.value ? '开' : '关'}', _danmaku),
      ('弹幕设置', _danmakuSettings),
      if (streaming || !video!.isFileSource) ('发弹幕', _sendDanmaku),
      ('画面比例   ${player.videoFit.value.desc}', _fit),
      ('定时关闭   $_timerLabel', _sleep),
      ('播放信息', _info),
      if (streaming || !video!.isFileSource)
        (
          '在线人数常驻   ${showOnline ? '开' : '关'}',
          () async {
            setState(() => showOnline = !showOnline);
            await GStorage.setting.put('tv.online', showOnline);
          },
        ),
      (
        '常驻时钟   ${showClock ? '开' : '关'}',
        () async {
          setState(() => showClock = !showClock);
          await GStorage.setting.put('tv.clock', showClock);
        },
      ),
      if (!streaming && !video!.isFileSource) ...[
        ('在线人数', _online),
        if (video!.isUgc) ('视频详情页', _videoDetails),
        if (video!.isUgc) ('AI 总结', _ai),
        ('视频 TAG', _tags),
        if (video!.isUgc) ('举报视频', () => tvReportVideo(context, video!.aid)),
        ('弹幕列表', _dmList),
      ],
      if (!streaming) ...[
        if (!video!.isFileSource && video!.currentAudioQa != null)
          ('音质   ${video!.currentAudioQa!.desc}', _audio),
        if (video!.languages.value?.isNotEmpty == true) ('翻译', _language),
        if (video!.viewPointList.isNotEmpty) ('分段信息', _chapters),
        ('倍速   ${player.playbackSpeed} ×', _speed),
        ('评论', _comments),
        if (hasBlocks) ('片段信息', _segments),
        if (video!.isBlock && player.enableSponsorBlock && !video!.isFileSource)
          ('提交片段', () => _segments(submit: true)),
        if (!video!.isFileSource)
          ('滑动跳转预览视频缩略图    ${previewEnabled ? '开' : '关'}', _togglePreview),
        ('底部进度条展示    ${bottomProgress.label}', _progressOptions),
        if (!video!.isFileSource)
          ('高能进度条    ${player.showDmChart ? '开' : '关'}', _toggleDmChart),
        ('字幕', _subtitles),
        if (player.videoPlayerController is NativePlayer)
          (
            '超分辨率   ${player.superResolutionType.value.label}',
            _superResolution,
          ),
        if (_hasStory) ('互动视频', _story),
        (
          video!.isFileSource
              ? '离线选集'
              : queue != null
              ? '播放列表'
              : '选集',
          _episodes,
        ),
        ('上一集', () => _switchEpisode(false)),
        ('下一集', () => _switchEpisode(true)),
        ('播放顺序   ${player.playRepeat.label}', _repeat),
        ('简介', () => _read(_title, intro!.videoDetail.value.desc ?? '')),
        if (!video!.isFileSource) ('离线缓存', _download),
        if (intro case final PgcIntroController pgc) ...[
          ('评分点评', () => _reviews(pgc)),
          ('关联系列', () => _relations(pgc)),
          if (!video!.isFileSource) ('番剧互动', _interact),
        ],
        if (video!.isUgc && !video!.isFileSource) ...[
          if (intro case final UgcIntroController ctr
              when ctr.videoDetail.value.seasonId != null &&
                  ctr.videoDetail.value.ugcSeason != null)
            ('订阅合集 / 取消订阅', () => _subscribe(ctr)),
          ('查看主页', _member),
          ('相关视频', _related),
          ('点赞 / 投币 / 收藏 / 三连 / 关注', _interact),
        ],
      ],
      ('重新加载', _retry),
    ];
    final i = await _panel('更多设置', [for (final a in actions) a.$1]);
    if (mounted && i != null) actions[i].$2();
  }

  Future<void> _progressOptions() async {
    final i = await _panel('底部进度条展示', [
      for (final mode in BtmProgressBehavior.values) mode.label,
    ], initial: bottomProgress.index);
    if (i == null || !mounted) return;
    bottomProgress = BtmProgressBehavior.values[i];
    if (tvPref('tv.global', false)) {
      GStorage.setting.put(SettingBoxKey.btmProgressBehavior, i);
    }
    _show();
  }

  void _toggleDmChart() {
    player.showDmChart = !player.showDmChart;
    if (tvPref('tv.global', false)) {
      GStorage.setting.put(SettingBoxKey.showDmChart, player.showDmChart);
    }
    if (player.showDmChart && video!.dmTrend.value?.dataOrNull == null) {
      video!.loadDmTrend();
    }
    SmartDialog.showToast(player.showDmChart ? '已开启高能进度条' : '已关闭高能进度条');
    _show();
  }

  Widget _timeline({bool compact = false}) => Obx(() {
    final source = video!;
    return TvTimeline(
      compact: compact,
      accent: tvAccent(context),
      total: player.duration.value,
      position: pendingSeconds ?? player.position.value,
      buffered: player.buffered.value,
      trend: player.showDmChart && !source.isFileSource
          ? source.dmTrend.value?.dataOrNull
          : null,
      marks: [
        for (final mark in source.markersForDuration(
          player.durationInMilliseconds,
        ))
          (start: mark.start, end: mark.end, color: mark.color),
      ],
    );
  });

  String get _title =>
      live?.roomInfoH5.value?.roomInfo?.title ??
      intro?.videoDetail.value.title ??
      (video?.args['title'] as String?) ??
      (streaming ? '直播' : 'PiliPlus TV');

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    onRepeat: !streaming && !panelOpen && !authorFocus && selected == null
        ? (key) => _seek(key == TvKey.left ? -1 : 1, repeat: true, remote: true)
        : null,
    onRelease: _releaseSeek,
    onHold: selected != null && _buttonIds.elementAtOrNull(selected!) == 2
        ? _danmakuSettings
        : tvPref('tv.key.2', 0) != 0
        ? () => _shortcut(2)
        : tvPref('tv.author', true) &&
              (streaming || intro is UgcIntroController)
        ? _quickFollow
        : null,
    child: Material(
      color: Colors.black,
      child: SafeArea(
        top: !tvPref('tv.full', true),
        bottom: !tvPref('tv.full', true),
        left: tvPref('tv.safe', false) || !tvPref('tv.full', true),
        right: tvPref('tv.safe', false) || !tvPref('tv.full', true),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_surfaceClosed)
              const ColoredBox(color: Colors.black)
            else if (tvPref('tv.touch', true))
              TvTouch(
                player: player,
                live: streaming,
                toggle: () => visible ? _hide() : _show(control: 0),
                play: _play,
                seek: _seek,
                child: widget.child,
              )
            else
              IgnorePointer(child: widget.child),
            Obx(() {
              if (failed) {
                return Center(
                  child: TvButton(
                    TvVerification.current?.playback == true
                        ? '风控验证，按确认开始'
                        : '播放失败，确认重试',
                    icon: Icons.refresh,
                    focused: true,
                    onTap: _retry,
                  ),
                );
              }
              return TvBuffering(
                busy:
                    player.isBuffering.value ||
                    player.dataStatus.value != .loaded,
              );
            }),
            if (!visible && !panelOpen && tvPref('tv.stats', false))
              _persistentInfo(),
            if (!visible && !streaming && pinned && !panelOpen)
              IgnorePointer(
                child: TvStage(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: _timeline(compact: true),
                  ),
                ),
              ),
            if (visible)
              TvStage(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black87,
                              Colors.transparent,
                              Colors.transparent,
                              Colors.black87,
                            ],
                            stops: [0, .28, .48, 1],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 28,
                      left: 36,
                      right: showClock ? 88 : 36,
                      child: Obx(
                        () => Text(
                          _title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (tvPref('tv.author', true) &&
                        (streaming || intro is UgcIntroController))
                      Positioned(
                        top: 65,
                        left: 36,
                        right: 36,
                        child: _authorBar(),
                      ),
                    if (!streaming && previewSecond != null && previewEnabled)
                      Positioned(
                        bottom: 171,
                        left: 36,
                        right: 36,
                        child: _seekPreview(),
                      ),
                    Positioned(
                      bottom: _countEnabled ? 30 : 24,
                      left: 36,
                      right: 36,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!streaming)
                            Obx(() {
                              final total = player.duration.value;
                              final current =
                                  pendingSeconds ?? player.position.value;
                              return Column(
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        DurationUtils.formatDuration(current),
                                      ),
                                      Text(
                                        '  /  ${DurationUtils.formatDuration(total)}',
                                        style: const TextStyle(color: soft),
                                      ),
                                      const Spacer(),
                                      if (pendingSeconds != null &&
                                          _stepFactor > 0)
                                        Text(
                                          '${_seekDir > 0 ? "快进" : "快退"}  $_stepFactor×  ·  每步 ${DurationUtils.formatDuration(_stepFactor * Pref.fastForBackwardDuration)}',
                                          style: TextStyle(
                                            color: tvAccent(context),
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      else
                                        Text(
                                          selected != null &&
                                                  _buttonIds.elementAtOrNull(
                                                        selected!,
                                                      ) ==
                                                      2
                                              ? '确认 开关弹幕     长按确认 弹幕设置'
                                              : authorFocus
                                              ? '确认 关注设置     ← 主页     ↑ 菜单     ↓ 进度条'
                                              : _canFollow &&
                                                    tvPref('tv.key.0', 0) == 0
                                              ? '左右 调整进度     确认 播放 / 暂停     ↑ 关注     ↓ 控制栏'
                                              : '左右 调整进度     确认 播放 / 暂停     ↑ 菜单     ↓ 控制栏',
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  _timeline(),
                                  const SizedBox(height: 15),
                                ],
                              );
                            }),
                          Obx(
                            () => FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 10,
                                children: [
                                  for (final (i, a) in _controls.indexed)
                                    TvButton(
                                      a.title,
                                      focused: selected == i,
                                      icon: a.icon,
                                      onTap: a.run,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (_countEnabled || showClock)
              TvPlaybackCorners(
                key: const ValueKey('tv-playback-corners'),
                audience: _countEnabled ? _audienceBadge() : null,
                clock: showClock,
                controls: visible,
                timeline: !streaming && pinned && !panelOpen,
              ),
            if (_leaving)
              TweenAnimationBuilder<double>(
                key: const ValueKey('tv-surface-exit'),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 100),
                curve: Curves.easeOut,
                onEnd: _closeSurface,
                builder: (_, opacity, child) =>
                    Opacity(opacity: opacity, child: child),
                child: const ColoredBox(color: Colors.black),
              ),
          ],
        ),
      ),
    ),
  );
}

import 'package:PiliPlus/pages/tv/later.dart';
import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:PiliPlus/pages/tv/social.dart';

import 'dart:async';

import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/verification.dart';
import 'package:PiliPlus/pages/tv/media3.dart';
import 'package:PiliPlus/pages/tv/touch.dart';
import 'package:PiliPlus/pages/tv/shot_window.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

import 'package:PiliPlus/pages/tv/saved_queue.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';

import 'package:PiliPlus/pages/tv/reviews.dart';

import 'dart:math' as math;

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
import 'package:PiliPlus/pages/tv/playback_menu.dart';
import 'package:PiliPlus/pages/tv/playback_corners.dart';
import 'package:PiliPlus/pages/tv/buffering.dart';
import 'package:PiliPlus/pages/tv/danmaku_layer.dart' show TvDanmakuInsets;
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
  final _shotRequest = TvShotRequest<VideoShotData>();
  final _shotSheets = TvShotSheets();
  int _seekStart = 0;
  int? _seekRevision;
  bool get _seekCurrent =>
      !streaming &&
      _seekRevision == player.sourceRevision &&
      player.cid == video!.cid.value &&
      previewSource == (video!.bvid, video!.cid.value);
  int? get _pendingPosition =>
      pendingSeconds != null && _seekCurrent ? pendingSeconds : null;
  bool previewEnabled = Pref.showSeekPreview;
  DateTime? sleepUntil;
  bool finishEpisode = false;
  int? pendingSeconds;
  int? selected;
  bool visible = true, authorFocus = false;
  bool _followBusy = false;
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
          !identical(owner, Accounts.main) ||
          live?.ruid != id ||
          liveFollow.containsKey(id)) {
        return;
      }
      liveFollow[id] = const {-10, 1, 2, 6}.contains(result.data.attribute);
    } catch (_) {
      // Recheck the relation on confirmation even when the preview is unavailable.
    }
  }

  bool get _countEnabled =>
      showOnline && (streaming || video?.isFileSource == false);
  BtmProgressBehavior bottomProgress = Pref.btmProgressBehavior;
  bool get pinned => bottomProgress.visibleOnTv;
  double? _panelWidth;
  bool get panelOpen => _panelWidth != null;
  bool switching = false;
  DateTime? backTime;
  int _seekOrigin = 0, _seekDir = 0, _stepFactor = 0;
  final _held = Stopwatch();
  bool quiet = false;
  TvPlaylist? queue;
  final _queueStorage = TvPrivacy.active
      ? null
      : TvQueueCheckpoints(tvQueueKey);
  bool _completionPending = false;
  bool _leaving = false, _surfaceClosed = false;
  Timer? _completionTimer, _checkpointTimer;
  AppLifecycleListener? _checkpointLifecycle;

  void _checkpoint() {
    final source = video;
    if (source == null ||
        source.tvCovered ||
        source.isClosed ||
        TvPrivacy.active ||
        player.isLive ||
        player.dataStatus.value != .loaded ||
        player.cid != source.cid.value ||
        player.processing) {
      return;
    }
    if (source.isFileSource) {
      source.cacheLocalProgress();
      return;
    }
    final list = queue;
    final storage = _queueStorage;
    if (list == null ||
        storage == null ||
        storage.key != tvQueueKey ||
        !GStorage.setting.isOpen) {
      return;
    }
    final current = list.indexOf(source.bvid);
    final cid = source.cid.value;
    if (current < 0 || cid <= 0) return;
    final position =
        player.videoPlayerController?.state.position ?? source.playedTime;
    if (position == null || position == Duration.zero && !player.acceptZero) {
      return;
    }
    final ms = position.inMilliseconds;
    final progress =
        player.playerStatus.isCompleted ||
            (player.durationInMilliseconds > 0 &&
                ms >= player.durationInMilliseconds - 400)
        ? 0
        : math.max(0, ms);
    storage
        .save(
          TvQueueSnapshot(list, current, cid, progress),
          rememberSearch: Pref.recordSearchHistory,
          previous: GStorage.setting.get(storage.key),
          write: GStorage.setting.putAll,
        )
        .ignore();
  }

  VoidCallback? _onResume;
  void resumeCompletion() {
    final resume = _onResume;
    _onResume = null;
    if (resume != null) _completionTimer = Timer(Duration.zero, resume);
  }

  bool handleCompletion(VoidCallback onDefault) {
    if (_leaving || !mounted) return true;
    if (streaming) return false;
    if (_completionPending || switching) return true;
    final id = (video!.bvid, video!.cid.value);
    _completionPending = true;
    // The player may reach the end while an action sheet has focus.
    void proceed() {
      if (!mounted) return;
      if (_leaving ||
          video!.tvCovered ||
          id != (video!.bvid, video!.cid.value) ||
          player.cid != id.$2 ||
          player.videoPlayerController == null ||
          (!player.playerStatus.isCompleted && !player.isCompleted)) {
        _completionPending = false;
        return;
      }
      if (!player.visible) {
        _onResume = proceed;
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
      } else {
        onDefault();
      }
    }

    _completionTimer = Timer(Duration.zero, proceed);
    return true;
  }

  final drafts = <(int, bool, String, int), List<SegmentDraft>>{};
  bool get hasBlocks =>
      !streaming &&
      (player.enableSponsorBlock || !video!.isUgc && player.enablePgcSkip);

  @override
  void initState() {
    super.initState();
    queue = video?.args['tvPlaylist'] as TvPlaylist?;
    // A deliberate Play all starts a sequential session without changing the default.
    if (queue != null) player.playRepeat = PlayRepeat.listOrder;
    if (queue != null || video?.isFileSource == true) {
      _checkpointTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted && playing) _checkpoint();
      });
      _checkpointLifecycle = AppLifecycleListener(onHide: _checkpoint);
    }
    player.addStatusLister(_status);
    _autoHide();
  }

  @override
  void dispose() {
    _checkpointTimer?.cancel();
    _checkpointLifecycle?.dispose();
    _checkpoint();
    player.removeStatusLister(_status);
    sleepTimer?.cancel();
    hideTimer?.cancel();
    seekTimer?.cancel();
    previewTimer?.cancel();
    _shotSheets.clear();
    _completionTimer?.cancel();
    _onResume = null;
    super.dispose();
  }

  void _status(PlayerStatus status) {
    if (mounted && !status.isPlaying) _checkpoint();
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

  bool _retrying = false;
  Future<void> _retry() async {
    if (_retrying ||
        _leaving ||
        player.processing ||
        video?.isQuerying == true) {
      return;
    }
    _retrying = true;
    try {
      final part = video?.cid.value;
      final pending = TvVerification.forPlayback(part);
      if (!streaming && pending != null) {
        if (!await TvVerification.verify(context, challenge: pending) ||
            !mounted ||
            _leaving ||
            video?.tvCovered == true ||
            part != video?.cid.value) {
          return;
        }
      }
      final keep =
          !streaming &&
          !failed &&
          video!.ownsPlayer &&
          video!.videoState.value &&
          player.dataStatus.value == .loaded;
      if (!keep) player.dataStatus.value = .loading;
      if (streaming) {
        await live!.queryLiveUrl();
      } else {
        final source = video!;
        final id = (source.bvid, source.cid.value);
        final position = player.videoPlayerController?.state.position;
        if (source.cid.value == player.cid &&
            position != null &&
            position > Duration.zero) {
          source.playedTime = position;
        }
        source.autoPlay = true;
        await source.queryVideoUrl(
          fromReset: source.videoUrl != null || source.isFileSource,
          preservePlayback: keep,
        );
        // An explicit reload closes the menu. A paused source may produce no
        // new pause event, leaving just a still image with no way to tell
        // whether loading completed. Respect an intentionally hidden OSD.
        if (keep &&
            _activeVideo(id) &&
            !visible &&
            !panelOpen &&
            !switching &&
            source.ownsPlayer &&
            player.visible &&
            player.dataStatus.value == .loaded &&
            !playing &&
            !player.tvWantsPlayback &&
            tvPref('tv.toggleOsd', true)) {
          _show();
        }
      }
    } catch (_) {
      if (mounted && !_leaving) player.tvLoadFailed('重新加载失败，请检查网络后重试');
    } finally {
      _retrying = false;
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
    if (_leaving ||
        switching ||
        failed ||
        player.processing ||
        video!.isQuerying ||
        video!.tvCovered ||
        video!.cid.value != player.cid) {
      return;
    }
    if (repeat && (_pendingPosition == null || direction != _seekDir)) return;
    seekTimer?.cancel();
    final source = (video!.bvid, video!.cid.value);
    final pos = _pendingPosition ?? player.positionInMilliseconds ~/ 1000;
    _seekRevision = player.sourceRevision;
    final fast = repeat;
    final multiplier = 1 << tvPref('tv.scrub', 0).clamp(0, 3);
    final mode = tvPref('tv.holdMode', 3);
    _stepFactor = 0;
    if (!fast) {
      if (_pendingPosition == null) _seekStart = pos;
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
          Pref.fastForBackwardDuration * multiplier,
        );
        _stepFactor = result.factor * multiplier;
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
          : multiplier * Pref.fastForBackwardDuration;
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
    if (!mounted || _leaving || pendingSeconds == null || source == null) {
      return;
    }
    seekTimer = Timer(const Duration(milliseconds: 115), () {
      final target = pendingSeconds;
      if (!mounted || target == null) return;
      if (!_leaving &&
          !switching &&
          video != null &&
          !player.processing &&
          !failed &&
          _seekCurrent &&
          !video!.isQuerying &&
          !video!.tvCovered &&
          !panelOpen &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.isCurrentOf(context) == true &&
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
    if (streaming || !video!.isFileSource)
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
    _checkpoint();
    seekTimer?.cancel();
    previewTimer?.cancel();
    pendingSeconds = null;
    previewSecond = null;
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
          if (_canFollow) {
            _quickFollow();
          } else if (_hasAuthor) {
            _member();
          } else {
            _show();
          }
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
          final control = _controls.elementAtOrNull(current);
          if (control != null) {
            control.run();
          } else {
            _show();
          }
        } else if (failed || video?.onSkipSegment() != true) {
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
        } else if (visible && _hasAuthor) {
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
        if (failed || !player.tvWantsPlayback) _play();
      case TvKey.pause:
        if (playing ||
            player.tvWantsPlayback ||
            player.tvAudioFocus.interrupted) {
          player.pause();
        }
      case TvKey.next:
        _switchEpisode(true);
      case TvKey.previous:
        _switchEpisode(false);
      case TvKey.back:
        break;
    }
  }

  (int?, bool)? _captureControls() {
    if (!visible) return null;
    final id = selected == null ? null : _buttonIds.elementAtOrNull(selected!);
    return (id, authorFocus);
  }

  void _restoreControls((int?, bool)? anchor) {
    if (!mounted ||
        anchor == null ||
        _leaving ||
        panelOpen ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final index = anchor.$1 == null ? -1 : _buttonIds.indexOf(anchor.$1!);
    setState(() {
      visible = true;
      selected = index >= 0 ? index : null;
      authorFocus = anchor.$2 && _hasAuthor;
    });
    _autoHide();
  }

  Future<int?> _panel(
    String title,
    List<String> options, {
    int initial = 0,
  }) =>
      _indexedPanel(title, options.length, (i) => options[i], initial: initial);

  Future<int?> _indexedPanel(
    String title,
    int count,
    String Function(int) textAt, {
    int initial = 0,
    List<TvChoiceJump> jumps = const [],
  }) async {
    if (!mounted || panelOpen || _leaving) return null;
    final anchor = _captureControls();
    _hide();
    _panelWidth = tvChoicePanelWidth;
    int? choice;
    try {
      choice = await chooseTvIndexed(
        context,
        title,
        count,
        textAt,
        initial: initial,
        jumps: jumps,
      );
      return choice;
    } finally {
      _panelWidth = null;
      if (mounted) {
        if (choice == null && anchor != null) {
          _restoreControls(anchor);
        } else {
          setState(() {});
        }
      }
    }
  }

  Future<void> _decoderMode(TvMedia3 core) async {
    final generation = core.sourceGeneration;
    final source = player.dataSource;
    bool current() =>
        mounted &&
        !_leaving &&
        !switching &&
        core.hasSource &&
        identical(core, player.videoPlayerController) &&
        identical(source, player.dataSource) &&
        !player.processing &&
        video?.isQuerying != true &&
        (streaming || player.cid == video?.cid.value);
    if (!current() || generation == 0) return;
    final i = await _panel('硬解模式 · 本次播放', [
      for (final mode in TvDecoderMode.values)
        mode == TvDecoderMode.software && core.avcCompatibility
            ? '启用软解（本机 AVC 自动使用兼容硬解）'
            : mode.label,
    ], initial: core.decoderMode.index);
    if (i == null ||
        !current() ||
        generation != core.sourceGeneration ||
        i == core.decoderMode.index ||
        core.state.completed) {
      return;
    }
    final mode = TvDecoderMode.values[i];
    // Do not revive the old URL if a later request for this episode failed.
    if (failed && core.lastFailure == null) {
      SmartDialog.showToast('请先重新加载视频');
      return;
    }
    player.tvFailure = null;
    player.dataStatus.value = .loading;
    try {
      await core.changeDecoder(
        mode,
        generation,
        play: player.tvMayPlayNow && player.tvPlayAfterChange,
      );
      if (!current() ||
          generation + 1 != core.sourceGeneration ||
          core.lastFailure != null ||
          player.dataStatus.value == .error) {
        return;
      }
      player.dataStatus.value = .loaded;
      if (!core.state.playing) _show();
      SmartDialog.showToast('本次播放偏好 · ${mode.label}');
    } catch (_) {
      if (current() && generation + 1 == core.sourceGeneration) {
        player.tvLoadFailed('无法切换解码模式，可重试或选择其他模式');
      }
    }
  }

  Future<void> _superResolution() async {
    final i = await _panel('超分辨率', [
      for (final mode in SuperResolutionType.values) mode.label,
    ], initial: player.superResolutionType.value.index);
    if (!mounted || i == null || player.videoPlayerController == null) return;
    final mode = SuperResolutionType.values[i];
    if (mode != SuperResolutionType.disable && player.hwdec == null) {
      SmartDialog.showToast(
        player.tvSoftwareSession
            ? '使用超分辨率请先改选 mpv 并启用硬解'
            : '超分辨率需要在「音视频设置」中启用硬解',
      );
      return;
    }
    try {
      await player.setShader(mode);
    } catch (_) {
      if (mounted) SmartDialog.showToast('当前设备无法应用超分辨率');
    }
  }

  Future<void> _speed() async {
    final owner = video;
    final revision = player.sourceRevision;
    bool current() =>
        mounted &&
        !_leaving &&
        !switching &&
        owner != null &&
        identical(owner, video) &&
        owner.ownsPlayer &&
        !owner.isQuerying &&
        player.sourceRevision == revision;
    if (!current()) return;
    final speeds = tvSpeedOptions;
    final i = await _panel('倍速', [
      for (final speed in speeds) '$speed ×',
      '自定义倍速',
    ], initial: speeds.indexOf(player.playbackSpeed));
    if (mounted && current() && i != null) {
      if (i == speeds.length) {
        await editTvSpeeds(context);
        if (current()) {
          player.speedList = tvSpeedOptions;
          await _speed();
        }
        return;
      }
      await player.setPlaybackSpeed(speeds[i]);
      if (!current() || player.playbackSpeed != speeds[i]) return;
      if (tvPref('tv.global', false)) {
        await GStorage.video.put(VideoBoxKey.playSpeedDefault, speeds[i]);
      }
      if (mounted) _show();
    }
  }

  Future<void> _quality() async {
    if (live case final room?) {
      final values = room.acceptQnList.toList();
      final roomId = room.roomId;
      if (values.isEmpty) {
        SmartDialog.showToast('暂无可选画质');
        return;
      }
      final i = await _panel('选择画质', [
        for (final q in values) q.desc,
      ], initial: values.indexWhere((q) => q == room.currentQn.value));
      if (i != null &&
          mounted &&
          !_leaving &&
          !room.tvCovered &&
          !room.isClosed &&
          room == live &&
          room.roomId == roomId &&
          room.acceptQnList.any((q) => q.code == values[i].code)) {
        await room.changeQn(values[i]);
        if (!mounted ||
            _leaving ||
            room.isClosed ||
            room.tvCovered ||
            room != live ||
            roomId != room.roomId ||
            failed) {
          return;
        }
        if (!playing) _show();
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
    if (ctr.currentVideoQa.value == null || ctr.isFileSource) {
      SmartDialog.showToast(ctr.isFileSource ? '离线视频使用缓存时的画质' : '暂无可选画质');
      return;
    }
    final id = (ctr.bvid, ctr.cid.value);
    final rules = ctr.data;
    bool active() =>
        _activeVideo(id) &&
        ctr.ownsPlayer &&
        identical(ctr.data, rules) &&
        !ctr.isQuerying;
    final codes = rules.dash?.video?.availableVideoQualities.toList() ?? [];
    if (codes.isEmpty) {
      SmartDialog.showToast('当前视频仅提供一种画质');
      return;
    }
    codes.sort((a, b) => b.compareTo(a));
    final i = await _panel('选择画质', [
      for (final code in codes)
        VideoQuality.fromFormat(code, ctr.data.supportFormats).desc,
    ], initial: codes.indexOf(ctr.currentVideoQa.value!.code));
    if (i == null || !active() || codes[i] == ctr.currentVideoQa.value?.code) {
      return;
    }
    if (tvPref('tv.global', false)) {
      await GStorage.setting.putAll({
        SettingBoxKey.defaultVideoQa: codes[i],
        SettingBoxKey.defaultVideoQaCellular: codes[i],
      });
    }
    if (!active()) return;
    ctr.args['tvManualQuality'] = true;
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
        [for (final item in ctr.list) tvOfflineTitle(item)],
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
    final id = (ctr.bvid, ctr.cid.value);
    if (ctr.subtitles.isEmpty && !ctr.isFileSource) {
      final loaded = await ctr.ensurePlayInfo();
      if (!_activeVideo(id) || !ctr.ownsPlayer || panelOpen) return;
      if (!loaded) {
        SmartDialog.showToast('字幕信息加载失败，请重新选择字幕重试');
        return;
      }
    }
    if (ctr.subtitles.isEmpty) {
      SmartDialog.showToast('当前视频未提供字幕');
      return;
    }
    final tracks = ctr.subtitles.toList();
    final i = await _panel('字幕', [
      '关闭字幕',
      for (final sub in tracks) sub.lanDoc ?? sub.lan,
    ], initial: ctr.vttSubtitlesIndex.value);
    if (i == null ||
        !_activeVideo(id) ||
        !ctr.ownsPlayer ||
        (i > 0 &&
            !identical(tracks[i - 1], ctr.subtitles.elementAtOrNull(i - 1)))) {
      return;
    }
    final lang = i == 0 ? null : ctr.subtitles[i - 1].lan.toLowerCase();
    await ctr.setSubtitle(i);
    if (!_activeVideo(id) ||
        !ctr.ownsPlayer ||
        ctr.vttSubtitlesIndex.value != i) {
      return;
    }
    if (tvPref('tv.global', false)) {
      await GStorage.setting.putAll({
        SettingBoxKey.subtitlePreferenceV2: i == 0 ? 0 : 1,
        if (i > 0) 'tv.subtitleLanguage': lang,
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
    _panelWidth = 0;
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
      _panelWidth = null;
      if (mounted) {
        if (intro case final UgcIntroController ctr
            when Accounts.main.isLogin) {
          ctr
            ..queryFollowStatus()
            ..queryAllStatus();
        }
        _show();
      }
    }
  }

  Future<void> _related() async {
    final id = (video!.bvid, video!.cid.value);
    final owner = Accounts.main;
    bool current() =>
        _activeVideo(id) &&
        identical(owner, Accounts.main) &&
        !_leaving &&
        !switching;
    try {
      final list = (await VideoHttp.relatedVideoList(bvid: id.$1)).data;
      if (!current()) return;
      if (list == null || list.isEmpty) {
        SmartDialog.showToast('暂无相关视频');
        return;
      }
      final i = await _panel('相关视频', [for (final item in list) item.title]);
      if (!current() || i == null) return;
      final item = list[i];
      final cid = item.cid ?? await SearchHttp.ab2c(bvid: item.bvid);
      if (!current()) return;
      if (cid == null || cid <= 0) {
        SmartDialog.showToast('该视频暂不可用');
        return;
      }
      await PageUtils.toVideoPage(
        bvid: item.bvid,
        aid: item.aid,
        cid: cid,
        title: item.title,
        cover: item.cover,
      );
    } catch (_) {
      if (current()) SmartDialog.showToast('获取相关视频失败');
    }
  }

  Future<void> _segments({bool submit = false}) async {
    if (panelOpen || !mounted || !hasBlocks) return;
    final source = video!;
    if (player.durationInMilliseconds < 500 ||
        !source.ownsPlayer ||
        player.videoPlayerController == null ||
        source.cid.value <= 0) {
      SmartDialog.showToast('视频尚未加载完成');
      return;
    }
    _hide();
    _panelWidth = TvSegments.panelWidth;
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
          drafts: drafts.putIfAbsent((
            Accounts.main.mid,
            TvPrivacy.active,
            source.bvid,
            source.cid.value,
          ), () => []),
        ),
      );
    } finally {
      _panelWidth = null;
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
    _panelWidth = TvComments.panelWidth;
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
      _panelWidth = null;
      if (mounted) _show();
    }
  }

  Future<void> _read(String title, String text) async {
    if (!mounted || _leaving || ModalRoute.isCurrentOf(context) != true) return;
    if (text.isEmpty) {
      SmartDialog.showToast('暂无内容');
      return;
    }
    final scroll = ScrollController();
    const width = 440.0;
    final previous = _panelWidth;
    setState(() => _panelWidth = width);
    try {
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
                width: width,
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
    } finally {
      scroll.dispose();
      if (mounted) setState(() => _panelWidth = previous);
    }
  }

  Future<void> _interact() async {
    final ctr = intro;
    if (ctr == null ||
        ctr is LocalIntroController ||
        (ctr is PgcIntroController && !ctr.isPgc)) {
      SmartDialog.showToast('当前视频不支持该操作');
      return;
    }
    await tvGuard(() => ctr.handleAction(() => _interactionMenu(ctr)));
  }

  Future<void> _interactionMenu(CommonIntroController ctr) async {
    final id = (video!.bvid, video!.cid.value);
    final owner = Accounts.main;
    bool current() =>
        _activeVideo(id) &&
        identical(owner, Accounts.main) &&
        intro == ctr &&
        !_leaving;
    if (ctr case final PgcIntroController series) {
      final label = series.pgcType;
      final which = await _panel('番剧互动', [label, '一键三连', '评分点评', '关联系列']);
      if (!mounted || which == null || !current()) return;
      if (which == 2) {
        await _reviews(series);
        return;
      }
      if (which == 3) {
        await _relations(series);
        return;
      }
      if (which == 1 && Accounts.main.isLogin) {
        if (!series.interactionKnown) await series.queryPgcLikeCoinFav();
        if (!current()) return;
        if (!series.interactionKnown) {
          SmartDialog.showToast('无法确认本集互动状态，请稍后重试');
          return;
        }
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
      _panelWidth = tvChoicePanelWidth;
      try {
        final result = await manageTvSeries(
          context,
          series.seasonId,
          series.pgcItem.title ?? _title,
          label,
        );
        if (result != null && mounted && current() && !series.isClosed) {
          series.isFollowed.value = result.status > 0;
          series.followStatus.value = result.status;
        }
      } finally {
        _panelWidth = null;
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
    if (ctr is! UgcIntroController) return;
    if (!ctr.interactionKnown) await ctr.queryAllStatus();
    if (!current()) return;
    final ready = ctr.interactionKnown && ctr.videoDetail.value.stat != null;
    final liked = ctr.hasLike.value;
    final inLater =
        TvLater.current[ctr.aid] ??
        (ctr.hasLater.value ||
            (queue?.source?.kind == TvQueueKind.later &&
                queue?.source?.id == owner.mid &&
                (queue?.indexOf(ctr.bvid) ?? -1) >= 0));
    final i = await _panel('视频互动', [
      !ready
          ? '刷新互动状态'
          : liked
          ? '取消点赞'
          : '点赞',
      ctr.hasFav.value ? '管理收藏夹' : '收藏至…',
      inLater ? '移出稍后再看' : '加入稍后再看',
      ready ? '投币    已投 ${ctr.coinNum.value} 枚' : '投币    状态未就绪',
      '一键三连',
      if (ctr.videoDetail.value.owner?.mid != null)
        switch (ctr.followStatus.value.attribute) {
          -10 || 1 || 2 || 6 => '取消关注',
          0 => '关注',
          _ => '关注设置',
        },
      if (ctr.videoDetail.value.owner?.mid != null) '查看主页',
    ]);
    if (i == null || !current()) return;
    if ((i == 0 || i == 3 || i == 4) &&
        (!ready || !ctr.interactionKnown || liked != ctr.hasLike.value)) {
      if (ctr.videoDetail.value.stat == null) {
        await ctr.queryVideoIntro();
      } else {
        await ctr.queryAllStatus();
      }
      if (current()) {
        SmartDialog.showToast(
          ctr.interactionKnown ? '状态已更新，请重新选择操作' : '无法确认互动状态，请稍后重试',
        );
      }
      return;
    }
    switch (i) {
      case 0:
        await ctr.actionLikeVideo();
      case 1:
        await _chooseFolders(ctr);
      case 2:
        if (!mounted) return;
        if (await tvChangeLater(
              context,
              aid: ctr.aid,
              title: _title,
              remove: inLater,
              current: current,
            ) &&
            current()) {
          ctr.hasLater.value = !inLater;
        }
      case 3:
        await _coin(ctr);
      case 4:
        await _triple(ctr);
      case 5:
        await _follow(ctr);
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
    if (!mounted || panelOpen || _leaving) return;
    final local = video?.isFileSource == true;
    final id = (video?.bvid, video?.cid.value, live?.roomId);
    final groups = <String, TvPlaybackActions>{
      '播放': [
        if (!local) ('画质', _quality),
        if (!streaming) ('倍速   ${player.playbackSpeed} ×', _speed),
        if (!streaming && !local) ('离线缓存', _download),
        ('画面比例   ${player.videoFit.value.desc}', _fit),
        if (!streaming) ('字幕', _subtitles),
        ('定时关闭   $_timerLabel', _sleep),
        ('播放信息', _info),
        ('重新加载', _retry),
      ],
      '弹幕': [
        (
          '弹幕   ${player.enableShowDanmakuAdaptive.value ? '开' : '关'}',
          _danmaku,
        ),
        ('弹幕设置', _danmakuSettings),
        if (streaming || !video!.isFileSource) ('发弹幕', _sendDanmaku),
        if (streaming) ...[
          ('直播弹幕屏蔽', _liveRules),
          ('醒目留言', _superChats),
        ] else
          ('弹幕列表', _dmList),
      ],
      if (!streaming)
        '选集': [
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
          if (video!.viewPointList.isNotEmpty) ('分段信息', _chapters),
          if (hasBlocks) ('片段信息', _segments),
          if (video!.isBlock &&
              player.enableSponsorBlock &&
              !video!.isFileSource)
            ('提交片段', () => _segments(submit: true)),
          if (_hasStory) ('互动视频', _story),
        ],
      if (!streaming)
        '详情': [
          if (!local) ...[
            if (video!.isUgc) ('视频详情页', _videoDetails),
            if (video!.isUgc) ('AI 总结', _ai),
            ('视频 TAG', _tags),
          ],
          if (intro != null)
            ('简介', () => _read(_title, intro!.videoDetail.value.desc ?? '')),
          if (video!.isUgc && !local) ...[
            ('查看主页', _member),
            ('相关视频', _related),
          ],
          if (intro case final PgcIntroController pgc)
            ('关联系列', () => _relations(pgc)),
        ],
      '互动': [
        if (streaming) ...[
          ('主播主页', _member),
          ('关注 / 取消关注主播', () => _follow(null)),
        ] else ...[
          ('评论', _comments),
          if (intro case final PgcIntroController pgc) ...[
            ('评分点评', () => _reviews(pgc)),
            if (!local && pgc.isPgc) ('番剧互动', _interact),
          ],
          if (video!.isUgc && !local) ...[
            ('点赞 / 投币 / 收藏 / 三连 / 关注', _interact),
            if (intro case final UgcIntroController ctr
                when ctr.videoDetail.value.seasonId != null &&
                    ctr.videoDetail.value.ugcSeason != null)
              ('订阅合集 / 取消订阅', () => _subscribe(ctr)),
            ('举报视频', () => tvReportVideo(context, video!.aid)),
          ],
        ],
      ],
      '音画': [
        if (player.videoPlayerController case final TvMedia3 core
            when core.sourceGeneration > 0)
          ('硬解模式   ${core.decoderLabel}', () => _decoderMode(core)),
        if (streaming)
          (
            '直播高码率   ${live!.highRate ? "开" : "关"}',
            () async {
              final room = live!;
              room.highRate = !room.highRate;
              if (tvPref('tv.global', false)) {
                await GStorage.setting.put('tv.highRate', room.highRate);
              }
              if (mounted &&
                  !_leaving &&
                  live == room &&
                  !room.tvCovered &&
                  !room.isClosed) {
                await room.queryLiveUrl(autoplay: null);
              }
            },
          ),
        if (!streaming) ...[
          if (!video!.isFileSource && video!.currentAudioQa != null)
            ('音质   ${video!.currentAudioQa!.desc}', _audio),
          if (video!.languages.value?.isNotEmpty == true) ('翻译', _language),
          if (player.videoPlayerController is NativePlayer)
            (
              '超分辨率   ${player.superResolutionType.value.label}',
              _superResolution,
            ),
        ],
      ],
      '显示': [
        if (!streaming && !local) ('在线人数', _online),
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
        if (!streaming) ...[
          if (!video!.isFileSource)
            ('滑动跳转预览视频缩略图    ${previewEnabled ? '开' : '关'}', _togglePreview),
          ('底部进度条展示    ${bottomProgress.label}', _progressOptions),
          if (!video!.isFileSource)
            ('高能进度条    ${player.showDmChart ? '开' : '关'}', _toggleDmChart),
        ],
      ],
    };
    final anchor = _captureControls();
    _hide();
    _panelWidth = TvPlaybackMenu.panelWidth;
    final VoidCallback? selected;
    try {
      selected = await showDialog<VoidCallback>(
        context: context,
        barrierColor: Colors.black45,
        builder: (_) => TvPlaybackMenu(groups),
      );
    } finally {
      _panelWidth = null;
      if (mounted) setState(() {});
    }
    if (!mounted ||
        _leaving ||
        id != (video?.bvid, video?.cid.value, live?.roomId)) {
      return;
    }
    if (selected == null) {
      _restoreControls(anchor);
      return;
    }
    selected();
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
      position: _pendingPosition ?? player.position.value,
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

  TvTouchSample? _touchSample() {
    if (!mounted ||
        _leaving ||
        panelOpen ||
        switching ||
        player.processing ||
        player.videoPlayerController == null ||
        ModalRoute.isCurrentOf(context) != true ||
        (streaming
            ? live!.tvCovered
            : !video!.ownsPlayer || video!.isQuerying)) {
      return null;
    }
    return (
      source: player.sourceRevision,
      position: player.positionInMilliseconds ~/ 1000,
      duration: player.duration.value,
    );
  }

  bool get _previewVisible =>
      !streaming && previewSecond != null && previewEnabled;

  Widget get _videoLayer => TvDanmakuInsets(
    controls: visible && !panelOpen,
    author:
        tvPref('tv.author', true) && (streaming || intro is UgcIntroController),
    audience: _countEnabled,
    clock: showClock,
    preview: visible && !panelOpen && _previewVisible,
    timeline: !streaming && pinned && !panelOpen,
    panelWidth: _panelWidth ?? 0,
    child: widget.child,
  );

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
        ? (_hasAuthor && !_canFollow ? _member : _quickFollow)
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
                sample: _touchSample,
                boost: () {
                  if (streaming || _touchSample() == null) return null;
                  final speed = Pref.longPressSpeedDefault;
                  final restore = player.holdTvRate(speed);
                  return restore == null
                      ? null
                      : (speed: speed, restore: restore);
                },
                jump: (second) {
                  if (streaming || _touchSample() == null) return;
                  seekTimer?.cancel();
                  pendingSeconds = null;
                  _clearSeekPreview();
                  player.seekTo(Duration(seconds: second));
                },
                live: streaming,
                toggle: () => visible ? _hide() : _show(control: 0),
                play: _play,
                seek: _seek,
                child: _videoLayer,
              )
            else
              IgnorePointer(child: _videoLayer),
            Obx(() {
              if (failed) {
                final verify =
                    !streaming &&
                    TvVerification.forPlayback(video?.cid.value) != null;
                return TvPlaybackFailure(
                  message: verify
                      ? '请先完成站内验证'
                      : player.tvFailure ?? '暂时无法播放，请检查网络或片源',
                  action: verify ? '开始验证' : '重新加载',
                  retry: _retry,
                  focused: selected == null && !authorFocus,
                );
              }
              return TvBuffering(
                busy:
                    player.isBuffering.value ||
                    video?.isQuerying == true ||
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
                    if (_previewVisible)
                      Positioned(
                        bottom: TvDanmakuInsets.controlsBottom,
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
                                  _pendingPosition ?? player.position.value;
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
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerRight,
                                            child:
                                                _pendingPosition != null &&
                                                    _stepFactor > 0
                                                ? Text(
                                                    '${_seekDir > 0 ? "快进" : "快退"}  $_stepFactor×  ·  每步 ${DurationUtils.formatDuration(_stepFactor * Pref.fastForBackwardDuration)}',
                                                    style: TextStyle(
                                                      color: tvAccent(context),
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  )
                                                : Text(
                                                    _remoteHint,
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                          ),
                                        ),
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

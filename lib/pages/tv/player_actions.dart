part of 'player.dart';

extension _PlayerActions on TvPlayerState {
  String get _timerLabel {
    if (finishEpisode) return '播完本集关闭';
    final when = sleepUntil;
    if (when == null) return '关闭';
    return '${math.max(1, (when.difference(DateTime.now()).inSeconds + 59) ~/ 60)} 分钟后';
  }

  Future<void> _sleep() async {
    final times = [0, if (!streaming) -1, 10, 15, 30, 45, 60, 90, 120];
    final i = await _panel('定时关闭', [
      for (final n in times)
        n < 0
            ? '播完本集关闭'
            : n == 0
            ? '关闭'
            : '$n 分钟后',
    ]);
    if (!mounted || i == null) return;
    sleepTimer?.cancel();
    sleepUntil = null;
    finishEpisode = times[i] < 0;
    if (finishEpisode) {
      SmartDialog.showToast('本集播完后退出播放页');
      return;
    }
    if (times[i] > 0) {
      final delay = Duration(minutes: times[i]);
      sleepUntil = DateTime.now().add(delay);
      sleepTimer = Timer(delay, () {
        sleepUntil = null;
        if (!mounted || _leaving) return;
        // Each page owns its timer. A nested video may now be using the
        // shared player. Only change the covered route's resume intent.
        final source = video;
        final room = live;
        if (source?.isClosed == true || room?.isClosed == true) return;
        if (source?.tvCovered == true) {
          source!.playerStatus = .paused;
          return;
        }
        if (room?.tvCovered == true) {
          room!.isPlaying = false;
          return;
        }
        final wasActive = player.tvPlayAfterChange || player.processing;
        unawaited(player.pauseForTvTimer());
        if (wasActive && !failed && player.visible) {
          SmartDialog.showToast('定时关闭时间已到，已暂停播放');
        }
      });
    }
    SmartDialog.showToast(times[i] == 0 ? '取消定时关闭' : '${times[i]} 分钟后暂停');
  }

  Future<void> _fit() async {
    final i = await _panel('画面比例', [
      for (final mode in VideoFitType.values) mode.desc,
    ], initial: player.videoFit.value.index);
    if (mounted && i != null) player.toggleVideoFit(VideoFitType.values[i]);
  }

  Future<void> _audio() async {
    final ctr = video!;
    final id = (ctr.bvid, ctr.cid.value);
    final data = ctr.data;
    bool active() =>
        _activeVideo(id) &&
        ctr.ownsPlayer &&
        identical(ctr.data, data) &&
        !ctr.isQuerying;
    final options = data.dash?.audio?.toList()
      ?..sort(
        (a, b) =>
            AudioQuality.fromCode(b.id).rank
                .compareTo(AudioQuality.fromCode(a.id).rank),
      );
    if (options == null || options.isEmpty) return;
    final i = await _panel('音质', [
      for (final a in options) AudioQuality.fromCode(a.id).desc,
    ], initial: options.indexWhere((a) => a.id == ctr.currentAudioQa?.code));
    if (i == null || !active() || options[i].id == ctr.currentAudioQa?.code) {
      return;
    }
    if (tvPref('tv.global', false)) {
      await GStorage.setting.putAll({
        SettingBoxKey.defaultAudioQa: options[i].id,
        SettingBoxKey.defaultAudioQaCellular: options[i].id,
      });
    }
    if (!active()) return;
    player.cacheAudioQa = options[i].id;
    ctr.currentAudioQa = AudioQuality.fromCode(options[i].id);
    await ctr.updatePlayer();
    if (active()) _show();
  }

  Future<void> _language() async {
    final ctr = video!;
    final id = (ctr.bvid, ctr.cid.value);
    final languages = ctr.languages.value;
    final options = languages?.where((l) => l.lang != null).toList() ?? [];
    final i = await _panel('翻译', [
      '关闭翻译',
      for (final l in options) l.title ?? l.lang!,
    ], initial: 1 + options.indexWhere((l) => l.lang == ctr.currLang.value));
    if (i != null &&
        _activeVideo(id) &&
        identical(languages, ctr.languages.value) &&
        ctr.ownsPlayer) {
      ctr.setLanguage(i == 0 ? '' : options[i - 1].lang!);
    }
  }

  Future<void> _chapters() async {
    final source = (video!.bvid, video!.cid.value);
    final items = video!.viewPointList.toList();
    final selected = await _panel(
      '分段信息',
      [
        for (final item in items)
          '${DurationUtils.formatDuration(item.from ?? 0)}    ${item.title ?? '分段'}',
      ],
      initial: items.lastIndexWhere(
        (it) => (it.from ?? 0) <= player.position.value,
      ),
    );
    if (_activeVideo(source) && selected != null) {
      await player.seekTo(Duration(seconds: items[selected].from ?? 0));
      if (mounted) _show();
    }
  }

  Future<void> _chooseFolders(CommonIntroController ctr) async {
    if (panelOpen) return;
    final target = ctr.getFavRidType;
    _hide();
    _panelWidth = tvChoicePanelWidth;
    try {
      await tvChooseVideoFolders(
        context,
        target: target,
        load: ctr.queryVideoInFolder,
        current: () => mounted && ctr.getFavRidType == target,
        onSaved: (saved) {
          if (ctr.hasFav.value == saved) return;
          ctr.updateFavCount(saved ? 1 : -1);
          ctr.hasFav.value = saved;
        },
      );
    } finally {
      _panelWidth = null;
      if (mounted) _show();
    }
  }

  Future<void> _coin(UgcIntroController ctr) async {
    final target = ctr.interactionTarget;
    final id = (video!.bvid, video!.cid.value);
    bool active() =>
        _activeVideo(id) &&
        target == ctr.interactionTarget &&
        ctr.interactionKnown;
    final remaining =
        (ctr.videoDetail.value.copyright == 2 ? 1 : 2) - ctr.coinNum.value;
    if (remaining <= 0) {
      SmartDialog.showToast('该视频已投满');
      return;
    }
    final i = await _panel('选择投币数量', [
      '取消',
      '投 1 枚硬币',
      if (remaining >= 2) '投 2 枚硬币',
    ]);
    if (!active() || i == null || i == 0) return;
    final confirm = await _panel('将消耗 $i 枚硬币，投币后无法撤回', [
      '取消',
      '确认投币',
      if (!ctr.hasLike.value) '投币并点赞',
    ]);
    if (!active() || confirm == null || confirm == 0) return;
    final before = ctr.coinNum.value;
    await ctr.onPayCoin(i, confirm == 2);
    if (active() && intro == ctr && ctr.coinNum.value > before) {
      _celebrate(false);
    }
  }

  String? get _authorName => streaming
      ? live!.roomInfoH5.value?.anchorInfo?.baseInfo?.uname
      : intro?.videoDetail.value.owner?.name;

  void _quickFollow() =>
      _follow(streaming ? null : intro as UgcIntroController?);

  Future<void> _follow(UgcIntroController? ctr) async {
    if (!mounted ||
        _leaving ||
        _followBusy ||
        panelOpen ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _followBusy = true;
    try {
      await _changeFollow(ctr);
    } finally {
      _followBusy = false;
    }
  }

  Future<void> _changeFollow(UgcIntroController? ctr) async {
    final account = Accounts.mainSession;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    final mid = ctr?.videoDetail.value.owner?.mid ?? live?.ruid;
    if (mid == null || mid == Accounts.main.mid) {
      SmartDialog.showToast('无法关注该账号');
      return;
    }
    final source = player.sourceRevision;
    bool current() =>
        mounted &&
        !_leaving &&
        !panelOpen &&
        source == player.sourceRevision &&
        account == Accounts.mainSession &&
        ModalRoute.isCurrentOf(context) == true &&
        (ctr?.videoDetail.value.owner?.mid ?? live?.ruid) == mid;
    final result = await UserHttp.userRelation(mid);
    if (!current()) return;
    if (!result.isSuccess) {
      await result.toast();
      return;
    }
    final attr = result.data.attribute;
    if (!const {-10, 0, 1, 2, 6, 128}.contains(attr)) {
      SmartDialog.showToast('暂时无法确认关注状态，请重试');
      return;
    }
    if (attr == 128) {
      SmartDialog.showToast('该用户在黑名单中');
      return;
    }
    final followed = attr != 0;
    final label = followed ? '取消关注' : '关注';
    if (await _panel(_authorName ?? 'UP 主', ['返回', '确认$label']) != 1 ||
        !current()) {
      return;
    }
    final res = await VideoHttp.relationMod(
      mid: mid,
      act: followed ? 2 : 1,
      reSrc: 11,
    );
    if (res.isSuccess) {
      SmartDialog.showToast('$label成功');
      if (mounted &&
          account == Accounts.mainSession &&
          (ctr?.videoDetail.value.owner?.mid ?? live?.ruid) == mid) {
        ctr?.queryFollowStatus();
        if (streaming) liveFollow[mid] = !followed;
        _show();
      }
    } else {
      await res.toast();
    }
  }

  Future<void> _member() async {
    final ctr = intro;
    final mid = ctr is UgcIntroController
        ? ctr.videoDetail.value.owner?.mid
        : live?.ruid;
    if (mid == null) {
      SmartDialog.showToast('UP 主信息尚未加载');
      return;
    }
    if (_leaving || panelOpen || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final owner = Accounts.mainSession;
    // Route observers capture playing / paused and detach the old view.
    // Pausing here first would make an active video look manually paused.
    final anchor = _captureControls();
    await openTvMember(
      context,
      mid,
      onRelation: (act) {
        if (!mounted || owner != Accounts.mainSession || mid != _authorId) {
          return;
        }
        if (streaming) {
          liveFollow[mid] = act == 1;
        } else if (ctr is UgcIntroController) {
          ctr.queryFollowStatus();
        }
      },
    );
    if (!mounted || _leaving || mid != _authorId) return;
    _restoreControls(anchor);
  }

  Future<void> _download() async {
    if (panelOpen) return;
    _hide();
    _panelWidth = tvChoicePanelWidth;
    try {
      if (playing) await player.pause();
      if (!mounted) return;
      await chooseTvDownload(context, video!);
    } finally {
      _panelWidth = null;
      if (mounted) _show();
    }
  }

  Future<void> _sendDanmaku() async {
    if (panelOpen) return;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('发送弹幕需要先登录');
      return;
    }
    final cid = video?.cid.value, bvid = video?.bvid, room = live?.roomId;
    final owner = Accounts.main;
    final at = player.positionInMilliseconds;
    _hide();
    _panelWidth = tvChoicePanelWidth;
    try {
      if (!streaming && playing) await player.pause();
      if (!mounted) return;
      final msg = await tvInput(
        context,
        streaming ? '直播弹幕' : '发送弹幕 · ${markTime(at)}',
        maxLength: streaming ? 30 : 100,
        validate: (s) => s.isEmpty ? '请输入弹幕内容' : null,
      );
      if (!mounted || msg == null) return;
      const modes = [1, 5, 4];
      const modeLabels = ['滚动', '顶部', '底部'];
      const colors = <int?>[
        0xffffff,
        0xff7299,
        0x00aeec,
        0xffd700,
        0x00cc66,
        0xff3333,
        null, // Gradient messages use the colorful field instead of RGB.
      ];
      const colorLabels = [
        '白色',
        '粉色',
        '蓝色',
        '金色',
        '绿色',
        '红色',
        '会员渐变',
      ];
      int mode = 0, color = 0;
      while (true) {
        if (!mounted) return;
        final i = await chooseTv(context, msg, [
          '取消',
          if (!streaming) ...[
            '位置    ${modeLabels[mode]}',
            '颜色    ${colorLabels[color]}',
          ],
          '确认发送弹幕',
        ]);
        if (!mounted || i == null || i == 0) return;
        if (!streaming && i == 1) {
          mode =
              await chooseTv(context, '弹幕位置', modeLabels, initial: mode) ??
              mode;
        } else if (!streaming && i == 2) {
          color =
              await chooseTv(context, '弹幕颜色', colorLabels, initial: color) ??
              color;
        } else {
          if (!mounted ||
              !identical(owner, Accounts.main) ||
              video?.cid.value != cid ||
              video?.bvid != bvid ||
              live?.roomId != room) {
            return;
          }
          final isColorful = !streaming && colors[color] == null;
          final result = streaming
              ? await LiveHttp.sendLiveMsg(roomId: room!, msg: msg)
              : await DanmakuHttp.shootDanmaku(
                  oid: cid!,
                  bvid: bvid!,
                  msg: msg,
                  progress: at,
                  mode: modes[mode],
                  color: colors[color],
                  fontSize: 25,
                  colorful: isColorful,
                );
          if (result.isSuccess) {
            SmartDialog.showToast('弹幕已发送');
          } else if (isColorful &&
              result is http_state.Error &&
              result.code == 36718) {
            SmartDialog.showToast('当前账号不能发送会员渐变弹幕，请选择普通颜色');
            color = 0;
            continue;
          } else {
            await result.toast();
          }
          return;
        }
      }
    } finally {
      _panelWidth = null;
      if (mounted) _show();
    }
  }
}

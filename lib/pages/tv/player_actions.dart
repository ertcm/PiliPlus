part of 'player.dart';

extension _PlayerActions on TvPlayerState {
  String get _timerLabel {
    if (finishEpisode) return '播完本集关闭';
    final when = sleepUntil;
    if (when == null) return '关闭';
    return '${when.difference(DateTime.now()).inMinutes + 1} 分钟后';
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
        if (mounted && playing) {
          player.pause();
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
    final options = ctr.data.dash?.audio;
    if (options == null || options.isEmpty) return;
    final i = await _panel('音质', [
      for (final a in options) AudioQuality.fromCode(a.id).desc,
    ], initial: options.indexWhere((a) => a.id == ctr.currentAudioQa?.code));
    if (!mounted || i == null || options[i].id == ctr.currentAudioQa?.code) {
      return;
    }
    if (tvPref('tv.global', false)) {
      await GStorage.setting.putAll({
        SettingBoxKey.defaultAudioQa: options[i].id,
        SettingBoxKey.defaultAudioQaCellular: options[i].id,
      });
    }
    if (!mounted || video != ctr) return;
    player.cacheAudioQa = options[i].id;
    ctr
      ..currentAudioQa = AudioQuality.fromCode(options[i].id)
      ..updatePlayer();
    _show();
  }

  Future<void> _language() async {
    final ctr = video!;
    final options =
        ctr.languages.value?.where((l) => l.lang != null).toList() ?? [];
    final i = await _panel('翻译', [
      '关闭翻译',
      for (final l in options) l.title ?? l.lang!,
    ], initial: 1 + options.indexWhere((l) => l.lang == ctr.currLang.value));
    if (mounted && i != null) {
      ctr.setLanguage(i == 0 ? '' : options[i - 1].lang!);
    }
  }

  Future<void> _chapters() async {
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
    if (mounted && selected != null) {
      await player.seekTo(Duration(seconds: items[selected].from ?? 0));
      if (mounted) _show();
    }
  }

  Future<void> _chooseFolders(CommonIntroController ctr) async {
    if (panelOpen) return;
    final user = Accounts.main.mid;
    final target = ctr.getFavRidType;
    bool valid() =>
        mounted && Accounts.main.mid == user && ctr.getFavRidType == target;
    _hide();
    panelOpen = true;
    try {
      final response = await ctr.queryVideoInFolder();
      if (!valid()) return;
      if (!response.isSuccess) {
        await response.toast();
        return;
      }
      final list = [...?response.data.list];
      final before = {
        for (final f in list)
          if (f.favState == 1) f.id,
      };
      final checked = before.toSet();
      var cursor = 0;
      while (valid()) {
        if (!mounted) return;
        final selected = await chooseTv(context, '选择收藏夹 · 可多选', [
          '保存选择    ${checked.length} 个',
          for (final f in list)
            '${checked.contains(f.id) ? '已选  ·  ' : '未选  ·  '}${f.title}',
          '新建收藏夹',
        ], initial: cursor);
        if (selected == null || !valid()) return;
        if (selected == 0) {
          final add = checked.difference(before),
              del = before.difference(checked);
          if (add.isEmpty && del.isEmpty) return;
          if (!mounted) return;
          if (await chooseTv(
                    context,
                    '添加到 ${add.length} 个，移出 ${del.length} 个',
                    ['取消', '保存收藏变更'],
                  ) !=
                  1 ||
              !valid()) {
            return;
          }
          final result = await FavHttp.favVideo(
            resources: '${target.$1}:${target.$2}',
            addIds: add.join(','),
            delIds: del.join(','),
          );
          if (!result.isSuccess) {
            await result.toast();
            return;
          }
          if (valid() && ctr.hasFav.value != checked.isNotEmpty) {
            ctr.updateFavCount(checked.isEmpty ? -1 : 1);
            ctr.hasFav.value = checked.isNotEmpty;
          }
          SmartDialog.showToast('收藏已更新');
          return;
        }
        cursor = selected;
        if (selected <= list.length) {
          final id = list[selected - 1].id;
          if (!checked.remove(id)) checked.add(id);
          continue;
        }
        if (!mounted) return;
        final name = await tvInput(
          context,
          '新建收藏夹',
          maxLength: 20,
          validate: (s) => s.trim().isEmpty ? '请输入名称' : null,
        );
        if (name == null || !mounted) continue;
        final privacy = await chooseTv(context, '创建「$name」', [
          '取消',
          '创建私密收藏夹',
          '创建公开收藏夹',
        ]);
        if (privacy == null || privacy == 0 || !valid()) continue;
        final created = await FavHttp.addOrEditFolder(
          isAdd: true,
          title: name.trim(),
          privacy: privacy == 1 ? 1 : 0,
          cover: '',
          intro: '',
        );
        if (!created.isSuccess) {
          await created.toast();
          continue;
        }
        list.add(created.data);
        checked.add(created.data.id);
        cursor = 0;
      }
    } catch (_) {
      SmartDialog.showToast('未能更新收藏夹，请稍后重试');
    } finally {
      panelOpen = false;
      if (mounted) _show();
    }
  }

  Future<void> _coin(UgcIntroController ctr) async {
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
    if (!mounted || i == null || i == 0) return;
    final confirm = await _panel('将消耗 $i 枚硬币，投币后无法撤回', [
      '取消',
      '确认投币',
      if (!ctr.hasLike.value) '投币并点赞',
    ]);
    if (!mounted || confirm == null || confirm == 0) return;
    final before = ctr.coinNum.value;
    await ctr.onPayCoin(i, confirm == 2);
    if (mounted && intro == ctr && ctr.coinNum.value > before) {
      _celebrate(false);
    }
  }

  String? get _authorName => streaming
      ? live!.roomInfoH5.value?.anchorInfo?.baseInfo?.uname
      : intro?.videoDetail.value.owner?.name;

  void _quickFollow() =>
      _follow(streaming ? null : intro as UgcIntroController?);

  Future<void> _follow(UgcIntroController? ctr) async {
    final account = Accounts.main.mid;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    final mid = ctr?.videoDetail.value.owner?.mid ?? live?.ruid;
    if (mid == null || mid == Accounts.main.mid) {
      SmartDialog.showToast('无法关注该账号');
      return;
    }
    final result = await UserHttp.userRelation(mid);
    if (!mounted) return;
    if (!result.isSuccess) {
      await result.toast();
      return;
    }
    final attr = result.data.attribute ?? 0;
    if (attr == 128) {
      SmartDialog.showToast('该用户在黑名单中');
      return;
    }
    final followed = attr != 0;
    final label = followed ? '取消关注' : '关注';
    if (await _panel(_authorName ?? 'UP 主', ['返回', '确认$label']) != 1 ||
        !mounted ||
        account != Accounts.main.mid ||
        (ctr?.videoDetail.value.owner?.mid ?? live?.ruid) != mid) {
      return;
    }
    final res = await VideoHttp.relationMod(
      mid: mid,
      act: followed ? 2 : 1,
      reSrc: 11,
    );
    if (res.isSuccess) {
      SmartDialog.showToast('$label成功');
      if (mounted) {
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
    if (playing) await player.pause();
    if (mounted) await openTvMember(context, mid);
  }

  Future<void> _download() async {
    if (panelOpen) return;
    _hide();
    panelOpen = true;
    try {
      if (playing) await player.pause();
      if (!mounted) return;
      await chooseTvDownload(context, video!);
    } finally {
      panelOpen = false;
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
    final at = player.positionInMilliseconds;
    _hide();
    panelOpen = true;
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
      const colors = [
        0xffffff,
        0xff7299,
        0x00aeec,
        0xffd700,
        0x00cc66,
        0xff3333,
      ];
      const colorLabels = ['白色', '粉色', '蓝色', '金色', '绿色', '红色'];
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
          if (video?.cid.value != cid || live?.roomId != room) return;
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
                );
          if (result.isSuccess) {
            SmartDialog.showToast('弹幕已发送');
          } else {
            await result.toast();
          }
          return;
        }
      }
    } finally {
      panelOpen = false;
      if (mounted) _show();
    }
  }
}

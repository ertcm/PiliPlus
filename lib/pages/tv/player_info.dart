part of 'player.dart';

extension _Inspection on TvPlayerState {
  Future<void> _reviews(PgcIntroController ctr) async {
    final show = ctr.pgcItem;
    if (show.mediaId == null) {
      SmartDialog.showToast('该作品暂无点评');
      return;
    }
    await tvReviews(
      context,
      show.mediaId!,
      show.title ?? _title,
      show.rating?.score,
    );
  }

  Future<void> _relations(PgcIntroController ctr) async {
    final source = (video!.bvid, video!.cid.value);
    final shows = ctr.pgcItem.seasons ?? [];
    if (shows.length < 2) {
      SmartDialog.showToast('暂无关联系列');
      return;
    }
    final i = await _panel('关联系列', [
      for (final s in shows)
        '${s.seasonId == ctr.seasonId ? "正在播放    " : ""}${s.seasonTitle ?? s.seasonId}',
    ]);
    if (!mounted ||
        i == null ||
        !_activeVideo(source) ||
        shows[i].seasonId == null ||
        shows[i].seasonId == ctr.seasonId) {
      return;
    }
    if (playing) await player.pause();
    if (_activeVideo(source)) {
      await PageUtils.viewPgc(
        seasonId: shows[i].seasonId,
        current: () => _activeVideo(source),
      );
    }
  }

  Future<void> _triple(CommonIntroController ctr) async {
    final id = (video!.bvid, video!.cid.value), owner = Accounts.mainSession;
    bool complete() => ctr.hasCoin && ctr.hasLike.value && ctr.hasFav.value;
    if (complete()) {
      SmartDialog.showToast('已三连');
      return;
    }
    final maxCoins = ctr.copyright == 2 ? 1 : 2;
    if (await _panel('三连会点赞、投币和收藏，最多消耗 $maxCoins 枚硬币', ['取消', '确认三连']) != 1 ||
        !mounted ||
        !_activeVideo(id) ||
        owner != Accounts.mainSession ||
        !ctr.interactionKnown) {
      return;
    }
    if (ctr is PgcIntroController) {
      await ctr.actionTriple();
    } else if (ctr is UgcIntroController) {
      await ctr.actionTriple();
    }
    if (_activeVideo(id) && owner == Accounts.mainSession && complete()) {
      _celebrate(true);
    }
  }

  void _celebrate(bool triple) {
    final accent = tvAccent(context);
    late final OverlayEntry overlay;
    overlay = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1150),
            onEnd: () {
              overlay
                ..remove()
                ..dispose();
            },
            builder: (_, t, child) => Opacity(
              opacity: (1 - (t - .72).clamp(0, .28) / .28).clamp(0, 1),
              child: Transform.translate(
                offset: Offset(0, 15 - 45 * t),
                child: Transform.scale(
                  scale: Curves.easeOutBack.transform((t * 3).clamp(0, 1)),
                  child: child,
                ),
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(42),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (triple) Icon(Icons.thumb_up, color: accent, size: 30),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Icon(
                        Icons.monetization_on,
                        color: Colors.amber,
                        size: 38,
                      ),
                    ),
                    if (triple)
                      Icon(Icons.star_rounded, color: accent, size: 36),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(overlay);
  }

  Future<void> _subscribe(UgcIntroController ctr) => tvGuard(() async {
    final info = ctr.videoDetail.value,
        id = info.seasonId!,
        owner = Accounts.main.mid,
        session = Accounts.mainSession;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    final source = (video!.bvid, video!.cid.value);
    bool current() =>
        _activeVideo(source) &&
        session == Accounts.mainSession &&
        ctr.videoDetail.value.seasonId == id;
    final fav = (await VideoHttp.videoRelation(bvid: ctr.bvid))
        .dataOrNull
        ?.seasonFav;
    if (!mounted || !current()) return;
    if (fav == null) {
      SmartDialog.showToast('无法确认合集订阅状态，请稍后重试');
      return;
    }
    if (await tvWrite(
      context,
      fav ? '取消订阅' : '订阅合集',
      info.ugcSeason?.title ?? info.title ?? _title,
      () => FavHttp.seasonFav(isFav: fav, seasonId: id),
      owner: owner,
      current: current,
    )) {
      ctr.seasonFavState[id] = !fav;
    }
  });
  Future<void> _liveRules() => tvGuard(() async {
    final owner = Accounts.main.mid,
        session = Accounts.mainSession,
        room = live!;
    final id = room.roomId;
    bool current() =>
        mounted &&
        room == live &&
        room.roomId == id &&
        session == Accounts.mainSession &&
        Accounts.main.isLogin;
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请先登录');
      return;
    }
    while (current()) {
      final shield = (await LiveHttp.getLiveInfoByUser(room.roomId))
          .data
          .shieldInfo;
      final words = shield?.keywordList ?? [],
          users = shield?.shieldUserList ?? [];
      if (!mounted || !current()) return;
      room.updateBlockRules(words, users.map((e) => e.uid));
      final i = await _panel('直播弹幕屏蔽', [
        '添加关键词',
        '添加用户 UID',
        for (final key in words) '移除关键词    $key',
        for (final v in users) '取消屏蔽    ${v.uname} · ${v.uid}',
      ]);
      if (i == null || !mounted || !current()) return;
      final add = i < 2, keyword = i == 0 || i >= 2 && i < words.length + 2;
      final value = add
          ? await tvInput(
              context,
              keyword ? '添加关键词' : '添加用户 UID',
              validate: (s) =>
                  s.trim().isEmpty || !keyword && (int.tryParse(s) ?? 0) < 1
                  ? '请输入有效内容'
                  : null,
            )
          : keyword
          ? words[i - 2]
          : users[i - 2 - words.length].uid.toString();
      if (!mounted || !current()) return;
      if (value == null) continue;
      await tvWrite(
        context,
        add ? '添加直播屏蔽' : '移除直播屏蔽',
        '${keyword ? "关键词" : "UID"}    $value',
        () => keyword
            ? (add
                  ? LiveHttp.addShieldKeyword(keyword: value)
                  : LiveHttp.delShieldKeyword(keyword: value))
            : LiveHttp.liveShieldUser(
                uid: value,
                roomid: id,
                type: add ? 1 : 0,
              ),
        owner: owner,
        current: current,
      );
    }
  });
  Future<void> _info() async {
    final data = player.videoPlayerController?.state;
    final ctr = video;
    final width = data?.width, height = data?.height;
    final lines = [
      _title,
      if (ctr != null) '${ctr.bvid}    CID ${ctr.cid.value}',
      if (live != null) '直播间    ${live!.roomId}',
      '',
      if (width != null && height != null && width > 0 && height > 0)
        '分辨率    $width × $height',
      if (ctr != null && ctr.isFileSource) ...[
        '来源    离线缓存    ${(ctr.entry.totalBytes / 1048576).toStringAsFixed(1)} MB',
        '画质    ${ctr.entry.qualityPithyDescription}',
        if (ctr.entry.audioQuality case final quality?)
          '音质    ${AudioQuality.fromCode(quality).desc}',
        '播放速度    ${player.playbackSpeed} ×',
      ] else
        '画质    ${ctr?.currentVideoQa.value?.shortDesc ?? live?.currentQn.value?.desc ?? "默认"}',
      if (ctr != null &&
          !ctr.isFileSource &&
          player.dataStatus.value == .loaded) ...[
        '视频编码    ${ctr.firstVideo.codecs ?? "—"}',
        '帧率    ${ctr.firstVideo.frameRate ?? "—"}',
        if ((ctr.firstVideo.bandWidth ?? 0) > 0)
          '视频码率    ${(ctr.firstVideo.bandWidth! / 1000000).toStringAsFixed(2)} Mbps',
        '音质    ${ctr.currentAudioQa?.desc ?? "默认"}',
        '播放速度    ${player.playbackSpeed} ×',
      ],
      ..._metrics(),
      if (player.videoPlayerController
          case TvMedia3(:final metrics, :final lastRecovery)
          when ctr != null &&
              !ctr.isFileSource &&
              metrics.containsKey('frameMs')) ...[
        if ((metrics['audioHost'] as String?)?.isNotEmpty == true)
          '音频 CDN    ${metrics['audioHost']}',
        '视频 / 音频    ${(metrics['videoBps'] / 1024).round()} / ${(metrics['audioBps'] / 1024).round()} KB/s',
        '首字节（视频 / 音频）    ${metrics['videoMs'] == -1 ? '—' : metrics['videoMs']} / ${metrics['audioMs'] == -1 ? '—' : metrics['audioMs']} ms',
        '首帧    ${metrics['frameMs'] == -1 ? '等待中' : "${metrics['frameMs']} ms"}    换线 ${metrics['switches']} 次',
        '读取缓存    ${(metrics['cacheBytes'] / 1048576).toStringAsFixed(1)} MB',
        if (lastRecovery != null) '上次恢复    $lastRecovery',
        if (metrics['videoError'] != '') '视频线路异常    ${metrics['videoError']}',
        if (metrics['audioError'] != '') '音频线路异常    ${metrics['audioError']}',
      ],
      if (player.videoPlayerController case TvMedia3(decoderRetried: true))
        '本次播放遇到解码异常，已自动重试一次。',
      if (player.videoPlayerController case TvMedia3(avcCompatibility: true))
        '本机 AVC 软解易花屏，已用兼容硬解。若仍异常，可在音视频设置中选择「mpv · 兼容软解」。',
      if (player.videoPlayerController is NativePlayer)
        '硬解模式    ${player.hwdec ?? "关闭"}',
      if (data != null)
        '已缓冲至    ${DurationUtils.formatDuration(data.buffer.inSeconds)}',
    ];
    await _read('播放信息', lines.join('\n'));
  }

  Future<void> _online() => tvGuard(() async {
    final v = video!;
    final id = (v.bvid, v.cid.value);
    final r = await VideoHttp.onlineTotal(
      bvid: v.bvid,
      aid: v.aid,
      cid: v.cid.value,
    );
    if (!_activeVideo(id)) return;
    if (r.isSuccess) {
      await _read('在线人数', '${r.data} 人正在观看\n\n$_title');
    } else {
      await r.toast();
    }
  });
  Future<void> _ai() => tvGuard(() async {
    final ctr = intro;
    if (ctr is! UgcIntroController) return;
    final id = (video!.bvid, video!.cid.value);
    if (ctr.aiConclusionResult == null) await ctr.aiConclusion();
    if (!mounted || !_activeVideo(id)) return;
    final ai = ctr.aiConclusionResult;
    if (ai == null) return;
    final parts = <({String title, int time})>[
      for (final section in ai.outline ?? [])
        for (final point in section.partOutline ?? [])
          if (point.timestamp != null)
            (
              title: '${section.title ?? ""}  ${point.content ?? ""}',
              time: point.timestamp!,
            ),
    ];
    final summary = [
      ai.summary ?? '暂无摘要',
      for (final s in ai.outline ?? [])
        if (s.title != null) '· ${s.title}',
    ].join('\n\n');
    final action = await showDialog<int>(
      context: context,
      builder: (_) => TvCommentReader(
        title: 'AI 总结',
        content: summary,
        note: '由 AI 生成，仅供参考',
        actions: ['返回', if (parts.isNotEmpty) '分段跳转'],
      ),
    );
    if (action != 1 || !_activeVideo(id)) return;
    final i = await _panel('分段跳转', [
      for (final p in parts)
        '${DurationUtils.formatDuration(p.time)}   ${p.title}',
    ]);
    if (i != null && _activeVideo(id)) {
      await player.seekTo(Duration(seconds: parts[i].time));
      if (mounted) _show();
    }
  });
  Future<void> _tags() => tvGuard(() async {
    final source = video!;
    final id = (source.bvid, source.cid.value);
    final result = await UserHttp.videoTags(bvid: id.$1, cid: id.$2);
    if (!_activeVideo(id)) return;
    final tags = <String>{
      for (final e in result.dataOrNull ?? [])
        if (e.tagName?.isNotEmpty == true) e.tagName!,
    }.toList();
    if (tags.isEmpty) {
      SmartDialog.showToast('暂无视频 TAG');
      return;
    }
    final i = await _panel('视频 TAG', tags);
    if (!mounted || i == null || !_activeVideo(id)) return;
    await openTvTag(context, tags[i]);
  });
  Future<void> _dmList() => tvGuard(() async {
    final id = (video!.bvid, video!.cid.value);
    final segments = player.danmakuSegments;
    if (segments == null || segments.cid != id.$2 || player.cid != id.$2) {
      SmartDialog.showToast('请待视频载入后再打开弹幕列表');
      return;
    }
    final count = ((player.durationInMilliseconds + 359999) ~/ 360000).clamp(
      1,
      10000,
    );
    var current = (player.position.value ~/ 360).clamp(0, count - 1);
    while (_activeVideo(id)) {
      if (count > 1) {
        final i = await _panel('弹幕列表 · 选择时段', [
          for (int n = 0; n < count; n++)
            '${DurationUtils.formatDuration(n * 360)}   —   ${DurationUtils.formatDuration(math.min(player.duration.value, (n + 1) * 360))}',
        ], initial: current);
        if (i == null || !_activeVideo(id)) return;
        current = i;
      }
      final result = await segments.load(current, manual: true);
      if (!_activeVideo(id) || !identical(segments, player.danmakuSegments)) {
        return;
      }
      if (result == null) {
        SmartDialog.showToast(
          video!.isFileSource ? '本集未缓存弹幕，可在离线缓存中更新' : '弹幕加载失败，请重试',
        );
        return;
      }
      final rows = result.rows.where((e) => e.mode <= 6).toList()
        ..sort((a, b) => a.progress.compareTo(b.progress));
      if (rows.isEmpty) {
        SmartDialog.showToast('此时段暂无弹幕');
        if (count == 1) return;
        continue;
      }
      final now = player.positionInMilliseconds;
      final near = rows.indexWhere((r) => r.progress >= now);
      final highlight = tvPref('tv.highLike', true);
      final jumps = <TvChoiceJump>[];
      if (rows.length > 30) {
        // Many popular clips have thousands of messages per minute. Index
        // non-empty ten-second groups and expand only the visible labels.
        for (int start = 0; start < rows.length;) {
          final group = rows[start].progress ~/ 10000;
          int end = start + 1;
          while (end < rows.length && rows[end].progress ~/ 10000 == group) {
            end++;
          }
          jumps.add((
            index: start,
            title:
                '${DurationUtils.formatDuration(group * 10)}    ·    ${end - start} 条弹幕',
          ));
          start = end;
        }
      }
      final i = await _indexedPanel(
        '弹幕列表 · 确认跳转',
        rows.length,
        (index) {
          final e = rows[index];
          return '${DurationUtils.formatDuration(e.progress ~/ 1000)}   ${tvDanmakuText(e.content, e.attr, highlight)}';
        },
        initial: near < 0 ? rows.length - 1 : near,
        jumps: jumps,
      );
      if (!_activeVideo(id) ||
          !identical(segments, player.danmakuSegments) ||
          player.cid != id.$2) {
        return;
      }
      if (i != null) {
        await player.seekTo(Duration(milliseconds: rows[i].progress));
        if (mounted) _show();
        return;
      }
      if (count == 1) return;
    }
  });
}

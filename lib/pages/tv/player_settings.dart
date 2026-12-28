part of 'player.dart';

extension _PlayerSettings on TvPlayerState {
  List<TvPlaybackItem> _settingsItems() {
    final local = video?.isFileSource == true;
    final core = player.videoPlayerController;
    final qa = video?.currentVideoQa.value;
    final codec = streaming
        ? _liveCodecLabel
        : local || qa == null || video!.data.dash?.video?.isNotEmpty != true
        ? null
        : video!.currentDecodeFormats.name;
    String flag(bool v) => v ? '开' : '关';
    TvPlaybackItem links(
      String title,
      List<(String, TvPlaybackAction)> actions,
    ) => TvPlaybackItem.group(title, [
      for (final (name, action) in actions)
        TvPlaybackItem(name, action, resume: false),
    ]);
    return [
      if (!local)
        TvPlaybackItem(
          '画质',
          _quality,
          value: qa?.shortDesc ?? live?.currentQn.value?.desc ?? '自动',
        ),
      if (!local && video?.currentAudioQa != null)
        TvPlaybackItem('音质', _audio, value: video!.currentAudioQa!.desc),
      if (codec != null)
        TvPlaybackItem(
          '视频编码',
          streaming ? _liveCodec : _videoCodec,
          value: codec,
        ),
      if (core is TvMedia3 && core.hasSource)
        TvPlaybackItem(
          '解码器',
          () => _decoderMode(core),
          value: core.decoderChoiceLabel,
        )
      else if (core is NativePlayer)
        TvPlaybackItem(
          '解码器',
          () => _mpvDecoder(core),
          value: player.tvSoftwareSession ? '兼容软解' : _mpvMode.label,
        ),
      if (!streaming) ...[
        TvPlaybackItem('倍速', _speed, value: '${player.playbackSpeed} ×'),
        TvPlaybackItem('播放顺序', _repeat, value: player.playRepeat.label),
        TvPlaybackItem(
          '播完自动下一集',
          () => player.setPlayRepeat(
            player.playRepeat.advancesEpisode
                ? PlayRepeat.pause
                : PlayRepeat.listOrder,
          ),
          value: flag(player.playRepeat.advancesEpisode),
        ),
        TvPlaybackItem.group('字幕设置', _captionItems(), value: _captionLabel),
      ],
      TvPlaybackItem(
        '弹幕设置',
        _danmakuSettings,
        value: flag(player.enableShowDanmakuAdaptive.value),
      ),
      if (core is TvMedia3 && core.hasSource)
        TvPlaybackItem('音频平衡', () async {
          final generation = core.sourceGeneration;
          final i = await _panel(
            '音频平衡',
            tvBalanceLevels,
            initial: core.balance,
          );
          if (i == null ||
              !mounted ||
              _leaving ||
              core.sourceGeneration != generation ||
              !core.hasSource) {
            return;
          }
          await core.setBalance(i);
          if (tvPref('tv.global', false) && core.balance == i) {
            await GStorage.setting.put('tv.balance', i);
          }
        }, value: tvBalanceLevels[core.balance]),
      if (!streaming)
        TvPlaybackItem(
          '底部进度条展示',
          _progressOptions,
          value: bottomProgress.label,
        ),
      TvPlaybackItem('常驻时钟', () async {
        showClock = !showClock;
        await GStorage.setting.put('tv.clock', showClock);
      }, value: flag(showClock)),
      TvPlaybackItem(
        '播放器内核',
        _engineChoice,
        value:
            (core is TvMedia3) == tvUsesExo &&
                (core is! NativePlayer ||
                    player.tvSoftwareSession == tvMpv.forceSoftware)
            ? tvMpv.engineLabel
            : '下次 · ${tvMpv.engineLabel}',
      ),
      TvPlaybackItem('调试信息', () async {
        await GStorage.setting.put('tv.stats', !tvPref('tv.stats', false));
      }, value: flag(tvPref('tv.stats', false))),
      TvPlaybackItem('播放信息', _info),
      TvPlaybackItem('画面比例', _fit, value: player.videoFit.value.desc),
      TvPlaybackItem('定时关闭', _sleep, value: _timerLabel),
      TvPlaybackItem.group('更多设置', [
        if (streaming)
          TvPlaybackItem('直播高码率', () async {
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
          }, value: flag(live!.highRate)),

        if (!streaming && video!.languages.value?.isNotEmpty == true)
          TvPlaybackItem('翻译', _language),
        if (!streaming && core is NativePlayer)
          TvPlaybackItem(
            '超分辨率',
            _superResolution,
            value: player.superResolutionType.value.label,
          ),
        if (!local)
          TvPlaybackItem('在线人数常驻', () async {
            showOnline = !showOnline;
            await GStorage.setting.put('tv.online', showOnline);
          }, value: flag(showOnline)),
        if (!streaming && !local) ...[
          TvPlaybackItem('在线人数', _online),
          TvPlaybackItem(
            '滑动跳转预览视频缩略图',
            _togglePreview,
            value: flag(previewEnabled),
          ),
          TvPlaybackItem(
            '高能进度条',
            _toggleDmChart,
            value: flag(player.showDmChart),
          ),
        ],
      ]),
      links('弹幕互动', [
        if (!local) ('发弹幕', _sendDanmaku),
        if (streaming) ...[
          ('直播弹幕屏蔽', _liveRules),
          ('醒目留言', _superChats),
        ] else
          ('弹幕列表', _dmList),
      ]),
      if (!streaming)
        links('选集', [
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
          if (video!.viewPointList.isNotEmpty) ('分段信息', _chapters),
          if (hasBlocks) ('片段信息', _segments),
          if (video!.isBlock &&
              player.enableSponsorBlock &&
              !video!.isFileSource)
            ('提交片段', () => _segments(submit: true)),
          if (_hasStory) ('互动视频', _story),
        ]),
      if (!streaming)
        links('详情', [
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
        ]),
      links('互动', [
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
      ]),

      if (!streaming && !local)
        TvPlaybackItem('离线缓存', _download, resume: false),
      TvPlaybackItem('重新加载', _retry, resume: false),
    ];
  }

  Future<void> _engineChoice() async {
    if (tvActiveNetwork.media || tvActiveNetwork.ipv4 || !tvMpv.available) {
      SmartDialog.showToast(
        tvActiveNetwork.media
            ? '启用播放代理时仅支持 ExoPlayer'
            : tvActiveNetwork.ipv4
            ? '仅使用 IPv4 时仅支持 ExoPlayer'
            : 'mpv 未能加载，当前仅支持 ExoPlayer',
      );
      return;
    }
    final i = await _panel(
      '播放器内核 · 下次打开生效',
      tvEngineLabels,
      initial: tvPreferredEngine,
    );
    if (i == null || !mounted || _leaving || i == tvPreferredEngine) return;
    if (i != tvDefaultEngine && !tvMpv.ensureLoaded()) {
      SmartDialog.showToast('无法加载 mpv，将继续使用 ExoPlayer');
      return;
    }
    await GStorage.setting.put('tv.engine', i);
    SmartDialog.showToast('下次打开播放器时使用 ${tvEngineLabels[i]}');
  }

  TvDecoderMode get _mpvMode => player.hwdec == null
      ? .software
      : player.hwdec == HwDecType.mediacodecCopy.hwdec
      ? .compatible
      : .hardware;

  Future<void> _mpvDecoder(NativePlayer core) async {
    if (player.tvSoftwareSession) {
      SmartDialog.showToast('兼容软解内核固定使用软解，请先切换播放器内核');
      return;
    }
    final source = player.dataSource;
    bool current() =>
        mounted &&
        !_leaving &&
        !switching &&
        identical(player.videoPlayerController, core) &&
        identical(player.dataSource, source);
    final i = await _panel('解码器 · 本次播放', [
      for (final m in TvDecoderMode.values) m.label,
    ], initial: _mpvMode.index);
    if (i == null || !current() || i == _mpvMode.index) return;
    final value = switch (TvDecoderMode.values[i]) {
      .software => HwDecType.no.hwdec,
      .compatible => HwDecType.mediacodecCopy.hwdec,
      .hardware => HwDecType.kHwdec,
    };
    try {
      core.setProperty('hwdec', value);
      if (!current()) return;
      player.hwdec = value == HwDecType.no.hwdec ? null : value;
      if (!streaming) await player.setShader();
    } catch (_) {
      if (current()) SmartDialog.showToast('当前内核无法切换解码模式');
    }
  }

  Future<void> _videoCodec() async {
    final ctr = video!;
    final qa = ctr.currentVideoQa.value;
    if (qa == null || ctr.isFileSource) return;
    final source = ctr.data;
    final id = (ctr.bvid, ctr.cid.value);
    final tracks = source.dash?.video;
    if (tracks == null) return;
    final codes = [
      for (final format in VideoDecodeFormatType.values.reversed)
        if (tracks.any(
          (v) =>
              v.id == qa.code && format.codes.any((v.codecs ?? '').startsWith),
        ))
          format,
    ];
    if (codes.isEmpty) {
      SmartDialog.showToast('当前画质没有可选编码');
      return;
    }
    final index = await _panel('视频编码 · ${qa.shortDesc}', [
      for (final c in codes) c.name,
    ], initial: codes.indexOf(ctr.currentDecodeFormats));
    if (index == null ||
        !_activeVideo(id) ||
        ctr.isQuerying ||
        !ctr.ownsPlayer ||
        !identical(ctr.data, source) ||
        ctr.currentVideoQa.value != qa ||
        codes[index] == ctr.currentDecodeFormats) {
      return;
    }
    final selected = codes[index];
    final order = {
      selected,
      ...ctr.preferCodecs,
      ...VideoDecodeFormatType.values,
    }.toList();
    ctr
      ..preferCodecs = order
      ..currentDecodeFormats = selected;
    await ctr.updatePlayer();
    if (!_activeVideo(id) ||
        !ctr.ownsPlayer ||
        !identical(ctr.data, source) ||
        failed) {
      return;
    }
    if (tvPref('tv.global', false)) {
      final names = [for (final format in order) format.name];
      await GStorage.setting.putAll({
        SettingBoxKey.preferCodecs: names,
        SettingBoxKey.preferCodecsCellular: names,
      });
    }
  }

  String? get _liveCodecLabel {
    final room = live!;
    return room.stream
        .elementAtOrNull(room.streamIndex)
        ?.format
        .elementAtOrNull(room.formatIndex)
        ?.codec
        .elementAtOrNull(room.codecIndex)
        ?.codecName
        ?.toUpperCase();
  }

  Future<void> _liveCodec() async {
    final room = live!;
    final id = room.roomId;
    final streams = room.stream;
    final qa = room.currentQn.value;
    final options = [
      for (final (i, s) in streams.indexed)
        for (final (j, f) in s.format.indexed)
          for (final (k, c) in f.codec.indexed)
            if (c.urlInfo.isNotEmpty &&
                c.currentQn.code == qa?.code &&
                c.codecName != null)
              (
                (i, j, k),
                '${c.codecName!.toUpperCase()} · ${f.formatName ?? s.protocolName ?? "直播"}${c.bitrate > 0 ? " · ${c.bitrate} kbps" : ""}',
              ),
    ];
    if (options.isEmpty) {
      SmartDialog.showToast('暂无可选编码');
      return;
    }
    final current = (room.streamIndex, room.formatIndex, room.codecIndex);
    final choice = await _panel('视频编码 · 直播', [
      for (final option in options) option.$2,
    ], initial: options.indexWhere((item) => item.$1 == current));
    if (choice == null ||
        !mounted ||
        _leaving ||
        room != live ||
        room.isClosed ||
        room.tvCovered ||
        id != room.roomId ||
        !identical(streams, room.stream) ||
        qa != room.currentQn.value ||
        current == options[choice].$1) {
      return;
    }
    final (i, j, k) = options[choice].$1;
    await room.initLiveUrl(
      autoplay: player.tvPlayAfterChange,
      streamIndex: i,
      formatIndex: j,
      codecIndex: k,
    );
  }

  String get _captionLabel {
    final ctr = video!;
    final idx = ctr.vttSubtitlesIndex.value;
    if (idx <= 0) return '关';
    final track = ctr.subtitles.elementAtOrNull(idx - 1);
    return track?.lanDoc ?? track?.lan ?? '开';
  }

  List<TvPlaybackItem> _captionItems() {
    final core = player.videoPlayerController;
    TvPlaybackItem option<T>(
      String name,
      T current,
      List<T> values,
      String Function(T) label,
      void Function(T) apply,
    ) {
      return TvPlaybackItem(name, () async {
        final id = (video!.bvid, video!.cid.value);
        final options = values.contains(current)
            ? values
            : [current, ...values];
        final i = await _panel(
          name,
          options.map(label).toList(),
          initial: options.indexOf(current),
        );
        if (i == null ||
            !_activeVideo(id) ||
            !video!.ownsPlayer ||
            !identical(core, player.videoPlayerController)) {
          return;
        }
        apply(options[i]);
        player.updateSubtitleStyle();
        if (tvPref('tv.global', false)) player.putSubtitleSettings();
      }, value: label(current));
    }

    return [
      TvPlaybackItem('字幕轨道', _subtitles, value: _captionLabel),
      option<double>(
        '字体大小',
        player.subtitleFontScaleFS,
        [.8, 1, 1.2, 1.5, 1.8, 2, 2.5],
        (v) => '$v ×',
        (v) => player.subtitleFontScale = player.subtitleFontScaleFS = v,
      ),
      option<int>(
        '字体粗细',
        player.subtitleFontWeight,
        List.generate(9, (i) => i),
        (v) => '${v + 1}',
        (v) => player.subtitleFontWeight = v,
      ),
      option<double>(
        '背景不透明度',
        player.subtitleBgOpacity,
        [0, .25, .5, .67, .75, 1],
        (v) => '${(v * 100).round()}%',
        (v) => player.subtitleBgOpacity = v,
      ),
      option<int>(
        '底部边距',
        player.subtitlePaddingB,
        [8, 16, 24, 32, 48, 64, 96],
        (v) => '$v',
        (v) => player.subtitlePaddingB = v,
      ),
      if (core is TvMedia3)
        option<int>(
          '字幕时间偏移',
          core.subtitleDelayMs,
          [for (var i = -20; i <= 20; i++) i * 250],
          (v) => v == 0 ? '同步' : '${v > 0 ? "延后" : "提前"} ${v.abs() / 1000} 秒',
          (v) => core.subtitleDelayMs = v,
        ),
    ];
  }
}

part of 'home.dart';

typedef _Option = ({String label, String value, VoidCallback action});

extension _Settings on _TvHomeState {
  void _jump(Channel target, int index) {
    _selectChannel(target.index, enter: true, jumpTo: index);
  }

  Future<void> _quickMenu() async {
    final item =
        !settings &&
            (area == _Area.content || _historyFocused) &&
            feed.items.isNotEmpty
        ? feed.items[index]
        : null;
    final actions = <(String, VoidCallback)>[
      if (_custom) ('自定义页内容', _editCustom),
      if (search && keyword.isNotEmpty && !_custom && !TvPrivacy.active)
        ('固定到自定义页', () => _pinSearch(current: true)),
      if (channel == Channel.live)
        (
          '直播分区',
          () {
            area = _Area.filters;
            if (_custom) {
              _jump(Channel.live, 2);
            } else {
              _selectTab(2);
            }
          },
        ),
      if (_liveChannels) ('编辑我的分区', _editAreas),
      if (dynamicFeed) ('发布动态', _postDynamic),
      for (final entry in _historyActions(item).entries)
        (entry.key, entry.value),
      for (final entry in _libraryActions(item).entries)
        (entry.key, entry.value),
      if (item != null)
        for (final action in _queueActions(item))
          (action, () => _startQueue(item, action)),
      if (item?.hasSeries == true) (item!.series!, () => _series(item)),
      if (seriesShelf && Accounts.main.isLogin)
        ('筛选    ${tvWatchStates[feed.watchStatus]}', _filterSeries),
      if (item?.bvid != null || item?.historyKey != null)
        ('当前视频操作', () => _actions(item!)),
      ('刷新当前栏目', _refreshColumn),
      if (channel == Channel.home && tab == 0 && feed.dismissed.isNotEmpty)
        (
          '恢复本次隐藏的推荐',
          () {
            feed.dismissed.clear();
            _selectTab(0);
          },
        ),
      if (feed.previousStart != null) ('上次看到位置', _previousRecommendations),
      if (channel == Channel.home || channel == Channel.zone)
        (
          '推荐流设置',
          () => _jump(Channel.settings, TvSettingSection.recommendation.index),
        ),
      ('无痕模式    ${TvPrivacy.current.label}', _privateMode),
      ('离线缓存', () => openTvOffline(context)),
      ('个人中心', () => _jump(Channel.mine, 5)),
      ('消息', () => _jump(Channel.mine, 6)),
      for (final section in const [
        TvSettingSection.player,
        TvSettingSection.controls,
        TvSettingSection.video,
        TvSettingSection.danmaku,
        TvSettingSection.subtitle,
        TvSettingSection.sponsor,
        TvSettingSection.interaction,
        TvSettingSection.privacy,
      ])
        (section.title, () => _jump(Channel.settings, section.index)),
    ];
    final i = await chooseTv(context, '快捷操作', [for (final a in actions) a.$1]);
    if (i != null && mounted) actions[i].$2();
  }

  _Option _personalOption(
    String label,
    Future<void> Function() run, {
    bool login = true,
    String value = '查看',
  }) => (
    label: label,
    value: login && !Accounts.main.isLogin ? '需登录' : value,
    action: () async {
      if (login && !Accounts.main.isLogin) {
        await _login();
        if (!mounted || !Accounts.main.isLogin) return;
      }
      try {
        await run();
      } catch (_) {
        if (mounted) SmartDialog.showToast('暂时无法加载，请稍后重试');
      }
    },
  );

  // Personal center rebuilds on every focus move. Read just the item count
  // here and leave decoding the queue and its cursor to tvResumeQueue.
  String get _queueLabel => switch (GStorage.setting.get(tvQueueKey)) {
    {'items': List items} when items.isNotEmpty => '已保存 ${items.length} 项',
    _ => '暂无队列',
  };

  List<_Option> get _personalOptions => tab == 6
      ? [
          _personalOption('消息设置', () => tvMsgSettings(context)),
          _personalOption('折叠消息', () => tvFolded(context)),
          for (final section in TvInbox.values)
            _personalOption(section.label, () => openTvInbox(context, section)),
        ]
      : [
          _personalOption(
            '离线缓存',
            () => openTvOffline(context),
            login: false,
            value: '播放与管理',
          ),
          _personalOption(
            '播放队列',
            () async {
              await tvResumeQueue(context);
              _refreshOptions();
            },
            login: false,
            value: _queueLabel,
          ),
          _personalOption(
            '评论记录',
            () => openTvReplies(context),
            value: '本机',
          ),
          _personalOption(
            '我的空间',
            () => openTvMember(context, Accounts.main.mid),
          ),
          _personalOption('编辑资料', () => tvEditProfile(context)),
          _personalOption('关注分组管理', () => tvGroups(context)),
          for (final list in TvPeople.values)
            _personalOption(list.label, () => openTvPeople(context, list)),
          _personalOption('我的订阅', () => openTvSubscriptions(context)),
          _personalOption('硬币记录', () => openTvCoins(context, false)),
          _personalOption('经验记录', () => openTvCoins(context, true)),
        ];

  List<_Option> get _danmakuOptions {
    final blocked = DanmakuOptions.blockTypes;
    return [
      _switch('弹幕开关', Pref.enableShowDanmaku, SettingBoxKey.enableShowDanmaku),
      _choice<bool>(
        '弹幕引擎',
        tvPref('tv.nativeDanmaku', true),
        const [true, false],
        (native) => native ? 'Android 原生' : 'Canvas 兼容',
        (v) => GStorage.setting.put('tv.nativeDanmaku', v),
      ),
      _choice<double>(
        '显示区域',
        Pref.danmakuShowArea,
        List.generate(19, (i) => (i + 2) / 20),
        (v) => '${(v * 100).round()}%',
        (v) {
          DanmakuOptions.danmakuShowArea = v;
          GStorage.setting.put(SettingBoxKey.danmakuShowArea, v);
        },
      ),
      _choice<double>(
        '不透明度',
        Pref.danmakuOpacity,
        List.generate(21, (i) => i / 20),
        (v) => '${(v * 100).round()}%',
        (v) => GStorage.setting.put(SettingBoxKey.danmakuOpacity, v),
      ),
      _choice<double>(
        '全屏字体大小',
        Pref.danmakuFontScaleFS,
        List.generate(41, (i) => (i + 10) / 20),
        (v) => '$v ×',
        (v) {
          DanmakuOptions.danmakuFontScale = DanmakuOptions.danmakuFontScaleFS =
              v;
          GStorage.setting.put(SettingBoxKey.danmakuFontScale, v);
          GStorage.setting.put(SettingBoxKey.danmakuFontScaleFS, v);
        },
      ),
      _choice(
        '字体粗细',
        Pref.danmakuFontWeight,
        List.generate(9, (i) => i),
        (v) => '${v + 1}',
        (v) {
          DanmakuOptions.danmakuFontWeight = v;
          GStorage.setting.put(SettingBoxKey.danmakuFontWeight, v);
        },
      ),
      _choice<double>(
        '描边粗细',
        Pref.danmakuStrokeWidth,
        List.generate(11, (i) => i / 2),
        (v) => v.toStringAsFixed(1),
        (v) {
          DanmakuOptions.danmakuStrokeWidth = v;
          GStorage.setting.put(SettingBoxKey.danmakuStrokeWidth, v);
        },
      ),
      _choice<double>(
        '弹幕行高',
        Pref.danmakuLineHeight,
        List.generate(21, (i) => (i + 10) / 10),
        (v) => v.toStringAsFixed(1),
        (v) {
          DanmakuOptions.danmakuLineHeight = v;
          GStorage.setting.put(SettingBoxKey.danmakuLineHeight, v);
        },
      ),
      _choice<double>(
        '静态弹幕时长',
        Pref.danmakuStaticDuration,
        List.generate(50, (i) => i + 1.0),
        (v) => '${v.round()} 秒',
        (v) {
          DanmakuOptions.danmakuStaticDuration = v;
          GStorage.setting.put(SettingBoxKey.danmakuStaticDuration, v);
        },
      ),
      _choice<double>(
        '滚动弹幕时长',
        Pref.danmakuDuration,
        List.generate(50, (i) => i + 1.0),
        (v) => '${v.round()} 秒',
        (v) {
          DanmakuOptions.danmakuDuration = v;
          GStorage.setting.put(SettingBoxKey.danmakuDuration, v);
        },
      ),
      _choice(
        '智能云屏蔽',
        Pref.danmakuWeight,
        List.generate(12, (i) => i),
        (v) => v == 0 ? '关闭' : '等级 $v',
        (v) {
          DanmakuOptions.danmakuWeight = v;
          GStorage.setting.put(SettingBoxKey.danmakuWeight, v);
        },
      ),
      _flag('跟随 B 站弹幕屏蔽', 'tv.followShield', true),
      _flag('显示高赞弹幕图标', 'tv.highLike', true),
      _switch('合并弹幕', Pref.mergeDanmaku, SettingBoxKey.mergeDanmaku),
      if (MysteryUnlock.forceVipDanmaku)
        (
          label: '显示会员彩色弹幕',
          value: '始终开启',
          action: () => SmartDialog.showToast('所有账号均可显示粉蓝渐变弹幕'),
        )
      else
        _switch('显示会员彩色弹幕', Pref.showVipDanmaku, SettingBoxKey.showVipDanmaku),
      _switch(
        '海量弹幕',
        Pref.danmakuMassiveMode,
        SettingBoxKey.danmakuMassiveMode,
        onChanged: (v) => DanmakuOptions.danmakuMassiveMode = v,
      ),
      _switch(
        '固定转滚动',
        Pref.danmakuStatic2Scroll,
        SettingBoxKey.danmakuStatic2Scroll,
        onChanged: (v) => DanmakuOptions.danmakuStatic2Scroll = v,
      ),
      _switch(
        '滚动弹幕固定速度',
        Pref.danmakuFixedV,
        SettingBoxKey.danmakuFixedV,
        onChanged: (v) => DanmakuOptions.danmakuFixedV = v,
      ),
      _personalOption(
        '弹幕屏蔽',
        () => editTvDmRules(context),
        value: '关键词 / 正则 / UID',
      ),
      for (final (type, name) in const [
        (2, '滚动'),
        (4, '底部'),
        (5, '顶部'),
        (6, '彩色'),
        (7, '高级'),
      ])
        (
          label: '屏蔽$name弹幕',
          value: blocked.contains(type) ? '已开启' : '已关闭',
          action: () {
            if (!blocked.remove(type)) blocked.add(type);
            DanmakuOptions.blockColorful = blocked.contains(6);
            GStorage.setting.put(
              SettingBoxKey.danmakuBlockType,
              blocked.toList(),
            );
            _refreshOptions();
          },
        ),
    ];
  }

  List<_Option> get _subtitleOptions => [
    _choice(
      '字幕偏好',
      Pref.subtitlePreferenceV2,
      SubtitlePrefType.values,
      (v) => v.desc,
      (v) => GStorage.setting.put(SettingBoxKey.subtitlePreferenceV2, v.index),
    ),
    _choice(
      '首选字幕语言',
      tvPref('tv.subtitleLanguage', ''),
      ['', 'zh', 'zh-cn', 'zh-hans', 'zh-hant', 'en', 'ja', 'ko'],
      (v) =>
          const {
            '': '跟随片源',
            'zh': '中文',
            'zh-cn': '中文（中国）',
            'zh-hans': '简体中文',
            'zh-hant': '繁体中文',
            'en': '英语',
            'ja': '日语',
            'ko': '韩语',
          }[v] ??
          v,
      (v) => GStorage.setting.put('tv.subtitleLanguage', v),
    ),
    _choice(
      '字体粗细',
      Pref.subtitleFontWeight,
      List.generate(9, (i) => i),
      (v) => '${v + 1}',
      (v) => GStorage.setting.put(SettingBoxKey.subtitleFontWeight, v),
    ),
    _choice<double>(
      '全屏字体大小',
      Pref.subtitleFontScaleFS,
      [.8, 1, 1.2, 1.5, 1.8, 2, 2.5],
      (v) => '$v ×',
      (v) {
        GStorage.setting.put(SettingBoxKey.subtitleFontScaleFS, v);
        GStorage.setting.put(SettingBoxKey.subtitleFontScale, v);
      },
    ),
    _choice<double>(
      '背景不透明度',
      Pref.subtitleBgOpacity,
      [0, .25, .5, .67, .75, 1],
      (v) => '${(v * 100).round()}%',
      (v) => GStorage.setting.put(SettingBoxKey.subtitleBgOpacity, v),
    ),
    _choice(
      '底部边距',
      Pref.subtitlePaddingB,
      [8, 16, 24, 32, 48, 64, 96],
      (v) => '$v',
      (v) => GStorage.setting.put(SettingBoxKey.subtitlePaddingB, v),
    ),
  ];

  Future<void> _switchAccount() async {
    final saved = Accounts.account.values.toList();
    final i = await chooseTv(context, '切换账号', [
      for (final a in saved)
        a == Accounts.main ? '当前 · $ifLoggedInLabel' : 'UID ${a.mid}',
      '添加账号',
    ], initial: saved.indexWhere((a) => a == Accounts.main));
    if (i == null || !mounted || opening) return;
    if (i == saved.length) return _login();
    if (Accounts.accountMode.every((a) => a == saved[i])) return;
    if (await chooseTv(context, '将四项账号用途全部切换为 UID ${saved[i].mid}？', [
              '取消',
              '确认切换',
            ]) !=
            1 ||
        !mounted) {
      return;
    }
    opening = true;
    _refreshOptions();
    try {
      await LoginPageController.useTvAccount(saved[i]);
    } catch (_) {
      SmartDialog.showToast('切换账号失败，请重新登录');
    } finally {
      if (mounted) {
        opening = false;
        if (settings) _refreshOptions();
      }
    }
  }

  _Option _switch(
    String label,
    bool enabled,
    String key, {
    ValueChanged<bool>? onChanged,
  }) => (
    label: label,
    value: enabled ? '已开启' : '已关闭',
    action: () {
      GStorage.setting.put(key, !enabled);
      onChanged?.call(!enabled);
      _refreshOptions();
    },
  );

  _Option _choice<T>(
    String label,
    T value,
    List<T> choices,
    String Function(T) describe,
    void Function(T) save,
  ) => (
    label: label,
    value: describe(value),
    action: () async {
      final i = await chooseTv(
        context,
        label,
        choices.map(describe).toList(),
        initial: math.max(0, choices.indexOf(value)),
      );
      if (i != null && mounted) {
        save(choices[i]);
        _refreshOptions();
      }
    },
  );

  TvSettingSection? get _section =>
      personal ? null : TvSettingSection.values[tab];

  List<_Option> get _settings => switch (_section) {
    null => _personalOptions,
    .general => _generalOptions,
    .layout => _layoutOptions,
    .style => _appearance,
    .remote => _remoteOptions,
    .player => _playerOptions,
    .controls => _controlOptions,
    .video => _videoOptions,
    .danmaku => _danmakuOptions,
    .subtitle => _subtitleOptions,
    .sponsor => _sponsorOptions,
    .live => _liveOptions,
    .recommendation => _recommendOptions,
    .interaction => _interactionOptions,
    .privacy => _accountOptions,
    .network => _networkOptions,
    .system => _systemOptions,
  };

  List<_Option> get _accountOptions => [
    (
      label: Accounts.account.isEmpty ? '登录' : '切换账号',
      value: ifLoggedInLabel,
      action: Accounts.account.isEmpty ? _login : _switchAccount,
    ),
    ..._privacyOptions,
    if (Accounts.main.isLogin)
      (
        label: '退出登录',
        value: '仅本机',
        action: () async {
          final owner = Accounts.main;
          if (await chooseTv(context, '退出当前电视端账号？', ['取消', '退出登录']) != 1 ||
              !mounted ||
              !identical(Accounts.main, owner)) {
            return;
          }
          _setOpening(true);
          try {
            await Accounts.deleteAll({owner});
          } catch (_) {
            SmartDialog.showToast('退出未完全成功，请检查账号状态');
          } finally {
            if (mounted) {
              opening = false;
              if (settings) _refreshOptions();
            }
          }
        },
      ),
    _personalOption(
      TvPeople.blocked.label,
      () => openTvPeople(context, TvPeople.blocked),
    ),
  ];

  List<_Option> get _interactionOptions => [
    (
      label: '导入本地屏蔽 UID',
      value: '当前 ${GlobalData().blackMids.length} 个',
      action: () async {
        final text = await tvInput(
          context,
          '输入或粘贴 UID，用逗号、空格或换行分隔',
          maxLength: 16000,
        );
        if (text == null || !mounted) return;
        final parsed = parseBlockedUids(text);
        final ids = parsed.ids.difference(GlobalData().blackMids);
        final info =
            '新增 ${ids.length} 个 · 已存在 ${parsed.ids.length - ids.length} 个 · 无效 ${parsed.invalid} 个';
        if (ids.isEmpty) {
          SmartDialog.showToast(info);
          return;
        }
        if (await chooseTv(context, info, ['取消', '仅在本机导入']) != 1 || !mounted) {
          return;
        }
        final merged = {...GlobalData().blackMids, ...ids};
        await GStorage.localCache.put(LocalCacheKey.blackMids, merged);
        GlobalData().blackMids.addAll(ids);
        if (mounted) _refreshOptions();
      },
    ),
    _switch(
      '发评反诈',
      Pref.enableCommAntifraud,
      SettingBoxKey.enableCommAntifraud,
    ),
    _switch(
      '屏蔽带货评论',
      Pref.antiGoodsReply,
      SettingBoxKey.antiGoodsReply,
      onChanged: (v) => ReplyGrpc.antiGoodsReply = v,
    ),
    (
      label: '记录评论',
      value: Pref.saveReply ? '已开启' : '已关闭',
      action: () async {
        if (opening) return;
        _setOpening(true);
        try {
          await GStorage.recordReplies(!Pref.saveReply);
        } catch (_) {
          SmartDialog.showToast('评论记录设置未保存，请检查存储空间');
        } finally {
          if (mounted) _setOpening(false);
        }
      },
    ),
    _personalOption('评论记录', () => openTvReplies(context), value: '本机'),
    _flag('关注 UP 主更新提示', 'tv.updates', true),
    _keywordRule(zone: false, dynamics: true),
    _switch(
      'Live Photo',
      Pref.enableLivePhoto,
      SettingBoxKey.enableLivePhoto,
    ),
    _switch(
      '发布/转发动态反诈',
      Pref.enableCreateDynAntifraud,
      SettingBoxKey.enableCreateDynAntifraud,
    ),
    _switch(
      '屏蔽带货动态',
      Pref.antiGoodsDyn,
      SettingBoxKey.antiGoodsDyn,
      onChanged: (v) => DynamicsDataModel.antiGoodsDyn = v,
    ),
    _choice(
      '关注列表排序',
      Pref.followOrderType,
      FollowOrderType.values,
      (v) => v.title,
      (v) => GStorage.setting.put(SettingBoxKey.followOrderType, v.index),
    ),
  ];

  List<_Option> get _systemOptions => [
    (label: '检查更新', value: '在线 / 本地 APK', action: () => tvUpdate(context)),
    _flag('自动检查更新', 'tv.autoUpdate', true),
    (
      label: '默认下载渠道',
      value: tvDefaultChannel,
      action: () async {
        await tvChangeSource(context);
        if (mounted) _refreshOptions();
      },
    ),
    (label: '设备信息', value: '版本与设备', action: () => tvDevice(context)),
    (
      label: '设备解码器',
      value: 'Android MediaCodec',
      action: () => tvDecoders(context),
    ),
    (label: '设备解码能力', value: '硬解与 HDR', action: () => tvCapabilities(context)),
    (label: '缓存管理', value: '目录与容量', action: () => tvStorage(context)),
    (
      label: '日志管理',
      value: tvLogMenuValue,
      action: () => tvLogs(context),
    ),
    (label: '导入 / 导出配置', value: '本机 / 文件', action: () => tvTransfer(context)),
    (
      label: '项目地址',
      value: 'ertcm/PiliPlus · android-tv',
      action: () => tvProject(context),
    ),
  ];

  List<_Option> get _playerOptions => [
    _flag('自动续播', 'tv.resume', true),
    (
      label: '播完自动下一集',
      value: Pref.playRepeat.advancesEpisode ? '开' : '关',
      action: () async {
        final mode = Pref.playRepeat.advancesEpisode
            ? PlayRepeat.pause
            : PlayRepeat.listOrder;
        await GStorage.video.put(VideoBoxKey.playRepeat, mode.index);
        if (mounted) _refreshOptions();
      },
    ),
    _flag('播放设置应用到全局', 'tv.global'),
    _choice(
      '播放顺序',
      Pref.playRepeat,
      PlayRepeat.values,
      (mode) => mode.label,
      (mode) => GStorage.video.put(VideoBoxKey.playRepeat, mode.index),
    ),
    _choice<double>(
      '默认倍速',
      Pref.playSpeedDefault,
      tvSpeedOptions,
      (v) => '$v ×',
      (v) => GStorage.video.put(VideoBoxKey.playSpeedDefault, v),
    ),
    (
      label: '自定义倍速',
      value: '${tvSpeedOptions.length} 档',
      action: () async {
        await editTvSpeeds(context);
        if (mounted) _refreshOptions();
      },
    ),
    _switch(
      '分P/合集：倒序播放从首集开始播放',
      Pref.reverseFromFirst,
      SettingBoxKey.reverseFromFirst,
    ),
    _flag('番剧选集倒序', 'tv.pgcReverse'),
    _choice(
      '番剧片头/片尾跳过类型',
      Pref.pgcSkipType,
      SkipType.values,
      (it) => it.label,
      (it) => GStorage.setting.put(SettingBoxKey.pgcSkipType, it.index),
    ),
  ];

  List<_Option> get _videoOptions {
    final decodeOptions = {
      HwDecType.kHwdec: '硬件优先',
      HwDecType.mediacodecCopy.hwdec: '兼容硬解',
      HwDecType.no.hwdec: '启用软解',
    };
    return [
      if (!tvMpv.available)
        (
          label: '播放器内核',
          value: 'ExoPlayer · mpv 未能加载',
          action: () =>
              SmartDialog.showToast('已使用 ExoPlayer，保留原内核偏好。重启后重试加载 mpv'),
        )
      else if (tvActiveNetwork.media)
        (
          label: '播放器内核',
          value: 'ExoPlayer · 播放代理',
          action: () => SmartDialog.showToast('可在网络设置中改为仅代理接口与测速'),
        )
      else if (tvActiveNetwork.ipv4)
        (
          label: '播放器内核',
          value: 'ExoPlayer · 仅 IPv4',
          action: () => SmartDialog.showToast('可在网络设置关闭仅使用 IPv4'),
        )
      else
        _choice<int>(
          '播放器内核',
          tvPreferredEngine,
          const [0, 1, tvSoftwareEngine],
          (v) => tvEngineLabels[v],
          (v) {
            if (v != tvDefaultEngine && !tvMpv.ensureLoaded()) {
              SmartDialog.showToast('无法加载 mpv，将继续使用 ExoPlayer');
              return;
            }
            GStorage.setting.put('tv.engine', v);
          },
        ),
      if (tvUsesExo) _select('渲染视图', 'tv.render', tvRenderModes),
      _choice(
        '默认画质',
        VideoQuality.fromCode(Pref.defaultVideoQa),
        VideoQuality.values,
        (q) => q.desc,
        (q) {
          GStorage.setting.put(SettingBoxKey.defaultVideoQa, q.code);
          GStorage.setting.put(SettingBoxKey.defaultVideoQaCellular, q.code);
        },
      ),
      _choice(
        '竖屏视频默认画质',
        tvPref('tv.portraitQuality', 0),
        [0, for (final q in VideoQuality.values) q.code],
        (v) => v == 0 ? '跟随默认画质' : VideoQuality.fromCode(v).desc,
        (v) => GStorage.setting.put('tv.portraitQuality', v),
      ),
      _choice(
        '首选解码格式',
        Pref.preferCodecs.firstOrNull ?? VideoDecodeFormatType.AVC,
        VideoDecodeFormatType.values,
        (v) => v.name,
        (v) {
          final order = <String>{
            v.name,
            for (final codec in Pref.preferCodecs) codec.name,
            for (final codec in VideoDecodeFormatType.values) codec.name,
          }.toList();
          GStorage.setting.putAll({
            SettingBoxKey.preferCodecs: order,
            SettingBoxKey.preferCodecsCellular: order,
          });
        },
      ),
      if (tvMpv.forceSoftware)
        (
          label: '硬解模式',
          value: '兼容软解',
          action: () =>
              SmartDialog.showToast('返回「播放器内核」改选 mpv 或 ExoPlayer 后可调整硬解模式'),
        )
      else
        _choice(
          '硬解模式',
          Pref.enableHA ? Pref.hardwareDecoding : HwDecType.no.hwdec,
          decodeOptions.keys.toList(),
          (v) => decodeOptions[v] ?? '自定义',
          (v) {
            final hardware = v != HwDecType.no.hwdec;
            GStorage.setting.putAll({
              SettingBoxKey.enableHA: hardware,
              SettingBoxKey.hardwareDecoding: hardware ? v : HwDecType.kHwdec,
            });
          },
        ),
      _choice(
        '超分辨率',
        Pref.superResolutionType,
        SuperResolutionType.values,
        (v) => v.label,
        (v) => GStorage.setting.put(SettingBoxKey.superResolutionType, v.index),
      ),
      _choice(
        '默认音质',
        AudioQuality.fromCode(Pref.defaultAudioQa),
        AudioQuality.values,
        (q) => q.desc,
        (q) {
          GStorage.setting.putAll({
            SettingBoxKey.defaultAudioQa: q.code,
            SettingBoxKey.defaultAudioQaCellular: q.code,
          });
        },
      ),
      if (tvUsesExo) _select('音频平衡', 'tv.balance', tvBalanceLevels),
      _choice(
        '音量均衡',
        Pref.audioNormalization,
        [
          '0',
          '1',
          '2',
          if (Pref.audioNormalization.length > 1) Pref.audioNormalization,
        ],
        AudioNormalization.getTitleFromConfig,
        (v) => GStorage.setting.put(SettingBoxKey.audioNormalization, v),
      ),
      (
        label: '自定义滤镜参数',
        value: Pref.audioNormalization.length > 1
            ? '已启用'
            : 'dynaudnorm / loudnorm',
        action: _filterAudio,
      ),
      if (Pref.audioNormalization == '2' ||
          Pref.audioNormalization.startsWith('loudnorm='))
        _choice(
          '服务器无loudnorm配置时使用',
          Pref.fallbackNormalization,
          const ['0', '1'],
          AudioNormalization.getTitleFromConfig,
          (v) => GStorage.setting.put(SettingBoxKey.fallbackNormalization, v),
        ),
    ];
  }

  List<_Option> get _sponsorOptions {
    final rules = Pref.blockSettings;
    return [
      _switch(
        '空降助手',
        Pref.enableSponsorBlock,
        SettingBoxKey.enableSponsorBlock,
      ),
      if (Pref.enableSponsorBlock) ...[
        (
          label: '服务器地址',
          value: Uri.tryParse(Pref.blockServer)?.host ?? '自定义',
          action: () async {
            await editBlockServer(context);
            if (mounted) _refreshOptions();
          },
        ),
        if (canChooseBlockRoute)
          (
            label: '空降助手网络线路',
            value: blockRouteLabel,
            action: () async {
              if (await chooseBlockRoute(context) && mounted) _refreshOptions();
            },
          ),
        (
          label: '用户 ID',
          value: '修改或随机生成',
          action: () async {
            final i = await chooseTv(context, '用户 ID', [
              '修改用户 ID',
              '随机生成用户 ID',
            ]);
            if (i == null || !mounted) return;
            final raw = i == 0
                ? await tvInput(
                    context,
                    '修改用户 ID',
                    initial: Pref.blockUserID,
                    validate: (s) => RegExp(r'^[a-zA-Z0-9]{30,}$').hasMatch(s)
                        ? null
                        : '至少 30 位字母或数字',
                  )
                : null;
            if (!mounted ||
                i == 0 && raw == null ||
                !await tvConfirm(
                  context,
                  '更换用户 ID',
                  '空降助手的贡献记录和投票关联原 ID。请先自行保管原 ID。',
                  accept: '确认更换',
                )) {
              return;
            }
            if (i == 1) {
              await GStorage.setting.delete(SettingBoxKey.blockUserID);
              Pref.blockUserID;
            } else {
              await GStorage.setting.put(SettingBoxKey.blockUserID, raw);
            }
            SmartDialog.showToast('用户 ID 已更新');
          },
        ),
        (label: '您的信息', value: '查看统计', action: () => showBlockStats(context)),
        _switch('显示跳过Toast', Pref.blockToast, SettingBoxKey.blockToast),
        _switch('跳过次数统计跟踪', Pref.blockTrack, SettingBoxKey.blockTrack),
        (
          label: '最短片段时长',
          value: '${Pref.blockLimit} 秒',
          action: () async {
            final raw = await tvInput(
              context,
              '最短时长（秒）',
              initial: Pref.blockLimit.toString(),
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              validate: (s) =>
                  (double.tryParse(s) ?? -1) >= 0 && double.parse(s).isFinite
                  ? null
                  : '请输入非负秒数',
            );
            if (raw == null || !mounted) return;
            GStorage.setting.put(SettingBoxKey.blockLimit, double.parse(raw));
            _refreshOptions();
          },
        ),
        (
          label: '片段标记颜色',
          value: '按分类设置',
          action: () async {
            final i = await chooseTv(context, '选择要配色的分类', [
              for (final r in rules) r.first.title,
              '恢复所有默认颜色',
            ]);
            if (!mounted || i == null) return;
            if (i == rules.length) {
              if (await chooseTv(context, '恢复所有片段颜色？', ['取消', '恢复默认']) == 1) {
                await GStorage.setting.delete(SettingBoxKey.blockColor);
              }
              return;
            }
            final values = Pref.blockColor
                .map((e) => e.toARGB32().toRadixString(16).substring(2))
                .toList();
            final raw = await tvInput(
              context,
              rules[i].first.title,
              initial: values[i],
              hint: '六位颜色值',
              validate: (s) => RegExp(r'^#?[A-Fa-f0-9]{6}$').hasMatch(s)
                  ? null
                  : '请输入六位十六进制颜色值',
            );
            if (raw == null) return;
            values[i] = raw.replaceFirst('#', '');
            await GStorage.setting.put(SettingBoxKey.blockColor, values);
          },
        ),
        for (final (i, rule) in rules.indexed)
          _choice(
            rule.first.title,
            rule.second,
            SkipType.values,
            (v) => v.label,
            (v) {
              final values = rules.map((r) => r.second.index).toList();
              values[i] = v.index;
              GStorage.setting.put(SettingBoxKey.blockSettings, values);
            },
          ),
      ],
    ];
  }

  String _optionHelp(_Option option) => switch (option.label) {
    '播放队列' when option.value == '暂无队列' =>
      '在 UP 主页按菜单键选择「播放全部」。退出播放后，可在这里继续观看。无痕模式不保存队列。',
    '播放队列' => '按确认继续上次的进度、选择其它视频或清除本机队列。每个账号独立保存。',
    '主题模式' => '深色、浅色和纯黑模式会即时应用到电视界面。播放视频时保持黑色背景。',
    '字体缩放' => '调整文字大小。远距离观看可适当增大，显示内容过少时可调回 100%。',
    '界面缩放' => '调整电视画面中控件和文字的整体大小。若边缘被电视裁切，请同时检查电视的画面比例设置。',
    '运行模式' =>
      '自动检测为${TvLook.profile.compact(0) ? '精简（${TvLook.profile.limit}）' : '标准'}。精简模式减少动画和图片内存占用，保留视频画质、弹幕与空降助手设置。',
    '全屏显示' => '隐藏或显示系统状态栏和导航栏。部分电视固件可能强制全屏。',
    '避开屏幕缺口' => '让界面避开系统报告的屏幕缺口和安全区域，适合横屏手机。',
    '图片质量' => '只影响封面等图片。选择跟随时，精简模式使用流畅画质，标准模式恢复常规图片质量。也可自行指定。',
    '启动页面' => '下次启动时打开所选页面。将「设置」作为启动页面时，先聚焦顶部分类。',
    '顶部焦点切换栏目' => '开启后左右移动焦点即切换栏目。关闭后按下键或确认键再进入，适合快速跳过多个分类。',
    '进入内容时收起侧栏' => '开启后侧栏只显示图标。按左键回到侧栏，即可展开查看栏目名称。',
    '返回键焦点' => '在主界面列表按返回键时，选择先回顶部栏目还是直接回到左侧导航。',
    '控制栏按钮' => '调整播放时底部按钮的顺序和显隐。要指定按下键时选中的按钮，请到「遥控器设置」调整「下键默认焦点」。',
    '下键默认焦点' => '选择播放时按下键首先选中的按钮。可在「播放界面」调整按钮顺序和显隐。',
    '首页封面点击行为' => '用遥控器确认首页精选或视频封面时，直接播放或先打开详情页。长按确认的功能单独设置。',
    '其他列表播放前查看详情' => '控制分区、搜索、UP 主页等列表的普通视频，不影响首页。',
    '首页推荐来源' => '选择 Web 端、App 端或桌面端 / PC。各来源的推荐内容、排序和可用标签有差别。',
    '保留首页推荐刷新' => '通过菜单刷新时，新内容排在前面，上次浏览的内容保留在后面。切换栏目时保留已有内容。',
    '显示上次看到位置提示' => '保留推荐刷新后，在旧内容开始处显示标记。长按菜单键可跳到「上次看到位置」。',
    '点赞率' => '按点赞数与播放量的比例筛选 Web 推荐、热门和分区。缺少统计数据的视频不按此项过滤。',
    '标题关键词过滤' => '应用于推荐、热门、分区及启用过滤的相关视频。支持正则表达式，多个关键词用 | 分隔，留空清除。',
    '分区关键词过滤' => '按分区名过滤 App 推荐、热门和分区。可用 | 分隔多个关键词，留空清除。',
    '视频时长' => '隐藏低于该时长的推荐视频。选择「自定义」可按秒输入。',
    '播放量' => '按最低播放次数过滤推荐、热门、分区以及启用过滤的相关视频。',
    '已关注UP豁免推荐过滤' => '在首页推荐中保留带有已关注标记的 UP 投稿。相关视频没有这个标记。',
    '过滤器也应用于详情页相关视频' => '标题、时长、点赞率和播放量条件也用于播放器里的「相关视频」。',
    '无痕模式' => _privacyHelp,
    '主账号' || '记录观看' || '视频取流' || '推荐' => _roleHelp(option.label),
    '切换账号' => '快速切换会同时更改四项用途，也可以在下方为各项单独选账号。添加新账号后可自行分配。',
    '了解账号模式' => '查看每项用途当前指定的账号和无痕模式的影响。',
    '底部进度条展示' => '控制栏收起后仍可显示底部进度条。电视版始终全屏播放，「仅全屏时展示」与「始终展示」效果相同。',
    '显示高能进度条' => '波峰代表该时段的弹幕数量。没有数据时只显示进度条。关闭弹幕文字后仍可查看高能进度条。',
    '滑动跳转预览视频缩略图' => '左右键预览目标画面。长按快速跳转遇到未加载的画面时显示时间差，松开后加载目标预览。',
    '分P/合集：倒序播放从首集开始播放' => '在选集里切换播放顺序时，从排列后的第一集开始。关闭后留在当前集。',
    '超分辨率' => '默认设置对番剧生效，需硬件解码和设备支持。单个视频也可在播放菜单中调整。',
    '音频平衡' => 'ExoPlayer 播放时减小强弱声之间的音量差。仅处理 PCM 音频，直通输出不生效。',
    '音量均衡' => 'mpv 下次播放使用所选的音频滤镜，降低不同片源的音量差异。',
    'SuperChat (醒目留言) 显示类型' => '下次打开直播间后生效。播放中按下键选「醒目留言」，可滚动查看和打开全文。',
    '弹幕引擎' =>
      '下次打开视频或直播时生效。默认由 Android 绘制滚动和固定弹幕。遇到显示异常可以切换到 Canvas 兼容模式。高级弹幕保留原有特效。',
    '海量弹幕' => '弹幕密集时会增加设备负担，卡顿时可尝试关闭。',
    'UP 关注卡片' => '进度条显示时按上键选择关注按钮，再按上打开更多设置。左键可进入主页。自定义快捷键优先。',
    '在线人数常驻' => '屏幕左下角用小字显示实时观看人数，控制栏收起后保留。直播显示高能观众或房间观看数据。',
    '常驻时钟' => '播放时在屏幕右上角用小字显示系统时间。',
    '播完自动下一集' => '开启切换为顺序播放，合集、分P及番剧播完后继续下一集，末集停止。关闭切换为播完暂停。也可在播放顺序里选择循环或自动连播。',
    '触屏手势' => '中间双击暂停，左右双击跳转。横滑定位，两侧竖滑调整亮度和音量。长按临时加速，双指缩放。',
    '播放设置应用到全局' => '保存播放时调整的画质、音质、倍速、字幕、弹幕、画面比例、播放顺序和进度条等，作为下次播放的默认值。',
    '长按快进模式' => '递增加速每秒提高一档，长视频可达到更高倍率。松开后跳转，重新按下从首档开始。按视频总时长可指定遍历时间。',
    '按住方向键快进速度' => '选择「倍率步长」时生效。每次跳转时长等于单次快进或快退时长乘以所选倍率。',
    '长按固定步长' => '选择「固定步长」时生效。长按方向键时每次跳转指定秒数，不影响单次按键。',
    '长按遍历全片时间' => '在按视频总时长模式下生效。选择 30 秒时，长按约 15 秒可以跨过半部视频。',
    '自定义页内容' => '把不同频道的栏目放到同一页浏览，或固定一个关键词和指定类型的搜索结果。',
    '风控验证' => 'B 站要求人机验证后可在此手动完成。图形操作可能需要鼠标。请求有效期为五分钟。',
    '缓存管理' => '查看离线视频和图片占用的空间，调整图片缓存上限。清除图片缓存会保留离线视频。',
    '日志管理' => '查看应用错误及系统记录的异常退出。使用「导出完整诊断日志」可保存脱敏报告。',
    '记录搜索历史' => '仅在本机保存搜索历史。关闭记录后仍可查看已有历史。无痕模式下的行为可在「账号与隐私」中调整。',
    '设备解码器' => '列出系统可用的视频解码器。需要查看各解码器支持的常用分辨率和帧率时，请打开「设备解码能力」。',
    '导入 / 导出配置' => '可迁移主题、布局、按键、画质、播放、弹幕和网络偏好。文件内包含手动固定的搜索词，不含登录凭据。',
    '项目地址' => '打开电视版 GitHub 分支，可用手机扫码、浏览器打开或复制链接。',
    '自动检查更新' => '每天首次启动时后台检查，有新版时提示。确认后才会下载和安装。',
    '检查更新' => '默认检查 GitHub 上的电视版更新。也可选择本地 APK 或更改更新地址。安装前检查版本、包名和签名。',
    '设备解码能力' => '检测 mpv 是否可用，查看当前内核、解码器、屏幕和 HDR 能力。实际解码器见播放信息。',
    '局域网访问权限' => '若使用局域网内的代理、空降助手或更新服务器，点此检查或申请权限。普通在线播放无需授权。',
    '智能选择 CDN' => 'ExoPlayer 点播根据当前网络的连接耗时、下载速度与近期失败记录选择线路。更换网络后重新评估。',
    '播放失败自动恢复' => '起播、快进或播放停滞时自动恢复进度。也可关闭自动恢复，发生超时时手动重试。',
    '播放网络诊断日志' => '下次播放起在系统日志 PiliPlusFlow 中记录线路域名、耗时和错误类别，不记录完整地址或账号信息。',
    '视频播放缓存' => '仅用于 ExoPlayer 在线点播。达到容量后淘汰较早使用的片段，不影响离线下载。',
    '播放地址预加载与缓存' => '在视频详情页和连播时预取普通投稿的播放地址。有效期最多 10 分钟，切换播放账号后失效。',
    '系统代理' => '设置本应用的 HTTP 代理，留空关闭。可选择只代理接口与 CDN 测速，或同时代理 ExoPlayer 播放。重启后生效，不改变系统网络或更新通道。',
    '播放器内核' =>
      '下次播放生效。ExoPlayer 支持选择渲染视图。mpv 支持滤镜和超分。花屏或切集闪退可选「mpv · 兼容软解」，保留硬解设置。',
    '渲染视图' => '下次使用 ExoPlayer 时生效。画面遮挡可试 TextureView，切集闪退或叠层异常可试兼容纹理。部分机型会自动启用兼容纹理，实际模式见播放信息。',
    '硬解模式' when tvMpv.forceSoftware =>
      '兼容软解由处理器解码，高清片源可能卡顿，超分辨率暂不可用。改选其他内核后会恢复原硬解设置。',
    '硬解模式' => '建议先用硬件优先。遇到花屏或卡顿，可在「播放设置」→「解码器」中临时切换。兼容硬解使用同步方式，软解更耗处理器。',
    '首选解码格式' => '优先使用此编码，不可用时自动切换。老款电视可优先尝试 AVC。',
    '默认画质' => '尝试选择不超过此画质的最高可用清晰度。',
    '发布/转发动态反诈' => '公开发布或转发后约 5 秒，检查游客能否打开动态详情。仅自己可见的动态会跳过检查。',
    '屏蔽带货动态' => '刷新动态后，隐藏含商品卡片的动态及其转发。',
    '屏蔽带货评论' => '重新打开评论区时过滤含商品链接或商品标记的评论。',
    '发评反诈' => '发送后约 8 秒检查评论是否可见。也可以在「评论记录」里选择「检查评论」。',
    '记录评论' => '在本机记录新发表的评论。更改后立即生效。关闭会隐藏已有记录，重新开启后可以查看。',
    '服务器地址' => Pref.blockServer,
    '空降助手网络线路' =>
      '默认跟随网络设置。选择优先 IPv6 后，仅空降助手可同时尝试 IPv6 和 IPv4，不改变视频、直播及其他接口的网络设置。立即生效。',
    '跳过次数统计跟踪' => '开启后会向所选服务器报告片段跳过次数。',
    '您的信息' => '按空降助手用户 ID 统计贡献，与哔哩哔哩账号独立。',
    '最短片段时长' => '忽略短于此时长的片段。',
    '番剧片头/片尾跳过类型' => '选择番剧片头和片尾的跳过方式。',
    _ => option.value,
  };

  // The selected row is a constraint on the first visible row. Snap to
  // whole rows so held keys never have to wait for a scroll animation.
  double _settingOffset(double pixels, double height) {
    final rows = math.max(1, (height / rowExtent).round());
    final first = (pixels / rowExtent).round();
    return first.clamp(math.max(0, index + 1 - rows), index) * rowExtent;
  }

  void _revealSetting() {
    final view = grid.position;
    if (!view.hasContentDimensions ||
        view.viewportDimension <= 0 ||
        rowExtent <= 0) {
      return;
    }
    final offset = _settingOffset(
      view.pixels,
      view.viewportDimension,
    ).clamp(view.minScrollExtent, view.maxScrollExtent);
    if (offset != view.pixels || view.isScrollingNotifier.value) {
      grid.jumpTo(offset);
    }
  }

  Widget _settingsView() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: LayoutBuilder(
      builder: (_, constraints) {
        final height = constraints.maxHeight;
        if (height <= 0) return const SizedBox.shrink();
        final rows = math.max(1, (height / 61).round());
        final extent = height / rows;
        if (rowExtent != extent && area == _Area.content) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && settings && area == _Area.content) _reveal();
          });
        }
        rowExtent = extent;
        // A tab change and a burst of D-pad events can arrive before
        // the incoming list attaches. Use the latest index on frame one.
        final options = _settings;
        final maxOffset = math.max(0, options.length - rows) * rowExtent;
        grid.start = math.min(maxOffset, _settingOffset(grid.start, height));
        return _settingsBody(options);
      },
    ),
  );

  Widget _settingsBody(List<_Option> options) {
    final accent = tvAccent(context);
    final section = _section;
    final messages = personal && tab == 6;
    if (options.isEmpty) return const SizedBox.shrink();
    final option = options[index.clamp(0, options.length - 1)];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: ListView.builder(
            controller: grid,
            padding: EdgeInsets.zero,
            itemCount: options.length,
            itemExtent: rowExtent,
            itemBuilder: (_, i) {
              final selected = area == _Area.content && i == index;
              final option = options[i];
              return GestureDetector(
                key: selected ? const ValueKey('tv-setting-focused') : null,
                onTap: () {
                  if (opening) return;
                  index = i;
                  area = _Area.content;
                  _rebuild();
                  _revealSetting();
                  option.action();
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 19),
                  decoration: BoxDecoration(
                    color: selected
                        ? accent
                        : TvLook.text.withValues(alpha: .065),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          option.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected ? ink : TvLook.text,
                          ),
                        ),
                      ),
                      if (section == TvSettingSection.style && i == 1) ...[
                        Icon(
                          Icons.palette_outlined,
                          color: selected ? ink : tvLabelAccent(context),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                      ],
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 165),
                        child: Text(
                          option.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected ? ink : tvLabelAccent(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: selected ? ink : TvLook.hint,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 34),
        Expanded(
          flex: 2,
          child: Container(
            margin: const EdgeInsets.only(top: 4, right: 8, bottom: 4),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color.lerp(TvLook.base, accent, .16)!, TvLook.card],
              ),
            ),
            child: LayoutBuilder(
              builder: (_, size) => FittedBox(
                alignment: Alignment.topLeft,
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  width: size.maxWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(
                            section?.icon ??
                                (messages
                                    ? Icons.mail_outline
                                    : Icons.account_circle_outlined),
                            size: 36,
                            color: tvLabelAccent(context),
                          ),
                          const Spacer(),
                          if (section != null)
                            Text(
                              area == _Area.content
                                  ? '选项  ${index + 1} / ${options.length}'
                                  : '分类  ${section.index + 1} / ${TvSettingSection.values.length}',
                              style: TextStyle(
                                color: TvLook.hint,
                                fontSize: 16,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(
                        labels[tab],
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        section?.description ??
                            (messages
                                ? '按确认键进入消息列表，上下浏览，左右翻页。按返回键回到列表。'
                                : '上下选择，确认打开。按返回键可回到上次选中的位置。离线缓存可在未登录时使用。'),
                        style: TextStyle(
                          color: TvLook.hint,
                          height: 1.65,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (section != null && area == _Area.tabs) ...[
                        Text(
                          cursor == tab
                              ? '本栏共 ${options.length} 项'
                              : '已聚焦「${labels[cursor]}」',
                          style: TextStyle(
                            color: tvLabelAccent(context),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '左右选择分类，按下键或确认键进入',
                          style: TextStyle(color: TvLook.hint, fontSize: 14),
                        ),
                      ] else if (section == TvSettingSection.style &&
                          index < 2) ...[
                        Wrap(
                          spacing: 9,
                          runSpacing: 8,
                          children: [
                            for (final preset in colorThemeTypes)
                              CircleAvatar(
                                radius: 9,
                                backgroundColor: preset.color,
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Container(
                          height: 6,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            gradient: LinearGradient(
                              colors: [accent, accent.withValues(alpha: .08)],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          Pref.dynamicColor ? '动态取色' : _chosenColor,
                          style: TextStyle(color: tvLabelAccent(context)),
                        ),
                      ] else ...[
                        Text(
                          option.label,
                          style: TextStyle(
                            color: tvLabelAccent(context),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _optionHelp(option),
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: TvLook.hint,
                            height: 1.5,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

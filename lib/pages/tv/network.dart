part of 'home.dart';

extension _TvNetwork on _TvHomeState {
  _Option _limit(
    String title,
    String key,
    double current,
    String unit,
    double min,
    double max, {
    bool integer = false,
  }) => (
    label: title,
    value: current == 0 && unit != '次'
        ? '自动'
        : '${current.toStringAsFixed(integer ? 0 : 1)} $unit',
    action: () async {
      final result = await tvInput(
        context,
        title,
        initial: current.toStringAsFixed(integer ? 0 : 1),
        hint: '$min – $max $unit',
        keyboard: TextInputType.numberWithOptions(decimal: !integer),
        validate: (s) {
          final n = integer ? int.tryParse(s) : double.tryParse(s);
          return n != null && n >= min && n <= max
              ? null
              : '请输入 $min – $max $unit';
        },
      );
      if (result == null) return;
      await GStorage.setting.put(
        key,
        integer ? int.parse(result) : double.parse(result),
      );
      if (mounted) _refreshOptions();
    },
  );

  Future<void> _proxy() async {
    final raw = await tvInput(
      context,
      'HTTP 代理（重启后生效）',
      hint: '主机:端口，留空关闭',
      initial: Pref.enableSystemProxy
          ? '${Pref.systemProxyHost}:${Pref.systemProxyPort}'
          : '',
      validate: (s) {
        if (s.isEmpty) return null;
        final parts = s.split(':');
        final port = int.tryParse(parts.last) ?? 0;
        return parts.length == 2 &&
                port > 0 &&
                port <= 65535 &&
                RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(parts.first)
            ? null
            : '请输入主机和端口，如 192.168.1.100:8080';
      },
    );
    if (raw == null || !mounted) return;
    if (raw.isNotEmpty &&
        !await tvConfirm(
          context,
          '启用代理',
          '重启后网络请求将经过 $raw。请仅使用可信代理。',
          accept: '保存',
        )) {
      return;
    }
    await GStorage.setting.putAll({
      SettingBoxKey.enableSystemProxy: raw.isNotEmpty,
      SettingBoxKey.systemProxyHost: raw.split(':').first,
      SettingBoxKey.systemProxyPort: raw.split(':').last,
    });
    if (mounted) _refreshOptions();
  }

  List<_Option> get _networkOptions => [
    _choice(
      '接口类别（推荐与 UP 投稿）',
      tvPref('tv.apiApp', tvRecommendationSource == RcmdSource.app),
      [false, true],
      (app) => app ? 'App' : 'Web',
      (app) => GStorage.setting.putAll({
        'tv.apiApp': app,
        SettingBoxKey.appRcmd: app,
        SettingBoxKey.rcmdSource: (app ? RcmdSource.app : RcmdSource.web).index,
      }),
    ),
    (
      label: '风控验证',
      value: TvVerification.current == null ? '暂无待验证请求' : '手动验证',
      action: () async {
        await TvVerification.verify(context);
        if (mounted && settings) _refreshOptions();
      },
    ),
    _flag('仅使用 IPv4（重启生效，播放使用 ExoPlayer）', 'tv.ipv4'),
    (
      label: 'CDN 设置',
      value: VideoUtils.cdnService.desc,
      action: () async {
        if (Pref.cdnSpeedTest &&
            !await tvConfirm(
              context,
              'CDN 测速',
              '将依次下载短视频样本进行测速，每个节点约 8 MB。返回时停止。',
              accept: '开始测速',
            )) {
          return;
        }
        if (!mounted) return;
        final choice = Pref.cdnSpeedTest
            ? await showDialog<CDNService>(
                context: context,
                builder: (_) => const CdnSelectDialog(tv: true),
              )
            : CDNService.values.elementAtOrNull(
                await chooseTv(context, 'CDN 设置', [
                      for (final v in CDNService.values) v.desc,
                    ], initial: VideoUtils.cdnService.index) ??
                    CDNService.values.length,
              );
        if (choice == null) return;
        VideoUtils.cdnService = choice;
        await GStorage.setting.put(SettingBoxKey.CDNService, choice.name);
        if (mounted) _refreshOptions();
      },
    ),
    _switch('CDN 测速', Pref.cdnSpeedTest, SettingBoxKey.cdnSpeedTest),
    _switch(
      '音频不替换 CDN',
      Pref.disableAudioCDN,
      SettingBoxKey.disableAudioCDN,
      onChanged: (v) => VideoUtils.disableAudioCDN = v,
    ),
    _limit(
      '网络重试次数',
      SettingBoxKey.retryCount,
      Pref.retryCount.toDouble(),
      '次',
      0,
      10,
      integer: true,
    ),
    _limit(
      '网络重试间隔',
      SettingBoxKey.retryDelay,
      Pref.retryDelay.toDouble(),
      'ms',
      100,
      10000,
      integer: true,
    ),
    (
      label: '系统代理',
      value: Pref.enableSystemProxy
          ? '${Pref.systemProxyHost}:${Pref.systemProxyPort}'
          : '已关闭',
      action: _proxy,
    ),
    _limit('缓冲大小', SettingBoxKey.bufferSize, Pref.bufferSize, 'MB', 1, 256),
    _limit('缓冲时长', SettingBoxKey.bufferSec, Pref.bufferSec, '秒', 1, 300),
  ];

  List<_Option> get _liveOptions => [
    _flag('直播高码率（优先同画质高码率流）', 'tv.highRate'),
    _choice(
      '直播默认画质',
      LiveQuality.fromCode(Pref.liveQuality),
      LiveQuality.values,
      (v) => v.desc,
      (v) => GStorage.setting.putAll({
        SettingBoxKey.liveQuality: v.code,
        SettingBoxKey.liveQualityCellular: v.code,
      }),
    ),
    (
      label: '直播 CDN',
      value: Pref.liveCdnUrl ?? '默认',
      action: () async {
        final raw = await tvInput(
          context,
          '直播 CDN',
          initial: Pref.liveCdnUrl ?? '',
          hint: 'https://主机名，留空恢复默认',
          validate: (v) {
            final uri = Uri.tryParse(v);
            return v.isEmpty ||
                    uri != null &&
                        uri.scheme == 'https' &&
                        uri.host.isNotEmpty &&
                        uri.userInfo.isEmpty &&
                        !uri.hasQuery &&
                        !uri.hasFragment &&
                        (uri.path == '' || uri.path == '/')
                ? null
                : '仅填写 HTTPS 协议和主机';
          },
        );
        if (raw == null) return;
        if (raw.isEmpty) {
          await GStorage.setting.delete(SettingBoxKey.liveCdnUrl);
        } else {
          if (!mounted ||
              !await tvConfirm(
                context,
                '直播 CDN',
                '直播流将通过 $raw 加载，请仅使用可信节点。',
                accept: '保存',
              )) {
            return;
          }
          await GStorage.setting.put(
            SettingBoxKey.liveCdnUrl,
            Uri.parse(raw).origin,
          );
        }
        VideoUtils.liveCdnUrl = Pref.liveCdnUrl;
        if (mounted) _refreshOptions();
      },
    ),
    _limit(
      '直播缓冲大小',
      SettingBoxKey.liveBufferSize,
      Pref.liveBufferSize,
      'MB',
      0,
      256,
    ),
    _limit(
      '直播缓冲时长',
      SettingBoxKey.liveBufferSec,
      Pref.liveBufferSec,
      '秒',
      0,
      300,
    ),
    _switch('自动佩戴粉丝牌', Pref.autoWearMedal, SettingBoxKey.autoWearMedal),
    (label: '编辑我的分区', value: '直播分区', action: () => _jump(Channel.live, 2)),
  ];

  Future<void> _editAreas() async {
    final source = feed;
    if (source.liveGroups.isEmpty) {
      SmartDialog.showToast('请等待分区加载完成');
      return;
    }
    final key = 'tv.liveAreas.${Accounts.main.mid}';
    final areas = tvValidAreas(
      source.liveGroups.where((g) => g.name != '我的分区').expand((g) => g.entries),
    );
    final ids = List<String>.from(
      GStorage.setting.get(key, defaultValue: const <String>[]),
    );
    String id(TvLiveArea a) => '${a.parent}/${a.id}';
    while (true) {
      if (!mounted || source != feed) return;
      final pinned = [
        for (final v in ids)
          for (final a in areas)
            if (v == id(a)) a,
      ];
      final index = await chooseTv(context, '编辑我的分区', [
        '添加分区',
        for (final a in pinned) '${a.group} · ${a.name}',
        '保存',
      ]);
      if (index == null || !mounted) return;
      if (index == pinned.length + 1) {
        await GStorage.setting.put(key, ids);
        if (!mounted || source != feed) return;
        source.liveGroups = const [];
        _selectTab(2);
        return;
      }
      if (index == 0) {
        final next = await showDialog<TvLiveArea>(
          context: context,
          builder: (_) =>
              TvLiveGuide(groups: source.liveGroups, current: source.liveArea),
        );
        if (next != null && !ids.contains(id(next))) ids.add(id(next));
      } else {
        final entry = pinned[index - 1];
        final cmd = await chooseTv(context, entry.name, ['置顶', '移除']);
        if (cmd == null) continue;
        ids.remove(id(entry));
        if (cmd == 0) ids.insert(0, id(entry));
      }
    }
  }

  Future<void> _filterAudio() async {
    final i = await chooseTv(context, '自定义滤镜参数', [
      'dynaudnorm · 动态音量均衡',
      'loudnorm · 响度标准化',
    ]);
    if (i == null || !mounted) return;
    final preset = i == 0
        ? AudioNormalization.dynaudnorm
        : AudioNormalization.loudnorm;
    final raw = await tvInput(
      context,
      preset.name,
      initial: Pref.audioNormalization.startsWith(preset.name)
          ? Pref.audioNormalization
          : preset.param,
      hint: preset.param,
      validate: tvAudioError,
    );
    if (raw == null) return;
    await GStorage.setting.put(SettingBoxKey.audioNormalization, raw);
    if (mounted) _refreshOptions();
  }
}

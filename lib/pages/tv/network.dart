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
        return tvParseProxy(s) != null ? null : '请输入主机和端口，如 192.168.1.100:8080';
      },
    );
    if (raw == null || !mounted) return;
    final target = tvParseProxy(raw);
    bool media = false;
    if (raw.isNotEmpty) {
      if (target == null) return;
      final choice = await showDialog<int>(
        context: context,
        builder: (_) => TvCommentReader(
          title: '选择代理范围',
          content:
              '重启后生效。请只使用可信代理。\n\n接口和测速将经过 ${target.host}:${target.port}。\n选择「同时代理播放」还会代理在线视频和直播，使用 ExoPlayer。关闭后恢复原内核偏好。',
          actions: const ['取消', '仅接口和测速', '同时代理播放'],
        ),
      );
      if (!mounted || choice == null || choice == 0) return;
      if (!await tvAllowLocalEndpoint(context, target.host) || !mounted) return;
      media = choice == 2;
    }
    await GStorage.setting.putAll({
      SettingBoxKey.enableSystemProxy: target != null,
      SettingBoxKey.systemProxyHost: target?.host ?? '',
      SettingBoxKey.systemProxyPort: target?.port.toString() ?? '',
      'tv.proxyMedia': media,
    });
    if (mounted) {
      _refreshOptions();
      if (tvActiveNetwork != tvConfiguredNetwork) {
        SmartDialog.showToast('请重启应用使网络设置生效');
      }
    }
  }

  String get _proxyLabel {
    final config = tvConfiguredNetwork;
    final pending =
        config.proxy != tvActiveNetwork.proxy ||
        config.media != tvActiveNetwork.media;
    final target = config.proxy;
    final label = target == null
        ? Pref.enableSystemProxy
              ? '地址无效，请重新设置'
              : '已关闭'
        : '${target.host}:${target.port} · ${config.media ? '含播放' : '接口和测速'}';
    return pending ? '$label · 重启生效' : label;
  }

  static const _media = MethodChannel('piliplus.tv/media');

  Future<void> _clearPlaybackCache() async {
    try {
      final bytes = await _media.invokeMethod<int>('cacheSize') ?? 0;
      if (!mounted ||
          !await tvConfirm(
            context,
            '清除播放缓存',
            '将移除 ${(bytes / 1048576).toStringAsFixed(1)} MB 点播临时数据及播放地址。已下载的离线视频不受影响。',
          )) {
        return;
      }
      TvPlayInfo.clear();
      final done = await _media.invokeMethod<bool>('cacheClear');
      SmartDialog.showToast(done == true ? '已清除播放缓存' : '当前播放结束后清除缓存');
    } on PlatformException {
      SmartDialog.showToast('播放缓存暂时无法清理');
    }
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
    _flag(
      '智能选择 CDN',
      'tv.smartCdn',
      VideoUtils.cdnService == CDNService.backupUrl,
    ),
    (
      label: 'CDN 设置',
      value:
          tvPref('tv.smartCdn', VideoUtils.cdnService == CDNService.backupUrl)
          ? '智能选择 · 手动选择可固定首选线路'
          : VideoUtils.cdnService.desc,
      action: () async {
        if (Pref.cdnSpeedTest &&
            !await tvConfirm(
              context,
              'CDN 测速',
              '依次下载同一视频的片段，每个节点最多取 2 MB 测速。返回时停止。测速结果仅代表当前网络和样本。'
                  '${tvActiveNetwork.proxy == null
                      ? ''
                      : tvActiveNetwork.media
                      ? '\n测速与播放均经过应用代理。'
                      : '\n测速经过应用代理，播放未使用此代理。'}',
              accept: '开始测速',
            )) {
          return;
        }
        if (!mounted) return;
        final choice = Pref.cdnSpeedTest
            ? await showDialog<CDNService>(
                context: context,
                builder: (_) => const _CdnPanel(),
              )
            : CDNService.values.elementAtOrNull(
                await chooseTv(context, 'CDN 设置', [
                      for (final v in CDNService.values) v.desc,
                    ], initial: VideoUtils.cdnService.index) ??
                    CDNService.values.length,
              );
        if (choice == null) return;
        VideoUtils.cdnService = choice;
        await GStorage.setting.putAll({
          SettingBoxKey.CDNService: choice.name,
          'tv.smartCdn': false,
        });
        if (mounted) _refreshOptions();
      },
    ),
    _switch('CDN 测速', Pref.cdnSpeedTest, SettingBoxKey.cdnSpeedTest),
    (
      label: '自定义首选 CDN',
      value: tvPref('tv.preferredHost', '').isEmpty
          ? '跟随线路选择'
          : tvPref('tv.preferredHost', ''),
      action: () async {
        final host = await tvInput(
          context,
          '优先使用匹配的原始线路',
          initial: tvPref('tv.preferredHost', ''),
          hint: '填写域名，留空取消。仅匹配播放接口返回的地址。',
          validate: (v) =>
              v.isEmpty ||
                  v.length <= 253 &&
                      RegExp(r'^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$').hasMatch(v)
              ? null
              : '只需填写域名',
        );
        if (host == null) return;
        await GStorage.setting.put('tv.preferredHost', host.toLowerCase());
        if (mounted) _refreshOptions();
      },
    ),
    _flag('线路异常自动切换', 'tv.failover', true),
    _flag('音频线路独立切换', 'tv.audioFallback', true),
    _flag('CDN 预连接', 'tv.warmCdn', true),
    (
      label: '清除线路历史记录',
      value: '重置本次运行的测速和失败记录',
      action: () async {
        await _media.invokeMethod<void>('routeReset');
        SmartDialog.showToast('已重置线路记录');
      },
    ),
    _flag('播放地址预加载与缓存', 'tv.preload', true),
    _flag('播放失败自动恢复', 'tv.recover', true),
    _flag('编码异常自动切换', 'tv.autoCodec', true),
    _flag('恢复失败后自动降低画质', 'tv.autoLower'),
    _flag('视频播放缓存', 'tv.cache', true),
    _limit(
      '播放缓存容量',
      'tv.cacheMb',
      tvPref('tv.cacheMb', 512).toDouble(),
      'MB',
      32,
      4096,
      integer: true,
    ),
    (label: '清除播放缓存', value: '查看占用并清理', action: _clearPlaybackCache),
    _flag('播放网络诊断日志', 'tv.flowLog'),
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
      value: _proxyLabel,
      action: _proxy,
    ),
    if (tvRequiresLocalNetworkPermission)
      (
        label: '局域网访问权限',
        value: '本地代理或自建服务',
        action: () async {
          await tvAllowLocalEndpoint(context, null);
        },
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
    _switch(
      '直播弹幕',
      Pref.enableShowLiveDanmaku,
      SettingBoxKey.enableShowLiveDanmaku,
    ),
    _choice(
      'SuperChat (醒目留言) 显示类型',
      Pref.superChatType,
      SuperChatType.values,
      (v) => v.label,
      (v) => GStorage.setting.put(SettingBoxKey.superChatType, v.index),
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

class _CdnPanel extends StatefulWidget {
  const _CdnPanel();

  @override
  State<_CdnPanel> createState() => _CdnPanelState();
}

class _CdnPanelState extends State<_CdnPanel> {
  static const extent = 51.0;
  final scroll = ScrollController();
  int cursor = VideoUtils.cdnService.index;
  final results = <CDNService, TvCdnSample>{};
  TvCdnProbe? probe;
  String? sampleStatus = '正在获取测速样本…';
  CDNService? current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      revealRow(scroll, cursor, extent);
      _run();
    });
  }

  @override
  void dispose() {
    probe?.cancel();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _run({CDNService? only}) async {
    if (probe != null) return;
    final proxy = tvActiveNetwork.proxy;
    final engine = probe = TvCdnProbe(
      userAgent: BrowserUa.pc,
      referer: '${HttpString.baseUrl}/',
      ipv4Only: tvActiveNetwork.ipv4,
      proxy: proxy == null ? null : '${proxy.host}:${proxy.port}',
    );
    setState(() {
      sampleStatus = '正在获取测速样本…';
      if (only == null) results.clear();
    });
    try {
      final urls = await CdnSelectDialog.sampleUrls().timeout(
        const Duration(seconds: 18),
      );
      if (!mounted) return;
      sampleStatus = null;
      for (final node in only == null ? CDNService.values : [only]) {
        if (!mounted) return;
        setState(() => current = node);
        TvCdnSample status;
        try {
          final target = tvCdnTarget(
            VideoUtils.getCdnUrl(urls, defaultCDNService: node),
            node.host,
          );
          status = target == null
              ? const TvCdnSample.error('样本不支持')
              : await engine.sample(target);
        } catch (error) {
          status = TvCdnSample.error(TvCdnProbe.describe(error));
        }
        if (!mounted) return;
        setState(() => results[node] = status);
      }
    } catch (error) {
      if (!mounted) return;
      sampleStatus =
          TvVerification.forPlayback(CdnSelectDialog.sampleCid) != null
          ? '样本需要验证，请返回网络设置完成风控验证'
          : error is TimeoutException
          ? '获取样本超时，按菜单键重试'
          : '未取得视频样本，按菜单键重试';
    } finally {
      engine.cancel();
      probe = null;
      if (mounted) setState(() => current = null);
    }
  }

  bool _confirming = false;
  Future<void> _selectNode(CDNService node) async {
    if (_confirming) return;
    final result = results[node];
    if (node != VideoUtils.cdnService && result != null && !result.usable) {
      _confirming = true;
      try {
        final confirmed = await tvConfirm(
          context,
          '仍使用这个节点？',
          '${node.desc}\n${result.label}\n本次未测到速度，使用后部分视频可能无法播放。可先按菜单键重测。',
          accept: '仍然使用',
        );
        if (!confirmed || !mounted) return;
      } finally {
        _confirming = false;
      }
    }
    if (mounted) Navigator.pop(context, node);
  }

  void _findFastest() {
    final best = TvCdnSample.fastest(results);
    if (best == null) {
      SmartDialog.showToast(probe == null ? '本次没有测到可用速度' : '暂未测到速度，请稍候');
      return;
    }
    setState(() => cursor = best.index);
    revealRow(scroll, cursor, extent);
  }

  void _key(TvKey key) {
    if (_confirming) return;
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.ok:
        _selectNode(CDNService.values[cursor]);
      case TvKey.up || TvKey.down || TvKey.left || TvKey.right:
        final step = switch (key) {
          TvKey.up => -1,
          TvKey.down => 1,
          TvKey.left => -6,
          _ => 6,
        };
        setState(
          () => cursor = (cursor + step).clamp(0, CDNService.values.length - 1),
        );
        revealRow(scroll, cursor, extent);
      case TvKey.menu:
        _run(only: sampleStatus == null ? CDNService.values[cursor] : null);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final fastest = TvCdnSample.fastest(results);
    final measured = results.values.where((s) => s.usable).length;
    return Remote(
      onKey: _key,
      onHold: _findFastest,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 558,
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            decoration: tvPanel(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'CDN 设置',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${results.length} / ${CDNService.values.length}',
                      style: TextStyle(color: accent),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  sampleStatus ??
                      (current == null
                          ? fastest == null
                                ? '本次未测到速度，按菜单键重测选中节点'
                                : '测到速度 $measured 项 · 最快 ${fastest.desc}  ${results[fastest]!.label}'
                          : '正在测速 · ${current!.desc}'),
                  style: const TextStyle(fontSize: 14, color: soft),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemExtent: extent,
                    itemCount: CDNService.values.length,
                    itemBuilder: (_, i) {
                      final node = CDNService.values[i];
                      final selected = cursor == i;
                      final text = node == current
                          ? '测速中…'
                          : results[node]?.label ??
                                (sampleStatus != null && probe == null
                                    ? '未测速'
                                    : '等待');
                      return GestureDetector(
                        onTap: () => _selectNode(node),
                        onLongPress: _findFastest,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            color: selected
                                ? accent
                                : Colors.white.withValues(alpha: .05),
                          ),
                          child: Row(
                            children: [
                              if (node == VideoUtils.cdnService)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                    color: selected ? ink : accent,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  node.desc,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: selected ? ink : Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                text,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: selected
                                      ? ink
                                      : results[node]?.usable == true
                                      ? accent
                                      : soft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '↑↓ 选择   ←→ 翻页   确认 应用   长按确认 定位最快   菜单 重测',
                  style: TextStyle(fontSize: 13, color: soft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

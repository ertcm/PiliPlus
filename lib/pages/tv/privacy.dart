part of 'home.dart';

extension _TvPrivacySettings on _TvHomeState {
  Future<void> _privateMode() async {
    final before = TvPrivacy.current;
    final i = await chooseTv(context, '无痕模式', [
      '关闭',
      '仅本次（完全退出应用后失效）',
      '保存为永久',
    ], initial: before.index);
    if (!mounted || i == null || i == before.index) return;
    final selected = TvPrivacy.values[i];
    try {
      await GStorage.setting.put(TvPrivacy.key, selected.saved);
      TvPrivacy.current = selected;
      if (!mounted) return;
      _resetSearch();
      SmartDialog.showToast(
        selected == TvPrivacy.off ? '已退出无痕模式' : '已进入无痕模式 · ${selected.label}',
      );
    } catch (_) {
      if (mounted) SmartDialog.showToast('无法保存无痕设置，请重试');
    }
  }

  String _roleLabel(Account a) {
    if (!a.isLogin) return '游客模式';
    if (a == Accounts.main && Pref.userInfoCache?.uname?.isNotEmpty == true) {
      return ifLoggedInLabel;
    }
    return 'UID ${a.mid}';
  }

  Future<void> _assign(AccountType role) async {
    if (opening) return;
    final saved = <Account>[AnonymousAccount(), ...Accounts.account.values];
    final current = Accounts.accountMode[role.index];
    final i = await chooseTv(context, '账号模式 · ${role.title}', [
      for (final a in saved) '${current == a ? "当前 · " : ""}${_roleLabel(a)}',
      '添加账号',
    ], initial: saved.indexOf(current));
    if (!mounted || i == null || opening) return;
    if (i == saved.length) {
      final before = Accounts.account.length;
      await _login();
      if (mounted && settings) {
        _refreshOptions();
        if (Accounts.account.length > before && before > 0) await _assign(role);
      }
      return;
    }
    final target = saved[i];
    if (target == current) return;
    final label = _roleLabel(target);
    final yes = await chooseTv(context, '将「${role.title}」切换至$label？', [
      '取消',
      if (role == AccountType.heartbeat && TvPrivacy.active)
        '确认，退出无痕后生效'
      else
        '确认切换',
    ]);
    if (!mounted ||
        yes != 1 ||
        opening ||
        Accounts.accountMode[role.index] != current) {
      return;
    }
    _setOpening(true);
    try {
      await Accounts.set(role, target);
      if (role == AccountType.heartbeat) {
        try {
          await RequestUtils.syncHistoryStatus();
        } catch (_) {
          if (mounted) SmartDialog.showToast('账号已切换，暂时无法同步观看记录暂停状态');
          return;
        }
      }
      if (!mounted) return;
      keyword = '';
      SmartDialog.showToast(
        Accounts.accountMode[role.index] == target
            ? '已更新「${role.title}」'
            : '切换失败，请检查登录状态',
      );
    } catch (_) {
      if (mounted) SmartDialog.showToast('切换失败，请重新检查账号');
    } finally {
      if (mounted) {
        _setOpening(false);
        if (settings) _refreshOptions();
      }
    }
  }

  List<_Option> get _privacyOptions => [
    (label: '无痕模式', value: TvPrivacy.current.label, action: _privateMode),
    for (final role in AccountType.values)
      (
        label: role.title,
        value: role == AccountType.heartbeat && TvPrivacy.active
            ? '无痕 · 暂停记录'
            : _roleLabel(Accounts.accountMode[role.index]),
        action: () => _assign(role),
      ),
    (
      label: '了解账号模式',
      value: '查看',
      action: () => readOnTv(
        context,
        '账号模式详情',
        [
          for (final role in AccountType.values)
            '${role.title}    ${_roleLabel(Accounts.accountMode[role.index])}\n${_roleHelp(role.title)}',
          '无痕模式    ${TvPrivacy.current.label}\n$_privacyHelp',
        ].join('\n\n'),
      ),
    ),
  ];

  String get _privacyHelp =>
      '搜索使用游客身份，不保存本机搜索词、离线进度，也不以登录账号上报观看记录。推荐、视频取流、点赞及评论仍按各自账号执行。';
  String _roleHelp(String name) => switch (name) {
    '主账号' => '个人中心、关注、投稿互动、收藏和消息使用主账号。切换此项会保留其它三项的选择。',
    '视频取流' => '点播画质、会员权限和部分播放进度跟随取流账号。无痕模式下也保留此选择。',
    '记录观看' => '用于上报观看进度和浏览观看记录。选游客后不向登录账号上报，观看记录页可查看主账号的既有记录。无痕期间暂停上报。',
    '推荐' => '影响首页推荐、热门、排行榜、直播和搜索。选游客可单独使用游客推荐。无痕期间搜索始终用游客身份。',
    _ => '',
  };
}

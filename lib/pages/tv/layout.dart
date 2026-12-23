part of 'home.dart';

extension _TvLayout on _TvHomeState {
  List<int> _order(String key, int count, {List<int> keep = const []}) =>
      key == 'tv.buttons'
      ? tvControlOrder(GStorage.setting.get(key))
      : tvVisibleOrder(GStorage.setting.get(key), count, keep);
  List<int> get _channels {
    final ids = _order(
      'tv.navigation',
      Channel.values.length,
      keep: [Channel.home.index, Channel.settings.index],
    );
    if (!tvPref('tv.custom', false)) {
      ids.remove(Channel.custom.index);
    } else if (!ids.contains(Channel.custom.index)) {
      ids.insert(1, Channel.custom.index);
    }
    return ids;
  }

  List<(Channel, int, String)> get _destinations => [
    for (final ch in [
      Channel.home,
      Channel.cinema,
      Channel.live,
      Channel.dynamicFeed,
      Channel.mine,
      Channel.zone,
    ])
      for (final (index, label) in ch.tabs('').indexed)
        if ((ch != Channel.dynamicFeed || index < 2) &&
            (ch != Channel.mine || index <= 6))
          (ch, index, '${ch.title}   /   $label'),
    // Append new sources so saved indices continue to point to the same page.
    (Channel.search, 1, '搜索'),
    (Channel.dynamicFeed, 3, '动态   /   关注 UP 主'),
    (Channel.mine, 7, '我的   /   最近点赞的视频'),
    (Channel.mine, 8, '我的   /   直播观看记录'),
  ];

  List<(int, String)> get _pins =>
      tvPinnedSearches(GStorage.setting.get('tv.pinnedSearches'));
  List<(Channel, int, String)> get _customPages => [
    ..._destinations,
    for (final (kind, word) in _pins)
      (Channel.search, kind, '$word · ${Channel.search.tabs(word)[kind]}'),
  ];
  bool get _custom => rail == Channel.custom.index;
  int get _activeTab => _custom ? customCursor : tab;

  void _bindPage(int id) {
    final destination = _customPages[id];
    customCursor = cursor = id;
    channel = destination.$1;
    keyword = id < _destinations.length
        ? ''
        : _pins[id - _destinations.length].$2;
    filters = const TvSearchFilters();
    parent = null;
  }

  void _showPage(int id) {
    if (!_custom) {
      _selectTab(id);
      return;
    }
    _bindPage(id);
    _selectTab(_customPages[id].$2);
  }

  Future<void> _editCustom() async {
    final pins = _pins;
    final base = _destinations.length;
    final order = _order('tv.pages', base + pins.length);
    final i = await chooseTv(context, '自定义页内容', [
      '栏目排序与显隐',
      '添加搜索栏目',
      if (pins.isNotEmpty) '删除搜索栏目',
    ]);
    if (i == null || !mounted) return;
    if (i == 0) {
      await _reorder('自定义页内容', 'tv.pages', [
        for (final v in _customPages) v.$3,
      ]);
    } else if (i == 1) {
      await _pinSearch();
      return;
    } else {
      final remove = await chooseTv(context, '选择要删除的搜索栏目', [
        for (final v in _customPages.skip(base)) v.$3,
      ]);
      if (remove == null ||
          !mounted ||
          !await tvConfirm(
            context,
            '删除搜索栏目？',
            _customPages[base + remove].$3,
            accept: '删除',
          )) {
        return;
      }
      pins.removeAt(remove);
      await _savePages(pins, tvRemovePage(order, base + remove));
    }
    if (!mounted) return;
    if (_custom) {
      area = _Area.tabs;
      _showPage(_tabs.first);
    } else if (settings) {
      _refreshOptions();
    }
  }

  Future<void> _savePages(List<(int, String)> pins, List<int> ids) =>
      GStorage.setting.putAll({
        'tv.pinnedSearches': [for (final (type, word) in pins) '$type:$word'],
        'tv.pages': ids.isEmpty ? [0] : ids,
        'tv.custom': true,
      });

  Future<void> _pinSearch({bool current = false}) async {
    final pins = _pins;
    final word = current
        ? keyword
        : (await tvInput(context, '固定搜索关键词', maxLength: 60))?.trim();
    if (!mounted || word == null || word.isEmpty) return;
    if (word.length > 60) {
      SmartDialog.showToast('关键词不能超过 60 字');
      return;
    }
    final kind = current
        ? tab - 1
        : await chooseTv(
            context,
            '搜索类型',
            Channel.search.tabs(word).skip(1).toList(),
          );
    if (kind == null || !mounted) return;
    final base = _destinations.length;
    final ids = _order('tv.pages', base + pins.length);
    final entry = (kind + 1, word);
    if (!pins.contains(entry)) {
      if (pins.length >= 24) {
        SmartDialog.showToast('最多固定 24 个搜索栏目');
        return;
      }
      pins.add(entry);
    }
    final id = base + pins.indexOf(entry);
    ids
      ..remove(id)
      ..insert(0, id);
    await _savePages(pins, ids);
    if (!mounted) return;
    if (_custom) {
      area = _Area.tabs;
      _showPage(id);
    } else if (settings) {
      _refreshOptions();
    } else {
      _rebuild();
    }
    SmartDialog.showToast('已固定到自定义页首位');
  }

  List<int> _tabOrder(Channel ch) {
    final count = ch.tabs(keyword).length;
    if (![
      Channel.home,
      Channel.zone,
      Channel.live,
      Channel.mine,
      Channel.cinema,
    ].contains(ch)) {
      return List.generate(count, (i) => i);
    }
    return _order('tv.tabs.${ch.name}', count);
  }

  List<int> get _tabs =>
      _custom ? _order('tv.pages', _customPages.length) : _tabOrder(channel);
  _Option _flag(String title, String key, [bool initial = false]) =>
      _switch(title, tvPref(key, initial), key);
  _Option _select(
    String title,
    String key,
    List<String> values, [
    int initial = 0,
  ]) => _choice(
    title,
    tvPref(key, initial).clamp(0, values.length - 1),
    List.generate(values.length, (i) => i),
    (i) => values[i],
    (i) => GStorage.setting.put(key, i),
  );
  Future<void> _reorder(
    String title,
    String key,
    List<String> labels, {
    List<int> keep = const [],
  }) async {
    var items = _order(key, labels.length, keep: keep);
    var i = 0;
    while (true) {
      if (!mounted) return;
      final all = [
        ...items,
        for (int n = 0; n < labels.length; n++)
          if (!items.contains(n)) n,
      ];
      final pos = await chooseTv(context, title, [
        for (final (row, n) in all.indexed)
          '${items.contains(n) ? row + 1 : "隐藏"}    ${labels[n]}',
        '恢复默认',
        '保存',
      ], initial: i);
      if (!mounted || pos == null) return;
      if (pos == all.length) {
        items = List.generate(labels.length, (i) => i);
        i = 0;
        continue;
      }
      if (pos > all.length) {
        await GStorage.setting.put(key, items);
        if (mounted && settings) _refreshOptions();
        return;
      }
      final n = all[pos];
      i = pos;
      if (!items.contains(n)) {
        items.add(n);
        i = items.length - 1;
        continue;
      }
      final options = [
        '置顶',
        if (pos > 0) '上移',
        if (pos < items.length - 1) '下移',
        if (items.length > 1 && !keep.contains(n)) '隐藏',
      ];
      final command = await chooseTv(context, labels[n], options);
      if (command == null) continue;
      items.remove(n);
      if (options[command] == '隐藏') continue;
      i = switch (options[command]) {
        '上移' => pos - 1,
        '下移' => pos + 1,
        _ => 0,
      };
      items.insert(i, n);
    }
  }

  bool get _homeDetails => tvPref('tv.homeDetail', tvPref('tv.detail', false));

  _Option get _homeClick => _choice(
    '首页封面点击行为',
    _homeDetails,
    const [false, true],
    (details) => details ? '进入详情页' : '直接播放',
    (details) => GStorage.setting.put('tv.homeDetail', details),
  );

  List<_Option> get _generalOptions => [
    _choice(
      '启动页面',
      tvPref('tv.start', 1),
      _channels,
      (n) => Channel.values[n].title,
      (n) => GStorage.setting.put('tv.start', n),
    ),
    _homeClick,
    _choice(
      '其他列表播放前查看详情',
      tvPref('tv.detail', false),
      const [false, true],
      (enabled) => enabled ? '已开启' : '已关闭',
      (enabled) => GStorage.setting.putAll({
        'tv.homeDetail': _homeDetails,
        'tv.detail': enabled,
      }),
    ),
    _select('长按视频卡片', 'tv.holdCard', [
      '更多操作',
      '查看主页',
      '播放',
      '查看详情',
      '加入稍后再看',
      '不感兴趣',
    ]),
    _flag('显示付费内容', 'tv.paid', true),
    _flag('显示预告片', 'tv.preview', true),
    _switch(
      '搜索建议',
      Pref.searchSuggestion,
      SettingBoxKey.searchSuggestion,
      onChanged: (_) => searchPos.invalidate(),
    ),
    _switch(
      '搜索发现',
      Pref.enableSearchRcmd,
      SettingBoxKey.enableSearchRcmd,
      onChanged: (_) => searchPos.invalidate(),
    ),
    _switch(
      '记录搜索历史',
      Pref.recordSearchHistory,
      SettingBoxKey.recordSearchHistory,
    ),
    (
      label: '清空搜索历史',
      value: '${TvFeed.searchHistory.length} 条',
      action: () async {
        if (await chooseTv(context, '清空全部搜索历史？', ['取消', '清空']) == 1) {
          await TvFeed.forgetSearch();
          if (mounted) _refreshOptions();
        }
      },
    ),
  ];

  List<_Option> get _layoutOptions => [
    (
      label: '导航栏自定义',
      value: '排序与显隐',
      action: () => _reorder(
        '导航栏自定义',
        'tv.navigation',
        [
          for (final v in Channel.values)
            if (v != Channel.custom || tvPref('tv.custom', false)) v.title,
        ],
        keep: [
          Channel.home.index,
          Channel.settings.index,
          if (tvPref('tv.custom', false)) Channel.custom.index,
        ],
      ),
    ),
    for (final v in [
      Channel.home,
      Channel.zone,
      Channel.cinema,
      Channel.live,
      Channel.mine,
    ])
      (
        label: v == Channel.home ? '首页栏目排序' : '${v.title}栏目排序',
        value: '${_tabOrder(v).length} 项',
        action: () => _reorder('${v.title}栏目', 'tv.tabs.${v.name}', v.tabs('')),
      ),
    _flag('自定义页', 'tv.custom'),
    if (tvPref('tv.custom', false))
      (label: '自定义页内容', value: '栏目与固定搜索', action: _editCustom),
    _flag('进入内容时收起侧栏', 'tv.collapse', true),
    (
      label: '首页精选大图',
      value: GStorage.setting.get('tvShowcase', defaultValue: true) == true
          ? '已开启'
          : '已关闭',
      action: () {
        GStorage.setting.put(
          'tvShowcase',
          GStorage.setting.get('tvShowcase', defaultValue: true) != true,
        );
        _refreshOptions();
      },
    ),
    _choice(
      '视频网格',
      density,
      [3, 4, 5],
      (n) => '每行 $n 个',
      (n) => GStorage.setting.put('tvColumns', n),
    ),
    for (final item in [
      ('动态每行数量', 'tv.dynCols', 4),
      ('影视每行数量', 'tv.filmCols', 5),
    ])
      _choice(
        item.$1,
        tvPref(item.$2, item.$3),
        [3, 4, 5, 6],
        (n) => '$n 个',
        (n) => GStorage.setting.put(item.$2, n),
      ),
  ];

  List<_Option> get _remoteOptions => [
    _flag('顶部焦点切换栏目', 'tv.followFocus', true),
    _select('返回键焦点', 'tv.back', ['顶部栏目', '左侧导航']),
    (label: '自定义快捷键', value: '播放器', action: _shortcuts),
    _select('下键默认焦点', 'tv.down', tvButtons),
    _flag('双击返回退出播放', 'tv.doubleBack'),
    _choice(
      '快进/快退时长',
      Pref.fastForBackwardDuration,
      [5, 10, 15, 30, 60],
      (v) => '$v 秒',
      (v) => GStorage.setting.put(SettingBoxKey.fastForBackwardDuration, v),
    ),
    _select('长按快进模式', 'tv.holdMode', ['倍率步长', '固定步长', '按视频总时长', '递增加速'], 3),
    _select('按住方向键快进速度', 'tv.scrub', ['与单次相同', '2 倍', '4 倍', '8 倍']),
    _choice(
      '长按固定步长',
      tvPref('tv.holdStep', 15),
      [5, 10, 15, 30, 60],
      (n) => '$n 秒',
      (n) => GStorage.setting.put('tv.holdStep', n),
    ),
    _choice(
      '长按遍历全片时间',
      tvPref('tv.traverse', 30),
      [10, 20, 30, 60, 90],
      (n) => '$n 秒',
      (n) => GStorage.setting.put('tv.traverse', n),
    ),
    _flag('触屏手势', 'tv.touch', true),
  ];

  List<_Option> get _controlOptions => [
    (
      label: '控制栏按钮',
      value: '排序与显隐',
      action: () => _reorder(
        '控制栏按钮',
        'tv.buttons',
        tvButtons,
        keep: tvRequiredControls,
      ),
    ),
    _choice(
      '控制栏显示时间',
      tvPref('tv.timeout', 4),
      [2, 3, 4, 5, 6, 8, 10],
      (n) => '$n 秒',
      (n) => GStorage.setting.put('tv.timeout', n),
    ),
    _flag('播放暂停显示控制栏', 'tv.toggleOsd', true),
    _choice(
      '底部进度条展示',
      Pref.btmProgressBehavior,
      BtmProgressBehavior.values,
      (v) => v.label,
      (v) => GStorage.setting.put(SettingBoxKey.btmProgressBehavior, v.index),
    ),
    _switch('显示高能进度条', Pref.showDmChart, SettingBoxKey.showDmChart),
    _switch('滑动跳转预览视频缩略图', Pref.showSeekPreview, SettingBoxKey.showSeekPreview),
    _select('预览缩略图大小', 'tv.previewSize', ['小', '中', '大'], 1),
    _flag('常驻时钟', 'tv.clock', true),
    _flag('在线人数常驻', 'tv.online', true),
    _flag('播放信息常驻', 'tv.stats'),
    _flag('UP 关注卡片', 'tv.author', true),
  ];

  Future<void> _shortcuts() async {
    const keys = ['上键', '下键', '长按确认', '菜单键', '上一首', '下一首'];
    while (true) {
      if (!mounted) return;
      final i = await chooseTv(context, '自定义快捷键', [
        for (final (i, v) in keys.indexed)
          '$v    ${tvShortcuts[tvPref("tv.key.$i", 0)]}',
        '恢复默认',
      ]);
      if (i == null || !mounted) return;
      if (i == keys.length) {
        await GStorage.setting.deleteAll([
          for (int j = 0; j < keys.length; j++) 'tv.key.$j',
        ]);
        continue;
      }
      final j = await chooseTv(
        context,
        keys[i],
        tvShortcuts,
        initial: tvPref('tv.key.$i', 0),
      );
      if (j != null) await GStorage.setting.put('tv.key.$i', j);
    }
  }
}

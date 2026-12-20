part of 'home.dart';

extension _Cinema on _TvHomeState {
  int get _filmType => Channel.seasons[tab].seasonType!;
  List<String> get _filmBarItems => [
    '索引筛选',
    '排序',
    if (_filmType == 1 || _filmType == 4) ...['追番时间表', '我的追番'] else '我的追剧',
    if (feed.indexFilters.isNotEmpty) '重置',
  ];
  Widget _cinemaBar() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
    child: Row(
      children: [
        for (final (i, label) in _filmBarItems.indexed)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TvButton(
              label,
              focused: area == _Area.filters && filterFocus == i,
              selected: switch (i) {
                0 => feed.indexFilters.keys.any(
                  (key) => key != 'order' && key != 'sort',
                ),
                1 => feed.indexFilters.containsKey('order'),
                _ => false,
              },
              onTap: () => _pickCinema(i),
            ),
          ),
        Expanded(
          child: Text(
            feed.indexLabels.values.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: TvLook.hint, fontSize: 14),
          ),
        ),
      ],
    ),
  );

  Future<void> _pickCinema(int choice) => tvGuard(() async {
    if (channel != Channel.cinema ||
        opening ||
        choice < 0 ||
        choice >= _filmBarItems.length) {
      return;
    }
    final source = feed;
    final type = _filmType;
    final command = _filmBarItems[choice];
    switch (command) {
      case '追番时间表':
        return _calendar();
      case '我的追番':
        _jump(Channel.mine, 3);
        return;
      case '我的追剧':
        _jump(Channel.mine, 4);
        return;
      case '重置':
        filterFocus = 0;
        _selectTab(tab, indexFilters: {}, indexLabels: {});
        return;
    }
    final data = await _cinemaData(
      () async => (await PgcHttp.pgcIndexCondition(
        seasonType: type,
        type: 0,
      )).data,
    );
    if (data == null || !mounted || !_stillOnFilm(source)) return;
    final params = {...feed.indexFilters}, tags = {...feed.indexLabels};
    final orders = [
      for (final order in data.order ?? [])
        if (order.field?.trim().isNotEmpty == true) order,
    ];
    final groups = [
      for (final g in data.filter ?? [])
        if (g.field?.isNotEmpty == true && g.values?.isNotEmpty == true) g,
    ];
    if (command == '排序') {
      if (orders.isEmpty) {
        SmartDialog.showToast('暂无排序方式');
        return;
      }
      final i = await chooseTv(
        context,
        '排序',
        [for (final g in orders) g.name ?? '默认'],
        initial: math.max(
          0,
          orders.indexWhere(
            (e) =>
                tvFilmOrder(e) ==
                (
                  order: params['order'] ?? '3',
                  sort: params['sort'] ?? '0',
                ),
          ),
        ),
      );
      if (i == null || !mounted || !_stillOnFilm(source)) return;
      final order = tvFilmOrder(orders[i]);
      params['order'] = order.order;
      params['sort'] = order.sort;
      tags['order'] = orders[i].name ?? '默认';
    } else {
      if (groups.isEmpty) {
        SmartDialog.showToast('暂无筛选项');
        return;
      }
      int focus = 0;
      while (true) {
        if (!mounted || !_stillOnFilm(source)) return;
        final index = await chooseTv(context, '${labels[tab]} · 索引筛选', [
          '应用筛选',
          for (final g in groups)
            '${g.name}    ${tags[g.field] ?? g.values!.first.name ?? "全部"}',
          '清除筛选',
        ], initial: focus);
        if (index == null || !mounted || !_stillOnFilm(source)) return;
        if (index == 0) break;
        if (index > groups.length) {
          params.clear();
          tags.clear();
          focus = 0;
          continue;
        }
        final group = groups[index - 1], values = group.values!;
        final key = group.field!;
        focus = index;
        final i = await chooseTv(
          context,
          group.name ?? '筛选',
          [for (final v in values) v.name ?? '不限'],
          initial: math.max(
            0,
            values.indexWhere((e) => e.keyword == params[key]),
          ),
        );
        if (i == null) continue;
        if (i == 0) {
          params.remove(key);
          tags.remove(key);
        } else {
          params[key] = values[i].keyword ?? '-1';
          tags[key] = values[i].name ?? '';
        }
      }
    }
    if (!mounted || !_stillOnFilm(source)) return;
    area = _Area.content;
    _selectTab(tab, indexFilters: params, indexLabels: tags);
  });

  bool _stillOnFilm(TvFeed source) =>
      feed == source &&
      source.accountSession == Accounts.mainSession &&
      ModalRoute.isCurrentOf(context) == true;

  // Resolving a filter or schedule follows the same cancellation rules as
  // opening a season. In particular Back cancels the pending dialog.
  Future<T?> _cinemaData<T extends Object>(Future<T> Function() request) async {
    T? result;
    await _resolveCard((current) async {
      final value = await request();
      if (current()) result = value;
    });
    return result;
  }

  Future<void> _calendar() async {
    final source = feed;
    Future<TvCalendar> fetch({TvCalendar? previous, bool refresh = false}) =>
        TvCalendar.load(
          (t) async => (await PgcHttp.pgcTimeline(
            types: t,
            before: 6,
            after: 6,
          )).dataOrNull,
          previous: previous,
          refresh: refresh,
        );
    final initial = await _cinemaData(fetch);
    if (initial == null) return;
    TvCalendar calendar = initial;
    var following = false;
    String? focused;
    while (true) {
      if (!mounted || !_stillOnFilm(source)) return;
      final dates = calendar.days;
      final missing = calendar.missing;
      if (dates.isEmpty && missing.isEmpty) {
        SmartDialog.showToast('暂无追番时间表');
        return;
      }
      focused ??= dates.where((d) => d.today).firstOrNull?.date;
      final when = math.max(0, dates.indexWhere((v) => v.date == focused));
      final heading = following ? '追番时间表 · 已追番' : '追番时间表';
      final unavailable = calendar.stale ? '未更新' : '加载失败';
      final picked = await chooseTv(
        context,
        missing.isEmpty ? heading : '$heading · $missing$unavailable',
        [
          if (dates.isNotEmpty) ...[
            following ? '显示全部作品' : '只看已追番',
            for (final day in dates)
              '${day.label}     ${day.episodes(following).length} 条更新',
          ],
          missing.isNotEmpty ? '重新加载$missing' : '刷新时间表',
        ],
        initial: dates.isEmpty ? 0 : when + 1,
      );
      if (picked == null || !mounted || !_stillOnFilm(source)) return;
      if (dates.isEmpty || picked > dates.length) {
        final result = await _cinemaData(
          () => fetch(previous: calendar, refresh: missing.isEmpty),
        );
        if (result == null) return;
        calendar = result;
        continue;
      }
      if (picked == 0) {
        following = !following;
        continue;
      }
      final date = dates[picked - 1].date;
      focused = date;
      var cached = true, opened = true;
      final title = '追番时间表   /   $date${following ? " · 已追番" : ""}';
      try {
        await openShelf(
          context,
          TvShelf(
            title: title,
            empty: following ? '当天没有已追番的更新' : '当天暂无更新',
            load: (_) async {
              if (!cached) {
                final update = await fetch(previous: calendar, refresh: true);
                if (!opened ||
                    !mounted ||
                    feed != source ||
                    source.accountSession != Accounts.mainSession) {
                  return const ShelfBatch([]);
                }
                calendar = update;
                if (update.unavailable) throw StateError('时间表刷新失败');
              }
              cached = false;
              final day = calendar.days
                  .where((day) => day.date == date)
                  .firstOrNull;
              return ShelfBatch(
                [
                  for (final ep in day?.episodes(following) ?? const [])
                    ShelfEntry(
                      ep.title ?? '未命名剧集',
                      id:
                          ep.episodeId ??
                          (ep.seasonId, ep.pubIndex, ep.pubTime),
                      info:
                          '${ep.pubTime ?? ""}     ${ep.pubIndex ?? ""}    ${ep.follow == 1 ? "已追番" : ""}',
                      image: ep.cover,
                      verb: ep.episodeId == null ? '查看番剧' : '查看剧集',
                      open: (page) => PageUtils.viewPgc(
                        seasonId: ep.seasonId,
                        epId: ep.episodeId,
                        current: () =>
                            page.mounted &&
                            ModalRoute.isCurrentOf(page) == true &&
                            source.accountSession == Accounts.mainSession,
                      ),
                    ),
                ],
                heading: calendar.missing.isEmpty
                    ? title
                    : '$title · ${calendar.missing}未更新',
              );
            },
          ),
        );
      } finally {
        opened = false;
      }
    }
  }
}

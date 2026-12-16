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
              selected: i == 0 && feed.indexFilters.isNotEmpty,
              onTap: () => _pickCinema(i),
            ),
          ),
        Expanded(
          child: Text(
            feed.indexLabels.values.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: soft, fontSize: 14),
          ),
        ),
      ],
    ),
  );

  Future<void> _pickCinema(int choice) => tvGuard(() async {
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
    final data = (await PgcHttp.pgcIndexCondition(
      seasonType: type,
      type: 0,
    )).data;
    if (!mounted || source != feed) return;
    final params = {...feed.indexFilters}, tags = {...feed.indexLabels};
    final orders = data.order ?? [];
    final groups = [
      for (final g in data.filter ?? [])
        if (g.field != null && g.values?.isNotEmpty == true) g,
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
          orders.indexWhere((e) => e.field == params['order']),
        ),
      );
      if (i == null) return;
      params['order'] = orders[i].field ?? '3';
      tags['order'] = orders[i].name ?? '';
    } else {
      if (groups.isEmpty) {
        SmartDialog.showToast('暂无筛选项');
        return;
      }
      int focus = 0;
      while (true) {
        if (!mounted || source != feed) return;
        final index = await chooseTv(context, '${labels[tab]} · 索引筛选', [
          '应用筛选',
          for (final g in groups)
            '${g.name}    ${tags[g.field] ?? g.values!.first.name ?? "全部"}',
          '清除筛选',
        ], initial: focus);
        if (index == null || !mounted) return;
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
    if (!mounted || feed != source) return;
    area = _Area.content;
    _selectTab(tab, indexFilters: params, indexLabels: tags);
  });

  Future<void> _calendar() async {
    final data = await Future.wait([
      for (final t in [1, 4])
        PgcHttp.pgcTimeline(types: t, before: 6, after: 6),
    ]);
    if (!mounted) return;
    final days = [for (final v in data) ...?v.dataOrNull];
    final dates = {
      for (final d in days)
        if (d.date != null) d.date!: d,
    }.values.toList()..sort((a, b) => (a.dateTs ?? 0).compareTo(b.dateTs ?? 0));
    if (dates.isEmpty) {
      SmartDialog.showToast('暂无追番时间表');
      return;
    }
    bool following = false;
    int when = math.max(0, dates.indexWhere((v) => v.isToday == 1));
    while (true) {
      if (!mounted) return;
      final picked = await chooseTv(context, '追番时间表', [
        following ? '显示全部作品' : '只看已追番',
        for (final d in dates)
          '${d.isToday == 1 ? "今天   " : ""}${d.date}  ·  星期${"日一二三四五六"[(d.dayOfWeek ?? 0) % 7]}',
      ], initial: when + 1);
      if (picked == null || !mounted) return;
      if (picked == 0) {
        following = !following;
        continue;
      }
      when = picked - 1;
      final date = dates[when].date;
      final eps = [
        for (final d in days)
          if (d.date == date)
            for (final ep in d.episodes ?? [])
              if (!following || ep.follow == 1) ep,
      ]..sort((a, b) => (a.pubTime ?? '').compareTo(b.pubTime ?? ''));
      await openShelf(
        context,
        TvShelf(
          title: '追番时间表   /   $date',
          empty: following ? '当天没有已追番的更新' : '当天暂无更新',
          load: (_) async => ShelfBatch([
            for (final ep in eps)
              ShelfEntry(
                ep.title ?? '',
                info:
                    '${ep.pubTime ?? ""}     ${ep.pubIndex ?? ""}    ${ep.follow == 1 ? "已追番" : ""}',
                image: ep.cover,
                verb: '查看剧集',
                open: (_) async {
                  await PageUtils.viewPgc(
                    seasonId: ep.seasonId,
                    epId: (ep.episodeId ?? 0) > 0 ? ep.episodeId : null,
                  );
                },
              ),
          ]),
        ),
      );
    }
  }
}

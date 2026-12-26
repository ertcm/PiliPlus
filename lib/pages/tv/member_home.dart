part of 'people.dart';

class _MemberHome extends StatefulWidget {
  const _MemberHome(this.mid, this.hot, this.onRelation);
  final int mid;
  final bool hot;
  final ValueChanged<int>? onRelation;

  @override
  State<_MemberHome> createState() => _MemberHomeState();
}

enum _SpaceFocus { category, tools, section, list }

class _MemberHomeState extends State<_MemberHome> {
  static const sections = ['视频', '合集/列表', '图文'];
  final reload = ValueNotifier(0);
  final pages = <int, TvShelf>{};
  int active = 1, lastUpload = 1;
  var focus = _SpaceFocus.category;
  MemberCardInfoData? card;
  int get mid => widget.mid;
  String? get name => card?.card?.name;
  TvShelfController get current => pages[active]!.controller!;

  @override
  void initState() {
    super.initState();
    pages[active] = _page(active);
    _profile();
  }

  Future<void> _profile() async {
    try {
      final result = await MemberHttp.memberCardInfo(mid: mid);
      if (mounted && result.isSuccess) setState(() => card = result.data);
    } catch (_) {
      // Profile metadata is optional. Each tab has an independent request.
    }
  }

  @override
  void dispose() {
    reload.dispose();
    super.dispose();
  }

  _SpaceFocus get above =>
      active == 0 ? _SpaceFocus.category : _SpaceFocus.section;

  TvShelf _page(int i) {
    final ctl = TvShelfController(
      onHeader: () => _move(above),
      onContent: () => _move(_SpaceFocus.list),
    );
    final common = <String, ShelfAction>{
      if (mid != Accounts.main.mid) ...{
        '关注管理': (ctx) =>
            tvManageRelation(ctx, mid, onChanged: widget.onRelation),
        '举报用户': (ctx) => tvReportMember(ctx, mid),
      },
    };
    return switch (i) {
      0 => _dynamicShelf(mid, reload, controller: ctl, common: common),
      1 => _uploads(
        mid,
        widget.hot,
        null,
        widget.onRelation,
        controller: ctl,
        author: () => name,
        common: common,
      ),
      2 => TvShelf(
        controller: ctl,
        title: '全部合集/列表',
        icon: Icons.video_library_outlined,
        empty: '暂无公开合集或列表',
        tools: common,
        load: (page) async => tvMemberCollections(
          (await MemberHttp.seasonSeriesList(mid: mid, pn: page)).data,
          mid,
          page,
        ),
      ),
      _ => _opus(mid, () => name, controller: ctl, common: common),
    };
  }

  void _move(_SpaceFocus next, [int? tab]) {
    if (tab != null && tab != active) {
      current.focusContent(false);
      active = tab;
      if (tab != 0) lastUpload = tab;
      pages.putIfAbsent(tab, () => _page(tab));
    }
    current.focusContent(next == _SpaceFocus.list);
    setState(() => focus = next);
  }

  void _key(TvKey key) {
    if (key == .back || key == .menu || focus == .list) {
      current.handleKey(key);
      return;
    }
    if (key == .ok || key == .play || key == .toggle) {
      if (focus == .tools) {
        current.showMenu();
      } else {
        _move(focus == .category && active > 0 ? .section : .list);
      }
      return;
    }
    switch (key) {
      case .down:
        _move(
          focus == .section
              ? .list
              : above == .category
              ? .list
              : .section,
        );
      case .up:
        _move(.category);
      case .left || .right:
        final left = key == .left;
        if (focus == .section) {
          _move(.section, (active + (left ? -1 : 1)).clamp(1, sections.length));
        } else if (focus == .tools) {
          if (left) _move(.category);
        } else if (left) {
          _move(.category, 0);
        } else if (active == 0) {
          _move(.category, lastUpload);
        } else {
          _move(.tools);
        }
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    onHold: () => current.showMenu(row: focus == .list),
    child: Material(
      color: TvLook.base,
      child: TvBackdrop(
        child: TvStage(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 21, 36, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    SizedBox.square(
                      dimension: 48,
                      child: ClipOval(
                        child: TvCover(card?.card?.face, avatar: true),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name ?? 'UID $mid',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            [
                              if (name != null) 'UID $mid',
                              if (card?.follower != null)
                                '粉丝 ${card!.follower}',
                              if (card?.archiveCount != null)
                                '投稿 ${card!.archiveCount}',
                            ].join('     '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: TvLook.hint, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    for (final i in [0, 1]) ...[
                      TvButton(
                        i == 0 ? '动态' : '投稿',
                        icon: i == 0
                            ? Icons.explore_outlined
                            : Icons.video_library_outlined,
                        focused:
                            focus == .category && (active == 0) == (i == 0),
                        selected: (active == 0) == (i == 0),
                        onTap: () => _move(.category, i == 0 ? 0 : lastUpload),
                      ),
                      const SizedBox(width: 10),
                    ],
                    TvButton(
                      '更多操作',
                      icon: Icons.more_horiz,
                      focused: focus == .tools,
                      onTap: () => current.showMenu(),
                    ),
                  ],
                ),
                if (active > 0) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (var i = 1; i <= sections.length; i++) ...[
                        TvButton(
                          sections[i - 1],
                          focused: focus == .section && i == active,
                          selected: i == active,
                          onTap: () => _move(.section, i),
                        ),
                        const SizedBox(width: 10),
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Expanded(
                  child: IndexedStack(
                    index: active,
                    sizing: StackFit.expand,
                    children: [
                      for (var i = 0; i <= sections.length; i++)
                        TickerMode(
                          enabled: active == i,
                          child: pages[i] ?? const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

ShelfBatch tvMemberCollections(SpaceSsData data, int mid, int page) {
  final entries = <ShelfEntry>[];
  final groups = [...?data.seasonsList, ...?data.seriesList];
  for (final group in groups) {
    final meta = group.meta;
    if (meta == null) continue;
    final season = int.tryParse('${meta.seasonId}') ?? 0;
    final id = season > 0 ? season : int.tryParse('${meta.seriesId}') ?? 0;
    if (id <= 0) continue;
    final kind = season > 0 ? '合集' : '列表';
    final title = meta.name?.trim().isNotEmpty == true
        ? meta.name!.trim()
        : '$kind $id';
    entries.add(
      ShelfEntry(
        title,
        id: (kind, id),
        image: meta.cover,
        info: [
          kind,
          if (meta.total != null) '${meta.total} 个视频',
          ?tvPublishedDate(meta.ptime),
        ].join('    ·    '),
        verb: '查看$kind',
        open: (ctx) => openShelf(
          ctx,
          TvShelf(
            title: '$kind   /   $title',
            empty: '暂无公开作品',
            load: (pn) async {
              final result = (await MemberHttp.seasonSeriesWeb(
                type: season > 0 ? .season : .series,
                mid: mid,
                id: id,
                pn: pn,
              )).data;
              final videos = result.archives ?? const [];
              return ShelfBatch(
                [
                  for (final video in videos)
                    if (IdUtils.videoId(video.bvid, aid: video.aid)
                        case final bv?)
                      _video(
                        video.title,
                        bv,
                        video.cover,
                        duration: video.duration,
                        published: video.pubdate,
                        summary: title,
                      ),
                ],
                more: tvPeopleMore(
                  page: pn,
                  pageSize: 30,
                  received: videos.length,
                  total: result.page?.total ?? meta.total,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
  return ShelfBatch(
    entries,
    more: tvPeopleMore(
      page: page,
      pageSize: 10,
      received: groups.length,
      total: data.page?.total,
    ),
  );
}

part of 'home.dart';

extension _Library on _TvHomeState {
  bool get _inLibrary => channel == Channel.mine && (tab == 1 || tab == 2);
  bool get _listSearch =>
      channel == Channel.mine &&
      feed.librarySearch.isNotEmpty &&
      (_historyList || tab == 1 || tab == 2 && feed.folder != null);
  bool get _noListMatches =>
      _listSearch &&
      !feed.busy &&
      !feed.loginRequired &&
      feed.items.isEmpty &&
      !feed.filteredPage &&
      feed.error == null;

  void _clearListSearch() {
    if (!_listSearch) return;
    area = _Area.content;
    _selectTab(tab, folder: feed.folder, librarySearch: '');
  }

  Widget _libraryStatus(Color accent) {
    final other =
        _historyList &&
        feed.historyOwner.isLogin &&
        feed.historyOwner != Accounts.main;
    final showHint = _historyFocused;
    if (!other && !_listSearch && !showHint && !_inLibrary) {
      return const SizedBox.shrink();
    }
    final remapped =
        area == _Area.content &&
        feed.items.isNotEmpty &&
        tvPref('tv.holdCard', 0) != 0;
    return Container(
      constraints: const BoxConstraints(maxWidth: 218),
      margin: const EdgeInsets.only(right: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (other)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '记录观看 · UID ${feed.historyOwner.mid}',
                style: TextStyle(color: accent, fontSize: 13),
              ),
            ),
          if (_listSearch)
            GestureDetector(
              onTap: _clearListSearch,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search_rounded, size: 17, color: accent),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      feed.librarySearch,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '返回清除',
                    style: TextStyle(color: TvLook.hint, fontSize: 13),
                  ),
                ],
              ),
            )
          else if (showHint)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                remapped ? '长按菜单搜索 · 页签长按确认管理' : '长按菜单搜索 · 长按确认管理',
                style: TextStyle(color: TvLook.hint, fontSize: 13),
              ),
            )
          else if (_inLibrary)
            Text(
              _libraryHint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: feed.customLibrary ? accent : TvLook.hint,
                fontSize: 13,
              ),
            ),
        ],
      ),
    );
  }

  String get _libraryHint {
    if (tab == 2 && feed.folder == null) {
      return feed.items.isEmpty ? '长按菜单 · 新建收藏夹' : '$_moreHold · 管理收藏夹';
    }
    if (feed.items.isEmpty && feed.librarySearch.isEmpty && !feed.unfinished) {
      return '长按菜单 · 搜索和排序';
    }
    if (feed.unfinished) {
      return '未看完 · ${feed.librarySearch.isEmpty ? "长按菜单筛选" : feed.librarySearch}';
    }
    if (feed.librarySearch.isNotEmpty) return '搜索 · ${feed.librarySearch}';
    if (feed.libraryOrder > 0) {
      return tab == 1 ? '最早添加' : FavOrderType.values[feed.libraryOrder].label;
    }
    return '$_moreHold · 多选和播放全部';
  }

  bool _validLibrary(TvFeed source) =>
      mounted &&
      source == feed &&
      Accounts.main.isLogin &&
      source.accountSession == Accounts.mainSession;

  // A nested details page or player can edit the list. Apply confirmed
  // removals to the visible grid without losing the focused neighbour.
  void _syncLater(TvFeed source) {
    if (!_validLibrary(source) ||
        source.tab != 1 ||
        source.channel != Channel.mine) {
      return;
    }
    final changes = TvLater.current;
    if (source.laterRevision == changes.revision && !source.unfinished) return;
    if (source.laterRevision < changes.lastAddition) {
      // A new item may be at either end or excluded by the active filters.
      _selectTab(1);
      return;
    }
    source.laterRevision = changes.revision;
    final next = source.reconcileLater(changes, index);
    if (next == null) return;
    index = next;
    _rebuild();
    _revealLibrary(source);
    if (source.more && source.items.length - index < columns * 3) {
      unawaited(_load());
    }
  }

  Map<String, Future<void> Function()> _libraryActions(TvItem? item) {
    if (!_inLibrary || !Accounts.main.isLogin) return const {};
    if (tab == 2 && feed.folder == null) {
      return {
        '新建收藏夹': () => _runLibrary((source) => _folderEditor(source, null)),
        if (item != null && item.folder != null) ...{
          '编辑收藏夹': () =>
              _runLibrary((source) => _folderEditor(source, item.folder)),
          if (!item.defaultFolder && (feed.more || feed.items.length > 2))
            '收藏夹排序': () =>
                _runLibrary((source) => _folderOrder(source, item.folder!)),
          if (!item.defaultFolder)
            '删除收藏夹': () =>
                _runLibrary((source) => _deleteFolder(source, item.folder!)),
        },
      };
    }
    return {
      if (item != null && _resource(item) != null)
        '多选': () => _runLibrary((source) => _batch(source, item)),
      if (tab == 1)
        '筛选    ${feed.unfinished ? "未看完" : "全部"}': () async {
          final choice = await chooseTv(context, '稍后再看', [
            '全部',
            '未看完',
          ], initial: feed.unfinished ? 1 : 0);
          if (mounted && choice != null && (choice == 1) != feed.unfinished) {
            _selectTab(tab, unfinished: choice == 1);
          }
        },
      tab == 1 ? '搜索稍后再看' : '搜索收藏夹': _librarySearch,
      if (feed.librarySearch.isNotEmpty) '清除搜索': () async => _clearListSearch(),
      '排序': () => _libraryOrder(item),
    };
  }

  Future<void> _runLibrary(Future<bool> Function(TvFeed source) run) async {
    final source = feed;
    if (opening || !_validLibrary(source)) return;
    _setOpening(true);
    try {
      if (!await run(source) || !_validLibrary(source)) return;
      if (tab == 2 && source.folder == null) {
        final updated = TvFeed(Channel.mine, 2);
        final focus = index < 0
            ? null
            : source.items.elementAtOrNull(index)?.identity;
        while (_validLibrary(source) &&
            updated.more &&
            updated.items.length <= index) {
          await updated.load();
          if (updated.error != null || updated.loginRequired) break;
        }
        if (!_validLibrary(source)) return;
        if (updated.error != null) {
          SmartDialog.showToast('收藏夹已变更，按菜单刷新列表');
          return;
        }
        final match = updated.items.indexWhere((e) => e.identity == focus);
        feed = updated;
        index = match >= 0
            ? match
            : index.clamp(0, math.max(0, updated.items.length - 1));
        _rebuild();
        _revealLibrary(updated);
      }
    } catch (_) {
      if (mounted) SmartDialog.showToast('操作未完成，请刷新后核对');
    } finally {
      if (mounted) _setOpening(false);
    }
  }

  void _revealLibrary(TvFeed source) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_validLibrary(source) && source.items.isNotEmpty) _reveal();
    });
  }

  // The list endpoints may still be serving the old folder immediately
  // after a successful write. Refresh only changed cards and never replace
  // an already newer shelf or the current selection.
  Future<void> _updateFolders(TvFeed shelf, Set<int> ids) async {
    shelf.pendingFolders.addAll(ids);
    final ticket = ++shelf.folderRevision;
    bool current() =>
        mounted &&
        (shelf == parent || shelf == feed) &&
        ticket == shelf.folderRevision &&
        Accounts.main.isLogin &&
        shelf.account == Accounts.main.mid;
    await Future<void>.delayed(const Duration(milliseconds: 950));
    if (!current()) return;
    for (final id in shelf.pendingFolders.toList()) {
      if (!current()) return;
      final i = shelf.items.indexWhere((v) => v.folder == id);
      if (i < 0) continue;
      try {
        final info = (await FavHttp.favFolderInfo(mediaId: id)).data;
        if (!current()) return;
        if (info.id != id ||
            info.mid != shelf.account ||
            info.attr < 0 ||
            info.title.isEmpty) {
          continue;
        }
        if (i < shelf.items.length && shelf.items[i].folder == id) {
          shelf.items[i] = TvItem.favoriteFolder(info);
          if (shelf == feed) _rebuild();
        }
      } catch (_) {
        // The completed write must not be repeated when this read fails.
      }
    }
    if (current()) shelf.pendingFolders.clear();
  }

  Future<void> _librarySearch() async {
    final source = feed;
    if (!source.currentAccount || feed.loginRequired) return;
    final term = await tvInput(
      context,
      switch (tab) {
        0 => '搜索观看记录',
        8 => '搜索全部观看记录',
        1 => '搜索稍后再看',
        _ => '搜索收藏夹',
      },
      initial: source.librarySearch,
      hint: _historyList ? '输入标题或 UP 主，留空显示全部' : '输入关键词，留空显示全部',
      search: true,
      maxLength: 120,
    );
    if (term != null && mounted && source == feed && source.currentAccount) {
      area = _Area.content;
      _selectTab(source.tab, folder: source.folder, librarySearch: term.trim());
    }
  }

  Future<void> _libraryOrder(TvItem? item) async {
    final later = tab == 1;
    final choices = [
      if (later) ...[
        '最近添加',
        '最早添加',
      ] else ...[
        for (final type in FavOrderType.values) type.label,
      ],
      if (!later &&
          item?.favResource != null &&
          !feed.customLibrary &&
          (feed.items.length > 1 || feed.more))
        '调整当前视频位置',
    ];
    final i = await chooseTv(
      context,
      '排序',
      choices,
      initial: feed.libraryOrder,
    );
    if (i == null || !mounted) return;
    if (!later && i == FavOrderType.values.length) {
      await _runLibrary((source) => _batch(source, item!, sort: true));
    } else if (i != feed.libraryOrder) {
      _selectTab(tab, folder: feed.folder, libraryOrder: i);
    }
  }

  Future<bool> _response(LoadingState result, String done) async {
    if (!result.isSuccess) {
      await result.toast();
      return false;
    }
    SmartDialog.showToast(done);
    return true;
  }

  Future<FavFolderInfo?> _ownedFolder(TvFeed source, int id) async {
    final result = await FavHttp.favFolderInfo(mediaId: id);
    if (!_validLibrary(source)) return null;
    if (!result.isSuccess) {
      await result.toast();
      return null;
    }
    final info = result.data;
    if (info.id != id ||
        (info.mid != 0 ? info.mid : info.upper?.mid) != source.account ||
        info.attr < 0) {
      SmartDialog.showToast('只能管理当前账号的收藏夹');
      return null;
    }
    return info;
  }

  Future<bool> _folderEditor(TvFeed source, int? id) async {
    final info = id == null ? null : await _ownedFolder(source, id);
    if ((id != null && info == null) || !_validLibrary(source)) return false;
    final fixed = BiliUtils.isDefaultFav(info?.attr);
    String name = info?.title ?? '', intro = info?.intro ?? '';
    bool public = info != null && BiliUtils.isPublicFav(info.attr);
    int cursor = 0;
    final title = id == null ? '新建收藏夹' : '编辑收藏夹';
    while (mounted && _validLibrary(source)) {
      final privacy = public ? '公开' : '私密';
      final options = [
        if (!fixed) ...[
          '名称    ${name.isEmpty ? "未填写" : name}',
          '简介    ${intro.isEmpty ? "未填写" : intro}',
        ],
        '可见性    $privacy',
        '保存',
      ];
      if (!mounted) return false;
      final i = await chooseTv(
        context,
        fixed ? '$title · $name' : title,
        options,
        initial: cursor,
      );
      if (i == null || !mounted || !_validLibrary(source)) return false;
      cursor = i;
      if (i == options.length - 1) {
        if (name.trim().isEmpty) {
          SmartDialog.showToast('名称不能为空');
          cursor = 0;
          continue;
        }
        return tvConfirmLibrary(
          context,
          '$title · $privacy',
          '《$name》\n\n$intro',
          '确认保存',
          () async {
            if (!_validLibrary(source)) return false;
            final res = await FavHttp.addOrEditFolder(
              isAdd: id == null,
              mediaId: id,
              title: name,
              privacy: public ? 0 : 1,
              cover: info?.cover ?? '',
              intro: intro,
            );
            return _response(res, '已保存收藏夹');
          },
        );
      } else if (i == options.length - 2) {
        final p = await chooseTv(context, '可见性', [
          '私密',
          '公开',
        ], initial: public ? 1 : 0);
        if (p != null) public = p == 1;
      } else if (i == 0) {
        name =
            await tvInput(
              context,
              '收藏夹名称',
              initial: name,
              maxLength: 20,
              validate: (s) => s.trim().isEmpty ? '请输入名称' : null,
            ) ??
            name;
      } else {
        intro =
            await tvInput(context, '收藏夹简介', initial: intro, maxLength: 200) ??
            intro;
      }
    }
    return false;
  }

  Future<bool> _deleteFolder(TvFeed source, int id) async {
    final info = await _ownedFolder(source, id);
    if (info == null || !mounted) return false;
    if (BiliUtils.isDefaultFav(info.attr)) {
      SmartDialog.showToast('默认收藏夹不能删除');
      return false;
    }
    return tvConfirmLibrary(
      context,
      '删除收藏夹',
      '《${info.title}》\n\n将删除这个收藏夹及其中的 ${info.mediaCount} 条收藏记录。此操作无法恢复。',
      '确认删除',
      () async {
        if (!_validLibrary(source)) return false;
        return _response(
          await FavHttp.deleteFolder(mediaIds: id.toString()),
          '收藏夹已删除',
        );
      },
    );
  }

  Future<List<FavFolderInfo>> _folders(TvFeed source) async {
    final data = (await FavHttp.allFavFolders(source.account)).data;
    return [
      for (final f in data.list ?? const <FavFolderInfo>[])
        if (f.id > 0 &&
            (f.mid == 0 || f.mid == source.account) &&
            (f.upper?.mid == null ||
                f.upper!.mid == 0 ||
                f.upper!.mid == source.account))
          f,
    ];
  }

  Future<bool> _folderOrder(TvFeed source, int id) async {
    final list = await _folders(source);
    if (!mounted || !_validLibrary(source)) return false;
    final from = list.indexWhere((e) => e.id == id);
    if (from < 1 || BiliUtils.isDefaultFav(list[from].attr)) {
      SmartDialog.showToast('默认收藏夹不支持排序');
      return false;
    }
    if (list.length < 3 || !BiliUtils.isDefaultFav(list.first.attr)) {
      SmartDialog.showToast('没有可调整的位置');
      return false;
    }
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => TvLibraryPanel(
            title: '收藏夹排序',
            selected: id.toString(),
            fixedFirst: true,
            reorder: true,
            first: (
              rows: [
                for (final f in list)
                  (id: f.id.toString(), title: f.title, cover: f.cover),
              ],
              more: false,
            ),
            onSubmit: (ctx, plan) async {
              final dest = plan.destination!;
              if (dest < 1 || !_validLibrary(source)) return false;
              final ids = list.map((e) => e.id).toList();
              ids.insert(dest, ids.removeAt(from));
              return tvConfirmLibrary(
                ctx,
                '收藏夹排序',
                '将《${list[from].title}》从第 ${from + 1} 位移到第 ${dest + 1} 位',
                '确认排序',
                () async {
                  if (!_validLibrary(source)) return false;
                  final latest = await _folders(source);
                  if (!_validLibrary(source)) return false;
                  if (latest.map((f) => f.id).join(',') !=
                      list.map((f) => f.id).join(',')) {
                    SmartDialog.showToast('收藏夹已变更，请先刷新');
                    return false;
                  }
                  return _response(
                    await FavHttp.sortFavFolder(sort: ids.join(',')),
                    '排序完成',
                  );
                },
              );
            },
          ),
        ) ??
        false;
  }

  String? _resource(TvItem v) =>
      tab == 1 ? ((v.aid ?? 0) > 0 ? v.aid.toString() : null) : v.favResource;

  Future<bool> _batch(TvFeed source, TvItem item, {bool sort = false}) async {
    final folder = source.folder;
    final label = folder?.title ?? '稍后再看';
    TvLibraryPage snapshot() => (
      rows: [
        for (final v in source.items)
          if (_resource(v) case final key?)
            (id: key, title: v.title, cover: v.cover),
      ],
      more: source.more,
    );
    TvLibraryPlan? committed;
    int? changedTarget;
    final first = snapshot();
    final selected = _resource(item);
    if (selected == null || first.rows.isEmpty) return false;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TvLibraryPanel(
        title: label,
        selected: selected,
        first: first,
        reorder: sort,
        load: () async {
          if (!_validLibrary(source) || source.busy) throw StateError('列表忙');
          await source.load();
          if (!_validLibrary(source) || source.error != null) {
            throw StateError('加载失败');
          }
          return snapshot();
        },
        onSubmit: (ctx, plan) async {
          if (!_validLibrary(source)) return false;
          final rows = plan.rows;
          final sourceId = folder?.folder;
          final favorites = sourceId != null;
          final resources = plan.resources(favorites: favorites);
          final action = plan.action;
          if (action == TvLibraryAction.sort) {
            if (!favorites || source.customLibrary) return false;
            final ids = tvUniqueLibraryRows(snapshot().rows)
                .map((r) => r.id)
                .toList();
            final from = ids.indexOf(selected), to = plan.destination!;
            final order = tvReorderResource(ids, from, to);
            return tvConfirmLibrary(
              ctx,
              '调整当前视频位置',
              '《${item.title}》\n\n从第 ${from + 1} 项移到第 ${to + 1} 项',
              '确认排序',
              () async {
                if (!_validLibrary(source)) return false;
                final response = await FavHttp.sortFav(
                  mediaId: sourceId,
                  sort: order,
                );
                if (response.isSuccess) committed = plan;
                return _response(response, '排序完成');
              },
            );
          }
          final remove = action == TvLibraryAction.remove;
          final copy = action == TvLibraryAction.copy;
          FavFolderInfo? target;
          if (!remove) {
            final choices = (await _folders(source))
                .where((e) => e.id != sourceId)
                .toList();
            if (!ctx.mounted || !_validLibrary(source)) return false;
            if (choices.isEmpty) {
              SmartDialog.showToast('请先新建另一个收藏夹');
              return false;
            }
            final i = await chooseTv(ctx, '${action.label}到收藏夹', [
              for (final f in choices)
                '${f.title}    ·    ${BiliUtils.isPublicFavText(f.attr)}',
            ]);
            if (i == null || !_validLibrary(source)) return false;
            target = choices[i];
          }
          if (!ctx.mounted) return false;
          final verb = remove
              ? favorites
                    ? '取消收藏'
                    : '移出稍后再看'
              : action.label;
          final summary = [
            '来源  $label',
            if (target != null)
              '目标  ${target.title}（${BiliUtils.isPublicFavText(target.attr)}）',
            if (!copy) '这些条目将从原列表移除。',
            '',
            for (final row in rows) '•  ${row.title}',
          ].join('\n');
          return tvConfirmLibrary(
            ctx,
            '$verb · ${rows.length} 项',
            summary,
            '确认$verb',
            () async {
              if (!_validLibrary(source)) return false;
              final response = remove
                  ? favorites
                        ? await FavHttp.favVideo(
                            resources: resources,
                            delIds: sourceId.toString(),
                          )
                        : await UserHttp.toViewDel(
                            aids: resources,
                            notify: false,
                          )
                  : await FavHttp.copyOrMoveFav(
                      isCopy: copy,
                      isFav: favorites,
                      srcMediaId: sourceId,
                      tarMediaId: target!.id,
                      mid: copy ? source.account : null,
                      resources: resources,
                    );
              if (response.isSuccess) {
                committed = plan;
                changedTarget = target?.id;
              }
              return _response(response, '$verb成功 · ${rows.length} 项');
            },
          );
        },
      ),
    );
    final plan = committed;
    if (ok != true || plan == null || !_validLibrary(source)) return false;
    final removes =
        plan.action == TvLibraryAction.remove ||
        plan.action == TvLibraryAction.move;
    index = plan.apply(source.items, _resource, index);
    if (removes) {
      source.accountForRemoval(plan.rows.map((r) => r.id));
      if (source.tab == 1) {
        final changes = TvLater.current
          ..committed(
            plan.rows.map((r) => int.tryParse(r.id)).whereType<int>(),
            added: false,
          );
        source.laterRevision = changes.revision;
      }
    }
    _rebuild();
    _revealLibrary(source);
    final shelf = parent;
    if (shelf != null) {
      unawaited(
        _updateFolders(shelf, {
          if (plan.action != TvLibraryAction.copy && folder?.folder != null)
            folder!.folder!,
          ?changedTarget,
        }),
      );
    }
    if (removes && source.more && source.items.length - index < columns * 3) {
      unawaited(_load());
    }
    return true;
  }
}

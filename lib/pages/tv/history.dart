part of 'home.dart';

extension _TvHistory on _TvHomeState {
  bool get _historyList => channel == Channel.mine && (tab == 0 || tab == 8);

  // With follow-focus disabled the highlighted tab may not own the visible list.
  bool get _historyFocused =>
      _historyList &&
      !feed.loginRequired &&
      feed.currentAccount &&
      (area == _Area.content || area == _Area.tabs && cursor == _activeTab);

  // A player may have been opened several routes deep (an UP, a comment,
  // or a queue). Refresh once, after returning and the final report. Moving
  // focus between side-rail items does not mark history as dirty.
  void _historyChanged(TvHistoryChange event) {
    if (!mounted ||
        Accounts.heartbeat.mid != event.uid ||
        !Accounts.heartbeat.isLogin ||
        Pref.historyPause ||
        TvPrivacy.current.anonymousHistory) {
      return;
    }
    _pages.removeWhere((_, page) {
      final saved = page.feed;
      if (saved.channel != Channel.mine ||
          !identical(saved.historyOwner, Accounts.heartbeat)) {
        return false;
      }
      if (saved.tab == 1) saved.applyLaterProgress(event);
      return saved.tab == 0;
    });
    if (feed.channel != Channel.mine ||
        !identical(feed.historyOwner, Accounts.heartbeat)) {
      return;
    }
    if (feed.tab == 1) {
      if (feed.applyLaterProgress(event) && _front) {
        if (feed.unfinished && event.seconds == -1) _syncLater(feed);
        _rebuild();
      }
      return;
    }
    if (feed.tab != 0) return;
    _historyDirty = feed;
    _scheduleHistory();
  }

  void _scheduleHistory() {
    if (!_front || _historySyncing || _historyDirty != feed) return;
    _historyTimer?.cancel();
    _historyTimer = Timer(const Duration(milliseconds: 450), _refreshHistory);
  }

  Future<void> _refreshHistory() async {
    final source = feed;
    bool current() =>
        mounted &&
        source == feed &&
        _front &&
        identical(source.historyOwner, Accounts.heartbeat) &&
        !Pref.historyPause;
    if (_historyDirty != source || !current() || _historySyncing) return;
    if (source.busy || opening) {
      _scheduleHistory();
      return;
    }
    _historySyncing = true;
    _historyDirty = null;
    try {
      final fresh = TvFeed(
        source.channel,
        source.tab,
        librarySearch: source.librarySearch,
      );
      await fresh.load();
      if (!current() || source.busy || opening) {
        if (mounted && source == feed) _historyDirty = source;
        return;
      }
      if (_historyDirty != null || fresh.error != null || fresh.items.isEmpty) {
        return;
      }
      final next = source.applyRecentHistory(fresh, index);
      if (next == null) return;
      final moved = next != index;
      index = next;
      _rebuild();
      if (moved && area == _Area.content) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (current() && area == _Area.content) _reveal();
        });
      }
    } finally {
      _historySyncing = false;
      if (mounted) _scheduleHistory();
    }
  }

  Map<String, Future<void> Function()> _historyActions(TvItem? item) {
    final source = feed;
    if (!_historyList || !source.historyOwner.isLogin) {
      return {};
    }
    final owner = source.historyOwner;
    bool valid() =>
        mounted &&
        source == feed &&
        identical(Accounts.history, owner) &&
        owner.isLogin;
    Future<void> refresh() async {
      if (valid()) _selectTab(source.tab);
    }

    return {
      source.tab == 8 ? '搜索全部观看记录' : '搜索观看记录': _librarySearch,
      if (source.librarySearch.isNotEmpty)
        '清除搜索': () async => _clearListSearch(),
      if (item?.historyKey != null)
        '批量删除': () async {
          TvLibraryPage snapshot() => (
            rows: [
              for (final v in source.items)
                if (v.historyKey != null)
                  (id: v.historyKey!, title: v.title, cover: v.cover),
            ],
            more: source.more,
          );
          if (await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => TvLibraryPanel(
                  title: '观看记录 · 批量删除',
                  selected: item!.historyKey!,
                  first: snapshot(),
                  load: () async {
                    if (!valid() || source.busy) throw StateError('列表忙');
                    await source.load();
                    if (!valid() || source.error != null) {
                      throw StateError('加载失败');
                    }
                    return snapshot();
                  },
                  operations: const ['删除所选'],
                  onSubmit: (_, _) async => false,
                  submitSelection: (ctx, _, rows, _) => tvConfirmLibrary(
                    ctx,
                    '删除 ${rows.length} 条观看记录',
                    'UID ${owner.mid}\n\n${rows.map((r) => r.title).join("\n")}',
                    '确认删除',
                    () async =>
                        valid() &&
                        await tvResult(
                          () => UserHttp.delHistory(
                            rows.map((r) => r.id).join(','),
                            account: owner,
                          ),
                        ),
                  ),
                ),
              ) ==
              true) {
            await refresh();
          }
        },
      '暂停 / 恢复观看记录': () => tvGuard(() async {
        final paused = (await UserHttp.historyStatus(account: owner)).data;
        if (!mounted || !valid()) return;
        final action = paused ? '恢复' : '暂停';
        if (await tvConfirm(
              context,
              '$action观看记录',
              '${paused ? "继续保存" : "不再保存新的"}观看记录，已有记录将保留。',
              accept: action,
              note: 'UID ${owner.mid}',
            ) &&
            valid() &&
            await tvResult(
              () => UserHttp.pauseHistory(!paused, account: owner),
            )) {
          await RequestUtils.historyStatusChanged(owner, !paused);
        }
      }),
      '清空观看记录': () async {
        if (await tvConfirm(
              context,
              '清空观看记录',
              '将永久删除此账号的全部观看记录，包括当前列表和搜索范围之外的内容。',
              accept: '清空全部记录',
              note: 'UID ${owner.mid}',
            ) &&
            valid() &&
            await tvResult(() => UserHttp.clearHistory(account: owner))) {
          if (valid()) _selectTab(source.tab, librarySearch: '');
        }
      },
    };
  }
}

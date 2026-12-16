part of 'home.dart';

extension _TvHistory on _TvHomeState {
  Map<String, Future<void> Function()> _historyActions(TvItem? item) {
    final source = feed;
    if (channel != Channel.mine ||
        (tab != 0 && tab != 8) ||
        !source.historyOwner.isLogin) {
      return {};
    }
    final owner = source.historyOwner;
    bool valid() => mounted && source == feed && Accounts.history == owner;
    Future<void> refresh() async {
      if (valid()) _selectTab(source.tab);
    }

    return {
      if (source.tab == 0)
        '搜索观看记录': () async {
          final word = await tvInput(
            context,
            '搜索观看记录',
            initial: source.librarySearch,
            hint: '输入视频标题或 UP 主',
          );
          if (word != null && valid()) {
            _selectTab(0, librarySearch: word.trim());
          }
        },
      if (source.librarySearch.isNotEmpty)
        '清除搜索': () async => _selectTab(0, librarySearch: ''),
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
                    if (valid()) await source.load();
                    return snapshot();
                  },
                  operations: const ['删除所选'],
                  onSubmit: (_, _) async => false,
                  submitSelection: (ctx, _, rows) => tvConfirmLibrary(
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
          await RequestUtils.syncHistoryStatus();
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

import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:material_ui/material_ui.dart';

typedef ShelfAction = Future<void> Function(BuildContext);
typedef ShelfLoader = Future<ShelfBatch> Function(int page);

class ShelfEntry {
  const ShelfEntry(
    this.title, {
    this.id,
    this.localCover,
    this.info = '',
    this.body = '',
    this.image,
    this.open,
    this.verb = '阅读',
    this.actions = const {},
    this.avatar = false,
    this.emotes = const {},
  });

  /// Stable identity when a refresh reorders tasks (for example on completion).
  final Object? id;
  final String? localCover;
  final String title, info, body, verb;
  final String? image;
  final bool avatar;
  final Map<String, TvEmote> emotes;
  final ShelfAction? open;
  final Map<String, ShelfAction> actions;
}

class ShelfBatch {
  const ShelfBatch(
    this.entries, {
    this.more = false,
    this.heading,
    this.summary,
  });
  final List<ShelfEntry> entries;
  final bool more;
  final String? heading, summary;
}

Future<void> openShelf(BuildContext context, TvShelf page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

Future<void> readOnTv(
  BuildContext context,
  String title,
  String body, {
  String? note,
  Map<String, TvEmote> emotes = const {},
}) => showDialog<int>(
  context: context,
  builder: (_) => TvCommentReader(
    title: title,
    content: body,
    emotes: emotes,
    note: note,
    actions: const ['返回'],
  ),
);

/// Write operations can update a single row without losing the open page,
/// focus or loaded history. A dismissed page simply has no attached state.
class TvShelfController {
  _TvShelfState? _state;
  void focus(Object id) => _state?._focusEntry(id);
  void remove(Object id, {bool numbered = false, String? summary}) =>
      _state?._edit(id, numbered: numbered, newSummary: summary);
  void replace(Object id, ShelfEntry row, {bool top = false}) =>
      _state?._edit(id, row: row, top: top);
  Future<void> refresh({bool first = false}) async {
    await _state?._load(reset: true, first: first);
  }
}

/// Two-pane browser for collections, offline tasks and short messages.
/// The list retains scroll position and focus when a player or sub-list closes.
class TvShelf extends StatefulWidget {
  const TvShelf({
    super.key,
    required this.title,
    required this.load,
    this.icon = Icons.video_library_outlined,
    this.empty = '这里还没有内容',
    this.tools = const {},
    this.refresh,
    this.pollWhile,
    this.reload,
    this.controller,
  });
  final TvShelfController? controller;
  final Listenable? reload;
  final String title, empty;
  final IconData icon;
  final ShelfLoader load;
  final Map<String, ShelfAction> tools;
  final Duration? refresh;
  final bool Function()? pollWhile;
  @override
  State<TvShelf> createState() => _TvShelfState();
}

class _TvShelfState extends State<TvShelf> {
  static const height = 76.0;
  final items = <ShelfEntry>[];
  final scroll = ScrollController();
  int index = 0, page = 0;
  bool busy = false, more = true, acting = false, header = false;
  String? heading, summary, error;
  Timer? timer;
  bool _resetPending = false, _retryReset = false;
  bool _menuOpen = false, _firstPending = false;
  final _removed = <Object>{};

  void _focusEntry(Object id) {
    if (!mounted) return;
    final row = items.indexWhere((item) => item.id == id);
    if (row < 0 || (!header && row == index)) return;
    setState(() {
      index = row;
      header = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && items.isNotEmpty) revealRow(scroll, index, height);
    });
  }

  int? _repeatPage;
  void _edit(
    Object id, {
    ShelfEntry? row,
    bool top = false,
    bool numbered = false,
    String? newSummary,
  }) {
    if (!mounted) return;
    final at = items.indexWhere((entry) => entry.id == id);
    if (at < 0 || row != null && row.id != id) return;
    final focused = items[index].id;
    setState(() {
      items.removeAt(at);
      if (row != null) {
        items.insert(top ? 0 : at, row);
      } else {
        _removed.add(id);
        if (newSummary != null) summary = newSummary;
        // With numbered pages the next unseen user may now be the last
        // item of the current page. Replay it, deduplicating by UID.
        if (numbered && more && page > 0) _repeatPage = page;
      }
      final next = focused == null
          ? -1
          : items.indexWhere((e) => e.id == focused);
      index = next >= 0 ? next : index.clamp(0, math.max(0, items.length - 1));
    });
    if (items.isEmpty && more) {
      _load();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && items.isNotEmpty) revealRow(scroll, index, height);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.reload?.addListener(_reset);
    widget.controller?._state = this;
    _load();
  }

  @override
  void didUpdateWidget(TvShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._state == this) {
        oldWidget.controller?._state = null;
      }
      widget.controller?._state = this;
    }
    if (oldWidget.reload != widget.reload) {
      oldWidget.reload?.removeListener(_reset);
      widget.reload?.addListener(_reset);
    }
    if (oldWidget.refresh != widget.refresh ||
        oldWidget.pollWhile != widget.pollWhile) {
      _setTimer();
    }
  }

  void _setTimer() {
    timer?.cancel();
    if (widget.pollWhile?.call() == false) return;
    if (widget.refresh case final delay?) {
      timer = Timer.periodic(delay, (_) {
        if (mounted &&
            !busy &&
            !acting &&
            !_menuOpen &&
            ModalRoute.isCurrentOf(context) == true) {
          _load(reset: true, silent: true);
        }
      });
    }
  }

  void _reset() => _load(reset: true);
  @override
  void dispose() {
    widget.reload?.removeListener(_reset);
    if (widget.controller?._state == this) widget.controller?._state = null;
    timer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  bool _unchanged(ShelfBatch batch) {
    if (error != null ||
        batch.entries.length != items.length ||
        batch.heading != heading ||
        batch.summary != summary) {
      return false;
    }
    for (int i = 0; i < items.length; i++) {
      final a = items[i], b = batch.entries[i];
      if (a.id == null ||
          a.id != b.id ||
          a.avatar != b.avatar ||
          a.emotes != b.emotes ||
          a.title != b.title ||
          a.image != b.image ||
          a.localCover != b.localCover ||
          a.info != b.info ||
          a.body != b.body ||
          a.verb != b.verb) {
        return false;
      }
    }
    return true;
  }

  Future<void> _load({
    bool reset = false,
    bool silent = false,
    bool first = false,
  }) async {
    // A failed sort/filter change may leave the old rows visible. Never
    // append a page from the new sort to that old list.
    reset = reset || _retryReset;
    if (!mounted || (!reset && !more)) return;
    if (busy) {
      if (reset && !silent) {
        _resetPending = true;
        _firstPending = _firstPending || first;
      }
      return;
    }
    busy = true;
    if (!silent) setState(() => error = null);
    bool repaint = !silent;
    try {
      if (reset) _removed.clear();
      final repeat = _repeatPage;
      var next = reset ? 1 : repeat ?? page + 1;
      var batch = await widget.load(next);
      if (!mounted || _resetPending) return;
      final seen = <Object>{
        if (!reset)
          for (final item in items) ?item.id,
      };
      List<ShelfEntry> unique(ShelfBatch value) => [
        for (final row in value.entries)
          if (row.id == null || seen.add(row.id!) && !_removed.contains(row.id))
            row,
      ];
      var additions = unique(batch);
      var label = batch.heading;
      var note = batch.summary;
      for (var skip = 0; skip < 2 && additions.isEmpty && batch.more; skip++) {
        if (!reset) page = next;
        batch = await widget.load(++next);
        if (!mounted || _resetPending) return;
        additions = unique(batch);
        label = batch.heading ?? label;
        note = batch.summary ?? note;
      }
      if (_repeatPage == repeat) _repeatPage = null;
      _retryReset = false;
      final focusedId = first || items.isEmpty ? null : items[index].id;
      repaint = repaint || !_unchanged(batch);
      error = null;
      if (reset) items.clear();
      page = next;
      items.addAll(additions);
      more = batch.more;
      if (additions.isEmpty && more) {
        error = items.isEmpty ? '本页没有内容，按确认继续' : '本页没有新内容，向下继续';
      }
      heading = label ?? (reset ? null : heading);
      summary = note ?? (reset ? null : summary);
      if (first) {
        index = 0;
        header = false;
      }
      if (reset && focusedId != null) {
        final found = items.indexWhere((it) => it.id == focusedId);
        if (found >= 0) index = found;
      }
      index = index.clamp(0, math.max(0, items.length - 1));
      if (reset && repaint && items.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) revealRow(scroll, index, height);
        });
      }
    } catch (e) {
      if (mounted) {
        if (reset) _retryReset = true;
        error = items.isEmpty
            ? tvLoadMessage(e, fallback: '暂时无法加载')
            : reset
            ? '刷新失败，保留原列表。按菜单键可重新刷新'
            : '加载下一页失败，向下重试';
        repaint = true;
      }
    } finally {
      busy = false;
      if (mounted && repaint) setState(() {});
      if (mounted && widget.refresh != null) _setTimer();
      if (mounted && _resetPending) {
        _resetPending = false;
        final first = _firstPending;
        _firstPending = false;
        await _load(reset: true, first: first);
      }
    }
  }

  Future<void> _run(ShelfAction fn, {bool refresh = true}) async {
    if (acting || !mounted) return;
    setState(() {
      error = null;
      acting = true;
    });
    try {
      await fn(context);
      if (mounted && refresh && widget.refresh != null) {
        await _load(reset: true);
      }
    } catch (_) {
      if (mounted) error = '操作未完成，请稍后重试';
    } finally {
      if (mounted) setState(() => acting = false);
    }
  }

  Future<void> _menu({bool forRow = false}) async {
    if (_menuOpen || acting || ModalRoute.isCurrentOf(context) != true) return;
    final selected = items.isNotEmpty && !header ? items[index] : null;
    // Keep every action reachable on remotes that have no Menu button.
    // The shortcut determines which actions come first.
    final row = selected?.actions ?? const <String, ShelfAction>{};
    final options = <String, ShelfAction>{
      if (forRow) ...row,
      ...widget.tools,
      if (!forRow) ...row,
      '刷新列表': (_) => _load(reset: true),
    };
    _menuOpen = true;
    final int? which;
    try {
      which = await chooseTv(
        context,
        forRow && row.isNotEmpty ? selected!.title : heading ?? widget.title,
        options.keys.toList(),
      );
    } finally {
      _menuOpen = false;
    }
    if (!mounted || which == null) return;
    final action = options.values.elementAt(which);
    await _run(action, refresh: which != options.length - 1);
  }

  void _open() {
    if (header) {
      _menu();
      return;
    }
    if (items.isEmpty) {
      _load(reset: page == 0 || !more);
      return;
    }
    final row = items[index];
    _run(
      row.open ??
          (ctx) => readOnTv(
            ctx,
            row.emotes.isEmpty ? row.title : row.info,
            row.body.isEmpty ? row.info : row.body,
            emotes: row.emotes,
          ),
    );
  }

  void _key(TvKey key) {
    if (key == TvKey.back) {
      Navigator.of(context).pop();
      return;
    }
    if (acting || _menuOpen) return;
    if (key == TvKey.menu) {
      _menu();
      return;
    }
    if (key == TvKey.ok || key == TvKey.toggle || key == TvKey.play) {
      _open();
      return;
    }
    if (key == TvKey.up && index == 0) {
      setState(() => header = true);
      return;
    }
    if (header) {
      if (key == TvKey.down) setState(() => header = false);
      return;
    }
    if (items.isEmpty) return;
    final jump = scroll.hasClients
        ? math.max(1, (scroll.position.viewportDimension / height).floor())
        : 5;
    final delta = switch (key) {
      TvKey.up => -1,
      TvKey.down => 1,
      TvKey.left || TvKey.previous => -jump,
      TvKey.right || TvKey.next => jump,
      _ => 0,
    };
    if (delta == 0) return;
    setState(() => index = (index + delta).clamp(0, items.length - 1));
    revealRow(scroll, index, height);
    if (delta > 0 && index + 4 >= items.length) _load();
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final label = tvLabelAccent(context);
    final selected = items.isEmpty ? null : items[index];
    return Remote(
      onKey: _key,
      onHold: acting ? null : () => _menu(forRow: true),
      child: Material(
        color: TvLook.base,
        child: TvBackdrop(
          child: TvStage(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 27, 40, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(widget.icon, color: label, size: 29),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          heading ?? widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if ((acting || busy && widget.refresh == null) &&
                          ModalRoute.isCurrentOf(context) == true)
                        const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      const SizedBox(width: 14),
                      TvButton(
                        '更多操作',
                        icon: Icons.more_horiz,
                        focused: header,
                        onTap: _menu,
                      ),
                    ],
                  ),
                  if (summary != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          summary!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: TvLook.hint),
                        ),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          flex: 6,
                          child: items.isEmpty
                              ? Center(
                                  child: busy
                                      ? const CircularProgressIndicator()
                                      : TvButton(
                                          error != null
                                              ? (page > 0 &&
                                                        more &&
                                                        !_retryReset
                                                    ? '确认继续'
                                                    : '按确认重试')
                                              : widget.empty,
                                          focused: !header,
                                          onTap: _open,
                                        ),
                                )
                              : ListView.builder(
                                  controller: scroll,
                                  itemExtent: height,
                                  itemCount: items.length,
                                  itemBuilder: (_, i) {
                                    final row = items[i];
                                    final focus = !header && i == index;
                                    return GestureDetector(
                                      onTap: () {
                                        if (acting ||
                                            _menuOpen ||
                                            i >= items.length ||
                                            items[i].id != row.id) {
                                          return;
                                        }
                                        setState(() {
                                          index = i;
                                          header = false;
                                        });
                                        _open();
                                      },
                                      child: Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          color: focus
                                              ? accent
                                              : TvLook.text.withValues(
                                                  alpha: .054,
                                                ),
                                        ),
                                        child: Row(
                                          children: [
                                            if (row.image != null)
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      row.avatar ? 30 : 7,
                                                    ),
                                                child: SizedBox(
                                                  width: row.avatar ? 52 : 92,
                                                  height: 52,
                                                  child: TvCover(
                                                    row.image,
                                                    avatar: row.avatar,
                                                    localPath: row.localCover,
                                                  ),
                                                ),
                                              )
                                            else
                                              SizedBox(
                                                width: 32,
                                                child: Text(
                                                  '${i + 1}',
                                                  style: TextStyle(
                                                    color: focus ? ink : label,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  TvEmoteText(
                                                    row.title,
                                                    emotes: row.emotes,
                                                    maxLines: 1,
                                                    style: TextStyle(
                                                      fontSize: 17,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: focus
                                                          ? ink
                                                          : TvLook.text,
                                                    ),
                                                  ),
                                                  if (row.info.isNotEmpty) ...[
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      row.info,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        color: focus
                                                            ? ink
                                                            : TvLook.hint,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            if (focus)
                                              const Icon(
                                                Icons.chevron_right_rounded,
                                                color: ink,
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        const SizedBox(width: 30),
                        Expanded(
                          flex: 4,
                          child: Container(
                            padding: const EdgeInsets.all(22),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(TvLook.base, accent, .16)!,
                                  TvLook.card,
                                ],
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (selected?.image != null) ...[
                                  Flexible(
                                    flex: selected!.body.isEmpty ? 9 : 5,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        selected.avatar ? 65 : 12,
                                      ),
                                      child: AspectRatio(
                                        aspectRatio: selected.avatar
                                            ? 1
                                            : 16 / 9,
                                        child: TvCover(
                                          selected.image,
                                          avatar: selected.avatar,
                                          localPath: selected.localCover,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ] else ...[
                                  Icon(widget.icon, size: 36, color: label),
                                  const SizedBox(height: 18),
                                ],
                                Text(
                                  selected != null &&
                                          selected.info.isNotEmpty &&
                                          (selected.emotes.isNotEmpty ||
                                              selected.body == selected.title ||
                                              selected.body.startsWith(
                                                '${selected.title}\n',
                                              ))
                                      ? selected.info
                                      : selected?.title ?? widget.title,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  flex: selected?.image == null
                                      ? 8
                                      : selected!.body.isEmpty
                                      ? 2
                                      : 3,
                                  child: TvEmoteText(
                                    selected == null
                                        ? (busy
                                              ? '正在加载…'
                                              : error ??
                                                    summary ??
                                                    widget.empty)
                                        : selected.body.isEmpty
                                        ? selected.info
                                        : selected.body,
                                    emotes: selected?.emotes ?? const {},
                                    style: TextStyle(
                                      color: TvLook.hint,
                                      height: 1.45,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  header
                                      ? '确认  打开操作菜单'
                                      : selected == null
                                      ? (busy
                                            ? '返回  退出'
                                            : error != null &&
                                                  page > 0 &&
                                                  more &&
                                                  !_retryReset
                                            ? '确认  继续'
                                            : error == null
                                            ? '确认  刷新'
                                            : '确认  重试')
                                      : '确认  ${selected.verb}     长按  更多',
                                  style: TextStyle(
                                    color: label,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          selected == null
                              ? '菜单键 更多操作     返回 上一页'
                              : error ??
                                    '上下选择     左右翻页     菜单键 更多操作     返回 上一页',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: TvLook.hint, fontSize: 14),
                        ),
                      ),
                      if (selected != null)
                        Text(
                          '${index + 1} / ${items.length}${more ? ' +' : ''}',
                          style: TextStyle(color: label),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef ShelfAction = Future<void> Function(BuildContext);
typedef ShelfLoader = Future<ShelfBatch> Function(int page);

class ShelfEntry {
  const ShelfEntry(
    this.title, {
    this.info = '',
    this.body = '',
    this.image,
    this.open,
    this.verb = '阅读',
    this.actions = const {},
    this.avatar = false,
    this.emotes = const {},
  });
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
    this.reload,
  });
  final Listenable? reload;
  final String title, empty;
  final IconData icon;
  final ShelfLoader load;
  final Map<String, ShelfAction> tools;
  final Duration? refresh;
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

  @override
  void initState() {
    super.initState();
    widget.reload?.addListener(_reset);
    _load();
    if (widget.refresh case final delay?) {
      timer = Timer.periodic(delay, (_) {
        if (mounted && !acting && ModalRoute.of(context)?.isCurrent == true) {
          _load(reset: true);
        }
      });
    }
  }

  void _reset() => _load(reset: true);
  @override
  void dispose() {
    widget.reload?.removeListener(_reset);
    timer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (busy || (!reset && !more)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = reset ? 1 : page + 1;
      final batch = await widget.load(next);
      if (!mounted) return;
      if (reset) items.clear();
      page = next;
      items.addAll(batch.entries);
      more = batch.more && batch.entries.isNotEmpty;
      heading = batch.heading ?? heading;
      summary = batch.summary ?? summary;
      index = index.clamp(0, math.max(0, items.length - 1));
    } catch (_) {
      error = '暂时无法加载，按确认重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _run(ShelfAction fn) async {
    if (acting) return;
    setState(() => acting = true);
    try {
      await fn(context);
    } catch (_) {
      if (mounted) error = '操作未完成，请稍后重试';
    } finally {
      if (mounted) setState(() => acting = false);
    }
  }

  Future<void> _menu() async {
    final options = <String, ShelfAction>{
      if (items.isNotEmpty && !header) ...items[index].actions,
      ...widget.tools,
      '刷新列表': (_) => _load(reset: true),
    };
    final which = await chooseTv(
      context,
      heading ?? widget.title,
      options.keys.toList(),
    );
    if (!mounted || which == null) return;
    final action = options.values.elementAt(which);
    await _run(action);
    if (mounted && widget.refresh != null) _load(reset: true);
  }

  void _open() {
    if (header) {
      _menu();
      return;
    }
    if (items.isEmpty) {
      _load(reset: true);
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
    if (acting) return;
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
        ? (scroll.position.viewportDimension / height).floor()
        : 5;
    final delta = switch (key) {
      TvKey.up => -1,
      TvKey.down => 1,
      TvKey.left => -jump,
      TvKey.right => jump,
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
    final selected = items.isEmpty ? null : items[index];
    return Remote(
      onKey: _key,
      onHold: acting ? null : _menu,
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
                      Icon(widget.icon, color: accent, size: 29),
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
                                          error ?? widget.empty,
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
                                                  child: TvCover(row.image),
                                                ),
                                              )
                                            else
                                              SizedBox(
                                                width: 32,
                                                child: Text(
                                                  '${i + 1}',
                                                  style: TextStyle(
                                                    color: focus ? ink : accent,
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
                                        child: TvCover(selected.image),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ] else ...[
                                  Icon(widget.icon, size: 36, color: accent),
                                  const SizedBox(height: 18),
                                ],
                                Text(
                                  selected != null && selected.emotes.isNotEmpty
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
                                        ? summary ?? widget.empty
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
                                      ? '确认  刷新'
                                      : '确认  ${selected.verb}     长按  更多',
                                  style: TextStyle(
                                    color: accent,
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
                      Text(
                        error ?? '上下选择     左右翻页     菜单键 更多操作     返回 上一页',
                        style: TextStyle(color: TvLook.hint, fontSize: 14),
                      ),
                      const Spacer(),
                      if (selected != null)
                        Text(
                          '${index + 1} / ${items.length}${more ? ' +' : ''}',
                          style: TextStyle(color: accent),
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

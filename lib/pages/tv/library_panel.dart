import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvLibraryRow = ({String id, String title, String? cover});
typedef TvLibraryPage = ({List<TvLibraryRow> rows, bool more});

enum TvLibraryAction {
  copy('复制'),
  move('移动'),
  remove('删除'),
  sort('排序');

  const TvLibraryAction(this.label);
  final String label;
}

class TvLibraryPlan {
  TvLibraryPlan(this.action, this.rows, {this.destination});
  final TvLibraryAction action;
  final List<TvLibraryRow> rows;
  final int? destination;

  String resources({required bool favorites}) {
    final ids = rows.map((r) => r.id).toSet().toList();
    if (ids.isEmpty ||
        ids.any(
          (id) =>
              !(favorites
                      ? RegExp(r'^[1-9]\d*:[1-9]\d*$')
                      : RegExp(r'^[1-9]\d*$'))
                  .hasMatch(id),
        )) {
      throw StateError('无效条目');
    }
    // PiliPlus sends the newest favorite last on a copy or move.
    return (favorites &&
                (action == TvLibraryAction.move ||
                    action == TvLibraryAction.copy)
            ? ids.reversed
            : ids)
        .join(',');
  }
}

/// Return the previous item in the final order. The server uses 0:0 for
/// inserting before the first item.
String tvReorderResource(List<String> ids, int from, int to) {
  if (from == to ||
      from < 0 ||
      from >= ids.length ||
      to < 0 ||
      to >= ids.length) {
    throw ArgumentError('无效位置');
  }
  final preceding = to == 0 ? '0:0' : ids[from < to ? to : to - 1];
  return '$preceding:${ids[from]}';
}

Future<bool> tvConfirmLibrary(
  BuildContext context,
  String title,
  String body,
  String action,
  Future<bool> Function() commit,
) async {
  final answer = await showDialog<int>(
    context: context,
    builder: (_) =>
        TvCommentReader(title: title, content: body, actions: ['取消', action]),
  );
  if (answer != 1 || !context.mounted) return false;
  return commit();
}

/// Keep the current selection while fetching another page, cancelling a
/// destination picker, or retrying an operation.
class TvLibraryPanel extends StatefulWidget {
  const TvLibraryPanel({
    super.key,
    required this.title,
    required this.first,
    required this.selected,
    required this.onSubmit,
    this.load,
    this.reorder = false,
    this.fixedFirst = false,
    this.operations,
    this.submitSelection,
  });
  final String title, selected;
  final TvLibraryPage first;
  final Future<TvLibraryPage> Function()? load;
  final Future<bool> Function(BuildContext context, TvLibraryPlan plan)
  onSubmit;
  final bool reorder, fixedFirst;
  final List<String>? operations;
  final Future<bool> Function(BuildContext, int, List<TvLibraryRow>)?
  submitSelection;

  @override
  State<TvLibraryPanel> createState() => _TvLibraryPanelState();
}

class _TvLibraryPanelState extends State<TvLibraryPanel> {
  static const height = 70.0;
  late final rows = widget.first.rows.toList();
  late bool more = widget.first.more;
  late final from = rows.indexWhere((r) => r.id == widget.selected);
  late int index = from < 0 ? 0 : from;
  late final checked = <String>{
    if (from >= 0 && !widget.reorder) widget.selected,
  };
  final scroll = ScrollController();
  int? action;
  bool busy = false;
  String? error;
  int get first => widget.fixedFirst ? 1 : 0;
  bool get all => checked.length == rows.length;
  List<String> get options => [
    all ? '取消全选' : '全选已加载',
    ...?widget.operations,
    if (widget.operations == null) ...['复制到收藏夹', '移动到收藏夹', '删除所选'],
  ];

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) revealRow(scroll, index, height);
    });
  }

  Future<void> _more() async {
    if (!more || busy || widget.load == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await widget.load!();
      if (!mounted) return;
      final seen = rows.map((e) => e.id).toSet();
      rows.addAll(page.rows.where((e) => seen.add(e.id)));
      more = page.more;
      index = index.clamp(first, rows.length - 1 + (more ? 1 : 0));
      _reveal();
    } catch (_) {
      error = '加载失败，按确认重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _activate() async {
    if (busy) return;
    if (action == null && index == rows.length) {
      await _more();
      return;
    }
    if (!widget.reorder && action == null) {
      final id = rows[index].id;
      setState(() {
        if (!checked.remove(id)) checked.add(id);
        error = null;
      });
      return;
    }
    if (action == 0) {
      setState(() {
        if (all) {
          checked.clear();
        } else {
          checked.addAll(rows.map((e) => e.id));
        }
        error = null;
      });
      return;
    }
    if (!widget.reorder && checked.isEmpty) {
      setState(() => error = '请先选择条目');
      return;
    }
    if (widget.reorder && index == from) return;
    final plan = widget.reorder
        ? TvLibraryPlan(TvLibraryAction.sort, [rows[from]], destination: index)
        : TvLibraryPlan(
            widget.operations != null
                ? TvLibraryAction.remove
                : TvLibraryAction.values[action! - 1],
            [
              for (final r in rows)
                if (checked.contains(r.id)) r,
            ],
          );
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final done = widget.submitSelection == null
          ? await widget.onSubmit(context, plan)
          : await widget.submitSelection!(context, action! - 1, plan.rows);
      if (mounted && done) Navigator.pop(context, true);
    } catch (_) {
      error = '操作结果未确认，请刷新列表核对';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _key(TvKey key) {
    if (busy) return;
    if (key == TvKey.back) {
      Navigator.pop(context, false);
      return;
    }
    if (key == TvKey.ok) {
      _activate();
      return;
    }
    if (!widget.reorder &&
        (key == TvKey.menu || key == TvKey.left || key == TvKey.right)) {
      setState(
        () => action = key == TvKey.left || key == TvKey.menu && action != null
            ? null
            : action ?? 0,
      );
      return;
    }
    final step = switch (key) {
      TvKey.up => -1,
      TvKey.down => 1,
      TvKey.left => -5,
      TvKey.right => 5,
      _ => 0,
    };
    if (step == 0) return;
    setState(() {
      if (action != null) {
        action = (action! + step).clamp(0, options.length - 1);
      } else {
        index = (index + step).clamp(first, rows.length - 1 + (more ? 1 : 0));
        _reveal();
      }
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return Remote(
      onKey: _key,
      child: TvBackdrop(
        child: TvStage(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(48, 26, 48, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      widget.reorder
                          ? Icons.swap_vert_rounded
                          : Icons.checklist_rounded,
                      color: accent,
                      size: 28,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        '${widget.reorder ? "排序" : "多选"}  /  ${widget.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 23,
                        ),
                      ),
                    ),
                    Text(
                      '已加载 ${rows.length} 项',
                      style: const TextStyle(color: soft, fontSize: 15),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 2,
                  child: busy && ModalRoute.isCurrentOf(context) == true
                      ? LinearProgressIndicator(color: accent)
                      : null,
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ListView.builder(
                          controller: scroll,
                          itemExtent: height,
                          itemCount: rows.length + (more ? 1 : 0),
                          itemBuilder: (_, i) {
                            final focused = action == null && index == i;
                            final row = i < rows.length ? rows[i] : null;
                            final selected = widget.reorder
                                ? i == from
                                : checked.contains(row?.id);
                            final color = focused
                                ? ink
                                : selected
                                ? accent
                                : Colors.white;
                            return GestureDetector(
                              onTap: busy || i < first
                                  ? null
                                  : () {
                                      setState(() {
                                        index = i;
                                        action = null;
                                      });
                                      _activate();
                                    },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? accent
                                      : selected
                                      ? accent.withValues(alpha: .14)
                                      : surface,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    if (row != null) ...[
                                      if (widget.reorder)
                                        SizedBox(
                                          width: 43,
                                          child: Text(
                                            '${i + 1}',
                                            style: TextStyle(color: color),
                                          ),
                                        )
                                      else
                                        Icon(
                                          selected
                                              ? Icons.check_box_rounded
                                              : Icons
                                                    .check_box_outline_blank_rounded,
                                          color: color,
                                        ),
                                      const SizedBox(width: 12),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(7),
                                        child: SizedBox(
                                          width: 82,
                                          height: 46,
                                          child: TvCover(row.cover),
                                        ),
                                      ),
                                      const SizedBox(width: 15),
                                    ],
                                    Expanded(
                                      child: Text(
                                        row?.title ?? '加载更多',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: color,
                                          fontSize: 16,
                                          fontWeight: focused
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    if (widget.reorder && selected)
                                      Text(
                                        '原位置',
                                        style: TextStyle(
                                          color: color,
                                          fontSize: 14,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 26),
                      Container(
                        width: 280,
                        decoration: tvPanel(context),
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.reorder
                                  ? '调整位置'
                                  : '已选 ${checked.length} 项',
                              style: TextStyle(
                                color: accent,
                                fontWeight: FontWeight.bold,
                                fontSize: 21,
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (widget.reorder) ...[
                              Text(
                                rows[from].title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 18),
                              Text(
                                index == rows.length
                                    ? '继续加载下一页'
                                    : index == from
                                    ? '选择新的位置'
                                    : '第 ${from + 1} 项   →   第 ${index + 1} 项',
                                style: const TextStyle(color: soft),
                              ),
                            ] else
                              for (final (i, title) in options.indexed)
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: TvButton(
                                        title,
                                        focused: action == i,
                                        onTap: () {
                                          if (busy) return;
                                          setState(() => action = i);
                                          _activate();
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  error ??
                      (widget.reorder
                          ? '上下选择位置    左右翻页    确认预览    返回取消'
                          : '上下浏览    确认勾选    右键操作    左键回到列表    返回取消'),
                  style: TextStyle(
                    color: error == null ? soft : accent,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvPlaybackAction = FutureOr<void> Function();

class TvPlaybackItem {
  const TvPlaybackItem(
    this.label,
    this.action, {
    this.value,
    this.resume = true,
  }) : children = const [];
  const TvPlaybackItem.group(this.label, this.children, {this.value})
    : action = null,
      resume = true;

  final String label;
  final String? value;
  final TvPlaybackAction? action;
  final List<TvPlaybackItem> children;
  // Settings refresh the list after selection. Navigation leaves it entirely.
  final bool resume;
  bool get available => action != null || children.isNotEmpty;
}

/// Preserve the highlighted row even when a track change rebuilds the list.
class TvPlaybackCursor {
  String? root, child;
}

class TvPlaybackMenu extends StatefulWidget {
  static const double panelWidth = 380;
  const TvPlaybackMenu(this.items, this.focus, {super.key});
  final List<TvPlaybackItem> items;
  final TvPlaybackCursor focus;
  @override
  State<TvPlaybackMenu> createState() => _TvPlaybackMenuState();
}

class _TvPlaybackMenuState extends State<TvPlaybackMenu> {
  late final roots = widget.items.where((item) => item.available).toList();
  final scroll = ScrollController();
  int root = 0;
  int? child;
  bool closed = false;
  int get cursor => child ?? root;
  List<TvPlaybackItem> get entries =>
      child == null ? roots : roots[root].children;
  double get extent => 14 + 36 * TvLook.font;

  @override
  void initState() {
    super.initState();
    root = roots
        .indexWhere((i) => i.label == widget.focus.root)
        .clamp(0, roots.length - 1);
    if (widget.focus.child != null && roots[root].children.isNotEmpty) {
      child = roots[root].children
          .indexWhere((i) => i.label == widget.focus.child)
          .clamp(0, roots[root].children.length - 1);
    }
    _reveal();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !closed) revealRow(scroll, cursor, extent);
    });
  }

  void _choose(int i) {
    if (closed) return;
    final entry = entries[i];
    if (entry.children.isNotEmpty) {
      setState(() {
        root = i;
        child = 0;
      });
      if (scroll.hasClients) scroll.jumpTo(0);
      _reveal();
      return;
    }
    closed = true;
    widget.focus
      ..root = child == null ? entry.label : roots[root].label
      ..child = child == null ? null : entry.label;
    Navigator.pop(context, entry);
  }

  void _back({bool all = false}) {
    if (closed) return;
    if (!all && child != null) {
      setState(() => child = null);
      _reveal();
    } else {
      closed = true;
      Navigator.pop(context);
    }
  }

  void _key(TvKey key) {
    if (closed) return;
    switch (key) {
      case TvKey.menu:
        _back(all: true);
      case TvKey.back || TvKey.left:
        _back();
      case TvKey.up || TvKey.down || TvKey.previous || TvKey.next:
        final delta = switch (key) {
          TvKey.previous => -5,
          TvKey.next => 5,
          TvKey.up => -1,
          _ => 1,
        };
        final index = (cursor + delta) % entries.length;
        setState(() {
          if (child == null) {
            root = index;
          } else {
            child = index;
          }
        });
        revealRow(scroll, cursor, extent);
      case TvKey.right:
        if (entries[cursor].children.isNotEmpty) _choose(cursor);
      case TvKey.ok:
        _choose(cursor);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return Remote(
      onKey: _key,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            decoration: tvPanel(context),
            width: TvPlaybackMenu.panelWidth,
            padding: const EdgeInsets.fromLTRB(23, 24, 23, 17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (child != null)
                      GestureDetector(
                        onTap: _back,
                        child: const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: Icon(Icons.arrow_back_rounded, size: 22),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        child == null ? '播放设置' : roots[root].label,
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      '${cursor + 1} / ${entries.length}',
                      style: const TextStyle(
                        color: soft,
                        fontSize: 14,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: entries.length,
                    itemExtent: extent,
                    itemBuilder: (context, i) {
                      final focused = cursor == i;
                      final item = entries[i];
                      return GestureDetector(
                        onTap: () => _choose(i),
                        child: Container(
                          alignment: Alignment.centerLeft,
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: focused
                                ? accent
                                : Colors.white.withValues(alpha: .055),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: focused ? ink : Colors.white,
                                    fontSize: 15,
                                    height: 1.18,
                                    fontWeight: focused
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (item.value case final value?) ...[
                                const SizedBox(width: 10),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 146,
                                  ),
                                  child: Text(
                                    value,
                                    maxLines: 2,
                                    textAlign: TextAlign.right,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.15,
                                      color: focused ? ink : soft,
                                    ),
                                  ),
                                ),
                              ],
                              if (item.children.isNotEmpty)
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: focused ? ink : soft,
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 11),
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '↑ ↓ 选择      确认 打开      返回 上一级      菜单 关闭',
                    style: TextStyle(fontSize: 13, color: soft),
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

import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvLiveArea = ({String name, String id, String parent, String group});
typedef TvLiveGroup = ({String name, List<TvLiveArea> entries});
typedef TvLiveSort = ({String name, String? sort});

/// Preserve the selected group even when an area also appears in 推荐.
List<TvLiveGroup> tvLiveGroups(Iterable<TvLiveGroup> groups) => [
  for (final group in groups)
    if (tvValidAreas(group.entries) case final entries when entries.isNotEmpty)
      (name: group.name, entries: entries),
];

List<TvLiveArea> tvValidAreas(Iterable<TvLiveArea> entries) {
  final seen = <(String, String)>{};
  return [
    for (final a in entries)
      if (a.name.trim().isNotEmpty &&
          (int.tryParse(a.id) ?? -1) >= 0 &&
          (int.tryParse(a.parent) ?? -1) >= 0 &&
          seen.add((a.parent, a.id)))
        a,
  ];
}

class TvLiveGuide extends StatefulWidget {
  const TvLiveGuide({super.key, required this.groups, required this.current})
    : assert(groups.length > 0);
  final List<TvLiveGroup> groups;
  final TvLiveArea? current;
  @override
  State<TvLiveGuide> createState() => _TvLiveGuideState();
}

class _TvLiveGuideState extends State<TvLiveGuide> {
  final sidebar = ScrollController(), grid = ScrollController();
  final positions = <int, int>{};
  int group = 0;
  bool right = false;
  static const columns = 4;
  List<TvLiveArea> get entries => widget.groups[group].entries;
  int get cursor => positions[group] ?? 0;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    if (current == null) return;
    for (final (i, g) in widget.groups.indexed) {
      final j = g.entries.indexOf(current);
      if (j >= 0) {
        group = i;
        positions[group] = j;
        break;
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal();
    });
  }

  void _reveal() {
    void align(ScrollController c, int row, double height) {
      if (!c.hasClients) return;
      final p = c.position;
      final top = row * height;
      final next = top < c.offset
          ? top
          : math.max(c.offset, top + height - p.viewportDimension);
      c.jumpTo(next.clamp(0.0, p.maxScrollExtent));
    }

    align(sidebar, group, 50);
    align(grid, cursor ~/ columns, 62);
  }

  void _select(int i) {
    setState(() {
      group = i;
      right = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal();
    });
  }

  void _key(TvKey key) {
    final dx = key == TvKey.right
        ? 1
        : key == TvKey.left
        ? -1
        : 0;
    final dy = key == TvKey.down
        ? 1
        : key == TvKey.up
        ? -1
        : 0;
    if (key == TvKey.back) {
      Navigator.pop(context);
    } else if (!right) {
      if (dy != 0) _select((group + dy).clamp(0, widget.groups.length - 1));
      if (dx > 0 || key == TvKey.ok) setState(() => right = true);
    } else if (key == TvKey.ok) {
      Navigator.pop(context, entries[cursor]);
    } else if (dx < 0 && cursor % columns == 0) {
      setState(() => right = false);
    } else if (dx != 0 || dy != 0) {
      if (dx > 0 && cursor % columns == columns - 1) return;
      if (dy > 0 && cursor ~/ columns == (entries.length - 1) ~/ columns) {
        return;
      }
      if (dy < 0 && cursor < columns) return;
      setState(
        () => positions[group] = (cursor + dy * columns + dx).clamp(
          0,
          entries.length - 1,
        ),
      );
      _reveal();
    }
  }

  @override
  void dispose() {
    sidebar.dispose();
    grid.dispose();
    super.dispose();
  }

  Widget _tile(String title, bool active, bool selected, VoidCallback tap) {
    final accent = tvAccent(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8, right: 9),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active
              ? accent
              : selected
              ? accent.withValues(alpha: .18)
              : Colors.white.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: active || selected ? FontWeight.w700 : FontWeight.w500,
            color: active
                ? ink
                : selected
                ? accent
                : Colors.white,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: Material(
      color: Colors.black54,
      child: TvStage(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 82, vertical: 35),
          child: Container(
            padding: const EdgeInsets.fromLTRB(30, 23, 22, 19),
            decoration: BoxDecoration(
              color: canvas,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.live_tv_rounded, color: tvAccent(context)),
                    const SizedBox(width: 12),
                    const Text(
                      '直播分区',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Flexible(
                      child: Text(
                        '${widget.groups[group].name}   /   ${entries.length} 个分区',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: soft, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 19),
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: 178,
                        child: ListView.builder(
                          controller: sidebar,
                          itemCount: widget.groups.length,
                          itemExtent: 50,
                          itemBuilder: (_, i) => _tile(
                            widget.groups[i].name,
                            group == i && !right,
                            i == group,
                            () => _select(i),
                          ),
                        ),
                      ),
                      const VerticalDivider(width: 32, color: Colors.white12),
                      Expanded(
                        child: GridView.builder(
                          controller: grid,
                          itemCount: entries.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisExtent: 62,
                              ),
                          itemBuilder: (_, i) => _tile(
                            entries[i].name,
                            right && cursor == i,
                            entries[i] == widget.current,
                            () => Navigator.pop(context, entries[i]),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Text(
                  right
                      ? '方向键选择分区     确认进入     首列按左切换分类     返回取消'
                      : '上下切换分类     按右选择分区     返回取消',
                  style: const TextStyle(color: soft, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

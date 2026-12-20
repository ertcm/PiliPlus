import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvPlaybackActions = List<(String, VoidCallback)>;

/// The caller supplies the actions for this particular video or live room.
/// Left/right changes sections without applying a setting or starting a request.
class TvPlaybackMenu extends StatefulWidget {
  static const double panelWidth = 482;
  const TvPlaybackMenu(this.groups, {super.key});
  final Map<String, TvPlaybackActions> groups;
  @override
  State<TvPlaybackMenu> createState() => _TvPlaybackMenuState();
}

class _TvPlaybackMenuState extends State<TvPlaybackMenu> {
  late final groups = widget.groups.entries
      .where((g) => g.value.isNotEmpty)
      .toList();
  late final cursors = List<int>.filled(groups.length, 0);
  final scroll = ScrollController();
  int section = 0;
  bool closed = false;
  int get cursor => cursors[section];
  TvPlaybackActions get entries => groups[section].value;
  double get extent => 14 + 36 * TvLook.font;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _choose([int? i]) {
    if (closed) return;
    closed = true;
    Navigator.pop(context, i == null ? null : entries[i].$2);
  }

  void _move(int index) {
    if (section == index) return;
    setState(() => section = index);
    if (scroll.hasClients) scroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && section == index) revealRow(scroll, cursor, extent);
    });
  }

  void _key(TvKey key) {
    if (closed) return;
    switch (key) {
      case TvKey.back || TvKey.menu:
        _choose();
      case TvKey.left || TvKey.previous:
        _move((section - 1) % groups.length);
      case TvKey.right || TvKey.next:
        _move((section + 1) % groups.length);
      case TvKey.up || TvKey.down:
        setState(
          () => cursors[section] =
              (cursor + (key == TvKey.up ? -1 : 1)) % entries.length,
        );
        revealRow(scroll, cursor, extent);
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
                    const Expanded(
                      child: Text(
                        '更多设置',
                        style: TextStyle(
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
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      for (final (i, group) in groups.indexed)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _move(i),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  width: 3,
                                  color: section == i ? accent : Colors.white12,
                                ),
                              ),
                            ),
                            child: Text(
                              group.key,
                              style: TextStyle(
                                fontWeight: section == i
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                fontSize: 17,
                                color: section == i ? accent : soft,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: entries.length,
                    itemExtent: extent,
                    itemBuilder: (context, i) {
                      final focused = cursor == i;
                      final label = entries[i].$1;
                      final split = label.indexOf('   ');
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
                                  split < 0 ? label : label.substring(0, split),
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
                              if (split >= 0) ...[
                                const SizedBox(width: 10),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 146,
                                  ),
                                  child: Text(
                                    label.substring(split).trim(),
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
                    '← → 切换分组      ↑ ↓ 选择      确认 打开      返回 关闭',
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

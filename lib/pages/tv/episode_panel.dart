import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvEpisodeRow = ({String title, String? cover});

class TvEpisodeGroup {
  const TvEpisodeGroup({
    required this.title,
    required this.rows,
    required this.current,
    this.reversed = false,
    this.more = false,
  });
  final String title;
  final List<TvEpisodeRow> rows;
  final int current;
  final bool reversed, more;
}

enum TvEpisodeAction { play, reverse, load }

typedef TvEpisodeResult = ({int group, int index, TvEpisodeAction action});

/// Left/right changes collection, up/down moves within it. The order button is
/// accessible even when the remote has no Menu key.
class TvEpisodePanel extends StatefulWidget {
  const TvEpisodePanel(this.groups, {super.key, this.initial = 0, this.focus});
  final List<TvEpisodeGroup> groups;
  final int initial;
  final int? focus;
  @override
  State<TvEpisodePanel> createState() => _TvEpisodePanelState();
}

class _TvEpisodePanelState extends State<TvEpisodePanel> {
  static const extent = 75.0;
  final scroll = ScrollController();
  late int group = widget.initial.clamp(0, widget.groups.length - 1);
  TvEpisodeGroup get section => widget.groups[group];
  bool get canReverse => section.rows.length > 1 || section.more;
  late int index = (widget.focus ?? section.current).clamp(
    0,
    section.rows.length - 1,
  );
  final positions = <int, int>{};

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
      if (mounted && index >= 0) revealRow(scroll, index, extent);
    });
  }

  void _change(int step) {
    final next = (group + step).clamp(0, widget.groups.length - 1);
    if (group == next) return;
    positions[group] = index;
    setState(() {
      group = next;
      index = (positions[group] ?? section.current).clamp(
        0,
        section.rows.length - 1,
      );
    });
    _reveal();
  }

  void _commit(int selected) {
    final action = selected < 0
        ? TvEpisodeAction.reverse
        : selected == section.rows.length
        ? TvEpisodeAction.load
        : TvEpisodeAction.play;
    Navigator.pop<TvEpisodeResult>(context, (
      group: group,
      index: selected,
      action: action,
    ));
  }

  void _key(TvKey key) {
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.left || TvKey.right:
        _change(key == TvKey.right ? 1 : -1);
      case TvKey.up || TvKey.down:
        setState(
          () => index = (index + (key == TvKey.up ? -1 : 1)).clamp(
            canReverse ? -1 : 0,
            section.rows.length - (section.more ? 0 : 1),
          ),
        );
        _reveal();
      case TvKey.menu:
        if (canReverse) {
          setState(
            () => index = index == -1
                ? section.current.clamp(0, section.rows.length - 1)
                : -1,
          );
          _reveal();
        }
      case TvKey.ok:
        _commit(index);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final grouped = widget.groups.length > 1;
    return Remote(
      onKey: _key,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 520,
            decoration: tvPanel(context),
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        section.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (canReverse)
                      TvButton(
                        section.reversed ? '正序播放' : '倒序播放',
                        icon: Icons.swap_vert_rounded,
                        focused: index < 0,
                        onTap: () => _commit(-1),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    if (grouped) ...[
                      Icon(
                        Icons.chevron_left,
                        color: group > 0 ? accent : Colors.white24,
                        size: 18,
                      ),
                      Text(
                        '${group + 1} / ${widget.groups.length}',
                        style: TextStyle(color: accent),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: group + 1 < widget.groups.length
                            ? accent
                            : Colors.white24,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      '${section.rows.length} 集${section.more ? ' · 可加载更多' : ''}',
                      style: const TextStyle(color: soft, fontSize: 14),
                    ),
                    const Spacer(),
                    if (section.current >= 0)
                      Text(
                        '正在播放  ${section.current + 1}',
                        style: TextStyle(
                          color: accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemExtent: extent,
                    itemCount: section.rows.length + (section.more ? 1 : 0),
                    itemBuilder: (_, i) {
                      final item = section.rows.elementAtOrNull(i);
                      final active = i == index, playing = i == section.current;
                      final foreground = active
                          ? ink
                          : playing
                          ? accent
                          : Colors.white;
                      return GestureDetector(
                        onTap: () => _commit(i),
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: active
                                ? accent
                                : Colors.white.withValues(alpha: .06),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 38,
                                child: playing
                                    ? Align(
                                        alignment: Alignment.centerLeft,
                                        child: Icon(
                                          Icons.equalizer_rounded,
                                          color: foreground,
                                        ),
                                      )
                                    : Text(
                                        item == null ? '…' : '${i + 1}',
                                        style: TextStyle(
                                          color: foreground,
                                          fontSize: 14,
                                        ),
                                      ),
                              ),
                              if (item?.cover?.isNotEmpty == true) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(7),
                                  child: SizedBox(
                                    width: 89,
                                    height: 50,
                                    child: TvCover(item!.cover),
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Text(
                                  item?.title ?? '加载更多',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: foreground,
                                    fontSize: 16,
                                    height: 1.36,
                                    fontWeight: active || playing
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  [
                    if (grouped) '左右 切换分组',
                    '上下 选择',
                    '确认 播放',
                    if (canReverse) '菜单 调整顺序',
                  ].join('     '),
                  style: const TextStyle(color: soft, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

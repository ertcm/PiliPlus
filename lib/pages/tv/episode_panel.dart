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
    this.startsFirst = false,
  });
  final String title;
  final List<TvEpisodeRow> rows;
  final int current;
  final bool reversed, more, startsFirst;
  String? get currentTitle =>
      current < 0 ? null : rows.elementAtOrNull(current)?.title;
}

enum TvEpisodeAction { play, reverse, load }

typedef TvEpisodeResult = ({int group, int index, TvEpisodeAction action});

/// Left/right pages within a single list, or changes collection. The order button is
/// accessible even when the remote has no Menu key.
class TvEpisodePanel extends StatefulWidget {
  static const double panelWidth = 520;
  const TvEpisodePanel(
    this.groups, {
    super.key,
    this.initial = 0,
    this.focus,
    this.reorder,
  });
  // Local lists can change order without closing, replacing the video or
  // tearing down its playback controls. Remote queues return a result instead.
  final TvEpisodeGroup? Function(int group)? reorder;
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
  final reordered = <int, TvEpisodeGroup>{};
  TvEpisodeGroup get section => reordered[group] ?? widget.groups[group];
  bool get canReverse => section.rows.length > 1 || section.more;
  int get last => section.rows.length - (section.more ? 0 : 1);
  bool get canJump => section.rows.length > 12;
  bool _closing = false, _jumping = false;
  int? _beforeOrder;
  late int index = (widget.focus ?? section.current).clamp(0, last);
  final positions = <int, int>{};

  @override
  void initState() {
    super.initState();
    _reveal(jump: true);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _reveal({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < 0 || !scroll.hasClients) return;
      final p = scroll.position;
      if (jump && p.hasContentDimensions) {
        final offset = (index + .5) * extent - p.viewportDimension / 2;
        scroll.jumpTo(offset.clamp(0.0, p.maxScrollExtent));
      } else {
        revealRow(scroll, index, extent);
      }
    });
  }

  void _page(int direction) {
    final step = scroll.hasClients
        ? (scroll.position.viewportDimension / extent).floor().clamp(1, 20)
        : 5;
    setState(() => index = (index + step * direction).clamp(0, last));
    _reveal();
  }

  Future<void> _jump() async {
    if (_jumping || _closing || !canJump) return;
    _jumping = true;
    try {
      final length = section.rows.length;
      final size = length <= 100
          ? 10
          : length <= 500
          ? 20
          : 50;
      final groups = (length + size - 1) ~/ size;
      final current = section.current >= 0 && section.current < length;
      final head = current ? 1 : 0;
      final selected = await chooseTvIndexed(
        context,
        '定位集数',
        groups + head + (section.more ? 1 : 0),
        (i) {
          if (current && i == 0) return '正在播放    ${section.currentTitle}';
          final start = (i - head) * size;
          if (start >= length) return '加载更多';
          final end = (start + size).clamp(1, length);
          return '${start + 1} – $end    ${section.rows[start].title}';
        },
        initial: index == length
            ? groups + head
            : head + (index ~/ size).clamp(0, groups - 1),
      );
      if (!mounted || selected == null || _closing) return;
      if (selected >= groups + head) {
        _commit(length);
        return;
      }
      setState(
        () => index = selected < head
            ? section.current
            : (selected - head) * size,
      );
      _reveal(jump: true);
    } finally {
      _jumping = false;
    }
  }

  void _change(int step) {
    final next = (group + step).clamp(0, widget.groups.length - 1);
    if (group == next) return;
    positions[group] = index;
    setState(() {
      group = next;
      _beforeOrder = null;
      index = (positions[group] ?? section.current).clamp(
        0,
        last,
      );
    });
    _reveal(jump: true);
  }

  void _commit(int selected) {
    if (_closing || ModalRoute.isCurrentOf(context) != true) return;
    if (selected < 0 && !section.startsFirst && widget.reorder != null) {
      final ordered = widget.reorder!(group);
      if (ordered != null && ordered.rows.isNotEmpty) {
        setState(() {
          reordered[group] = ordered;
          _beforeOrder = null;
          index = ordered.current.clamp(0, last);
        });
        _reveal(jump: true);
        return;
      }
    }
    _closing = true;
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
    if (_closing || _jumping) return;
    switch (key) {
      case TvKey.back:
        _closing = true;
        Navigator.pop(context);
      case TvKey.left || TvKey.right:
        final step = key == TvKey.right ? 1 : -1;
        if (widget.groups.length > 1) {
          _change(step);
        } else {
          _page(step);
        }
      case TvKey.next || TvKey.previous:
        _page(key == TvKey.next ? 1 : -1);
      case TvKey.up || TvKey.down:
        if (index == 0 && key == TvKey.up) _beforeOrder = 0;
        setState(
          () => index = (index + (key == TvKey.up ? -1 : 1)).clamp(
            canReverse ? -1 : 0,
            last,
          ),
        );
        _reveal();
      case TvKey.menu:
        if (canReverse) {
          if (index >= 0) _beforeOrder = index;
          setState(
            () => index = index < 0
                ? (_beforeOrder ?? section.current).clamp(0, last)
                : -1,
          );
          _reveal();
        }
      case TvKey.ok || TvKey.play || TvKey.toggle:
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
      onHold: canJump ? _jump : null,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: TvEpisodePanel.panelWidth,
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
                        section.reversed ? '切换到正序' : '切换到倒序',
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
                      index == section.rows.length
                          ? '加载更多'
                          : '${index < 0 ? "" : "${index + 1} / "}${section.rows.length} 集${section.more ? ' +' : ''}',
                      style: const TextStyle(color: soft, fontSize: 14),
                    ),
                    if (canReverse)
                      Text(
                        section.reversed ? '  ·  倒序' : '  ·  正序',
                        style: const TextStyle(color: soft, fontSize: 14),
                      ),
                    const SizedBox(width: 12),
                    if (section.currentTitle case final title?)
                      Expanded(
                        child: Text(
                          '正在播放  $title',
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            color: accent,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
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
                        onLongPress: canJump ? _jump : null,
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
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    [
                      if (grouped) '左右 切换分组' else if (last >= 4) '左右 翻页',
                      '上下 选择',
                      if (index == section.rows.length)
                        '确认 加载'
                      else if (index < 0)
                        (section.startsFirst ? '确认 从首集播放' : '确认 调整顺序')
                      else
                        '确认 播放',
                      if (canJump) '长按 定位',
                      if (canReverse) '菜单 排序',
                    ].join('    '),
                    style: const TextStyle(color: soft, fontSize: 13),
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

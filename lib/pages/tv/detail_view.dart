import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

enum TvDetailOp {
  author,
  follow,
  intro,
  play,
  comments,
  like,
  coin,
  favorite,
  later,
  more,
  tag,
  part,
  season,
  related,
  playRelated,
  retry,
}

typedef TvDetailButton = ({
  TvDetailOp op,
  String title,
  IconData icon,
  bool active,
});
typedef TvDetailChoice = ({String title, String note});
typedef TvRelatedCard = ({
  String title,
  String? cover,
  String note,
  String duration,
  String? badge,
});

/// Keep the cursor on the same section when async metadata adds tags or episodes.
class TvDetailView extends StatefulWidget {
  const TvDetailView({
    super.key,
    required this.title,
    required this.metadata,
    required this.description,
    required this.buttons,
    required this.activate,
    this.cover,
    this.author,
    this.avatar,
    this.canOpenAuthor = false,
    this.canFollow = false,
    this.followed,
    this.badge,
    this.duration = '',
    this.progress = 0,
    this.tags = const [],
    this.parts = const [],
    this.part = 0,
    this.seasonName = '合集',
    this.episodes = const [],
    this.episode = 0,
    this.related = const [],
    this.loading = false,
    this.error = false,
  });

  final String title, metadata, description, duration, seasonName;
  final String? cover, author, avatar, badge;
  final bool canOpenAuthor, canFollow, loading, error;
  final bool? followed;
  final double progress;
  final int part, episode;
  final List<TvDetailButton> buttons;
  final List<String> tags;
  final List<TvDetailChoice> parts, episodes;
  final List<TvRelatedCard> related;
  final void Function(TvDetailOp, int) activate;

  @override
  State<TvDetailView> createState() => _TvDetailViewState();
}

class _TvDetailViewState extends State<TvDetailView> {
  final _page = ScrollController();
  final _tags = ScrollController();
  final _header = GlobalKey();
  final _sectionKeys = <TvDetailOp, GlobalKey>{};
  final _tagKeys = <int, GlobalKey>{};
  TvDetailOp row = .play;
  final _positions = <TvDetailOp, int>{};
  int columns = 4;
  double extent = 0;

  @override
  void dispose() {
    _page.dispose();
    _tags.dispose();
    super.dispose();
  }

  Map<TvDetailOp, int> get _sections => {
    if (widget.canOpenAuthor) TvDetailOp.author: widget.canFollow ? 2 : 1,
    TvDetailOp.intro: 1,
    TvDetailOp.play: widget.buttons.length,
    if (widget.tags.isNotEmpty) TvDetailOp.tag: widget.tags.length,
    if (widget.parts.isNotEmpty) TvDetailOp.part: widget.parts.length,
    if (widget.episodes.isNotEmpty) TvDetailOp.season: widget.episodes.length,
    if (widget.related.isNotEmpty) TvDetailOp.related: widget.related.length,
    if (widget.error && !widget.loading) TvDetailOp.retry: 1,
  };

  int _cursor(TvDetailOp group) =>
      (_positions[group] ??
              switch (group) {
                TvDetailOp.part => widget.part,
                TvDetailOp.season => widget.episode,
                _ => 0,
              })
          .clamp(0, math.max(0, (_sections[group] ?? 0) - 1));

  @override
  void didUpdateWidget(covariant TvDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sections.containsKey(row)) {
      row = .play;
      _positions[row] = 0;
    }
    if (widget.tags.length != oldWidget.tags.length ||
        widget.parts.length != oldWidget.parts.length ||
        widget.episodes.length != oldWidget.episodes.length ||
        widget.related.length != oldWidget.related.length ||
        widget.error != oldWidget.error) {
      _reveal();
    }
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_page.hasClients) return;
      final scroll = _page.position;
      double offset = 0;
      if (row == .related) {
        final height = _header.currentContext?.size?.height ?? 0;
        final top = height + (_cursor(row) ~/ columns) * extent;
        offset = _offset(scroll, top - 40, top + extent + 8);
      } else if (row == .retry) {
        offset = scroll.maxScrollExtent;
      } else if (_sectionKeys[row]?.currentContext case final section?) {
        final box = section.findRenderObject()! as RenderBox;
        final root = _header.currentContext!.findRenderObject();
        final top = box.localToGlobal(Offset.zero, ancestor: root).dy;
        offset = _offset(scroll, top - 10, top + box.size.height + 18);
      }
      _move(scroll, offset);
      if (row == .tag && _tags.hasClients) {
        final node = _tagKeys[_cursor(row)]?.currentContext?.findRenderObject();
        if (node != null) {
          _tags.position.ensureVisible(
            node,
            alignment: .35,
            duration: const Duration(milliseconds: 135),
            curve: Curves.easeOut,
          );
        }
      }
    });
  }

  static double _offset(ScrollPosition scroll, double start, double end) {
    if (start < scroll.pixels) return start;
    if (end > scroll.pixels + scroll.viewportDimension) {
      return end - scroll.viewportDimension;
    }
    return scroll.pixels;
  }

  static void _move(ScrollPosition scroll, double offset) {
    final next = offset.clamp(0.0, scroll.maxScrollExtent);
    if ((next - scroll.pixels).abs() < .5 &&
        !scroll.isScrollingNotifier.value) {
      return;
    }
    scroll.animateTo(
      next,
      duration: const Duration(milliseconds: 155),
      curve: Curves.easeOutCubic,
    );
  }

  void _select(TvDetailOp group, int position) {
    setState(() {
      row = group;
      _positions[group] = position;
    });
    _reveal();
  }

  void _activate(TvDetailOp group, int position) {
    _select(group, position);
    final action = switch (group) {
      TvDetailOp.play => widget.buttons[position].op,
      TvDetailOp.author when position == 1 => TvDetailOp.follow,
      _ => group,
    };
    widget.activate(action, position);
  }

  void _key(TvKey key) {
    final sections = _sections;
    final pos = _cursor(row);
    final count = sections[row]!;
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.ok:
        _activate(row, pos);
      case TvKey.menu:
        widget.activate(.more, 0);
      case TvKey.play || TvKey.toggle:
        final action = switch (row) {
          TvDetailOp.related => TvDetailOp.playRelated,
          TvDetailOp.part || TvDetailOp.season => row,
          _ => TvDetailOp.play,
        };
        widget.activate(action, pos);
      case TvKey.left || TvKey.right:
        final dx = key == .left ? -1 : 1;
        final next = pos + dx;
        if (next < 0 ||
            next >= count ||
            (row == .related && next ~/ columns != pos ~/ columns)) {
          return;
        }
        _select(row, next);
      case TvKey.up || TvKey.down:
        final dy = key == .up ? -1 : 1;
        if (row == .related) {
          final nextRow = pos ~/ columns + dy;
          if (nextRow >= 0 && nextRow * columns < count) {
            _select(row, math.min(count - 1, pos + dy * columns));
            return;
          }
        }
        final keys = sections.keys.toList();
        final target = keys.indexOf(row) + dy;
        final next = target < 0 ? null : keys.elementAtOrNull(target);
        if (next != null) _select(next, _cursor(next));
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: TvBackdrop(
      child: TvStage(
        child: LayoutBuilder(
          builder: (context, size) {
            const margin = 34.0, gap = 16.0;
            final width = size.maxWidth - margin * 2;
            columns = (width / 211).floor().clamp(4, 6);
            extent =
                (width - gap * (columns - 1)) / columns * 9 / 16 +
                68 * TvLook.font +
                14;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: margin),
              child: CustomScrollView(
                controller: _page,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      key: _header,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 28),
                        _overview(width),
                        const SizedBox(height: 18),
                        _actions(),
                        if (widget.tags.isNotEmpty) _tagRow(),
                        if (widget.parts.isNotEmpty)
                          _rail(.part, '分 P', widget.parts, widget.part),
                        if (widget.episodes.isNotEmpty)
                          _rail(
                            .season,
                            widget.seasonName,
                            widget.episodes,
                            widget.episode,
                          ),
                        const SizedBox(height: 21),
                        _heading('相关推荐', widget.related.length),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                  SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: gap,
                      mainAxisExtent: extent,
                    ),
                    itemCount: widget.related.length,
                    itemBuilder: (_, i) => _related(i),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 28),
                      child: Center(
                        child: widget.loading
                            ? Text(
                                '加载中…',
                                style: TextStyle(
                                  color: TvLook.hint,
                                  fontSize: 14,
                                ),
                              )
                            : widget.error
                            ? TvButton(
                                '重新加载',
                                focused: row == .retry,
                                onTap: () => _activate(.retry, 0),
                                icon: Icons.refresh_rounded,
                              )
                            : widget.related.isEmpty
                            ? Text(
                                '暂无推荐',
                                style: TextStyle(
                                  color: TvLook.hint,
                                  fontSize: 14,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _overview(double width) {
    final accent = tvAccent(context);
    final author = row == .author && _cursor(row) == 0;
    final follow = row == .author && _cursor(row) == 1;
    return Row(
      children: [
        SizedBox(
          width: math.min(422.0, width * .37),
          child: GestureDetector(
            onTap: () => _activate(.play, 0),
            child: _picture(
              widget.cover,
              widget.duration,
              widget.badge,
              featured: true,
            ),
          ),
        ),
        const SizedBox(width: 25),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => _activate(.intro, 0),
                child: Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 23,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.metadata,
                  style: TextStyle(color: TvLook.hint, fontSize: 13.5),
                ),
              ),
              if (widget.author?.isNotEmpty == true ||
                  widget.canOpenAuthor) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Flexible(
                      child: GestureDetector(
                        onTap: widget.canOpenAuthor
                            ? () => _activate(.author, 0)
                            : null,
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(3, 3, 10, 3),
                          decoration: BoxDecoration(
                            color: author ? accent : TvLook.card,
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipOval(
                                child: SizedBox.square(
                                  dimension: 32,
                                  child: TvCover(widget.avatar, avatar: true),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  widget.author ?? 'UP 主主页',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: author ? ink : TvLook.text,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              if (widget.canOpenAuthor)
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: author ? ink : TvLook.hint,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (widget.canFollow) ...[
                      const SizedBox(width: 10),
                      TvButton(
                        widget.followed == true
                            ? '已关注'
                            : widget.followed == null
                            ? '关注管理'
                            : '关注',
                        icon: widget.followed == true
                            ? Icons.check_rounded
                            : Icons.add_rounded,
                        focused: follow,
                        onTap: () => _activate(.author, 1),
                        size: 13,
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => _activate(.intro, 0),
                behavior: HitTestBehavior.opaque,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.description.replaceAll(RegExp(r'\s+'), ' '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: row == .intro
                              ? tvLabelAccent(context)
                              : TvLook.hint,
                          height: 1.36,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _pill('简介', row == .intro, Icons.expand_more_rounded),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _actions() => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      spacing: 10,
      children: [
        for (final (i, button) in widget.buttons.indexed)
          TvButton(
            button.title,
            icon: button.icon,
            selected: button.active,
            focused: row == .play && _cursor(.play) == i,
            onTap: () => _activate(.play, i),
          ),
      ],
    ),
  );

  Widget _pill(String text, bool focused, [IconData? icon]) {
    final color = focused ? ink : TvLook.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: focused ? tvAccent(context) : TvLook.card,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: color),
            ),
          ),
          if (icon != null) Icon(icon, size: 16, color: color),
        ],
      ),
    );
  }

  Widget _tagRow() => Padding(
    key: _sectionKeys.putIfAbsent(.tag, GlobalKey.new),
    padding: const EdgeInsets.only(top: 14),
    child: SingleChildScrollView(
      controller: _tags,
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 9,
        children: [
          for (final (i, tag) in widget.tags.indexed)
            GestureDetector(
              key: _tagKeys.putIfAbsent(i, GlobalKey.new),
              onTap: () => _activate(.tag, i),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 242),
                child: _pill(tag, row == .tag && _cursor(.tag) == i),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _heading(String title, int count, [int? index]) => Row(
    children: [
      Flexible(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      if (count > 0) ...[
        const SizedBox(width: 10),
        Text(
          index == null ? '$count' : '${index + 1} / $count',
          style: TextStyle(fontSize: 13, color: TvLook.hint),
        ),
      ],
    ],
  );

  Widget _rail(
    TvDetailOp group,
    String title,
    List<TvDetailChoice> choices,
    int current,
  ) {
    final cursor = _cursor(group);
    return Padding(
      key: _sectionKeys.putIfAbsent(group, GlobalKey.new),
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(title, choices.length, cursor),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (_, bounds) {
              final count = (bounds.maxWidth / (177 * TvLook.font))
                  .floor()
                  .clamp(4, 6);
              return _DetailRail(
                width: bounds.maxWidth / count,
                entries: choices,
                current: current,
                cursor: cursor,
                focused: row == group,
                onTap: (index) => _activate(group, index),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _picture(
    String? cover,
    String duration,
    String? badge, {
    bool featured = false,
    bool focused = false,
  }) {
    final accent = tvAccent(context);
    Widget label(String text, Color color) => Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: featured ? 14 : 11.5,
        ),
      ),
    );
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          border: focused ? Border.all(color: accent, width: 3) : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Stack(
            fit: StackFit.expand,
            children: [
              TvCover(cover, featured: featured),
              if (badge?.isNotEmpty == true)
                Positioned(
                  left: 10,
                  top: 9,
                  child: label(badge!, const Color(0xffa53d61)),
                ),
              if (duration.isNotEmpty)
                Positioned(
                  bottom: 9,
                  right: 10,
                  child: label(duration, Colors.black54),
                ),
              if (featured && widget.progress > 0)
                Align(
                  alignment: Alignment.bottomLeft,
                  child: LinearProgressIndicator(
                    value: widget.progress.clamp(0.0, 1.0),
                    backgroundColor: Colors.black38,
                    color: accent,
                    minHeight: 4,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _related(int index) {
    final card = widget.related[index];
    final focused = row == .related && _cursor(.related) == index;
    return GestureDetector(
      onTap: () => _activate(.related, index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _picture(card.cover, card.duration, card.badge, focused: focused),
          const SizedBox(height: 7),
          Text(
            card.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: focused ? tvLabelAccent(context) : TvLook.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            card.note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: TvLook.hint),
          ),
        ],
      ),
    );
  }
}

class _DetailRail extends StatefulWidget {
  const _DetailRail({
    required this.width,
    required this.entries,
    required this.current,
    required this.cursor,
    required this.focused,
    required this.onTap,
  });

  final double width;
  final List<TvDetailChoice> entries;
  final int current, cursor;
  final bool focused;
  final ValueChanged<int> onTap;

  @override
  State<_DetailRail> createState() => _DetailRailState();
}

class _DetailRailState extends State<_DetailRail> {
  double get width => widget.width;
  late final scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset: math.max(0, widget.cursor - 1) * width,
  );

  @override
  void didUpdateWidget(covariant _DetailRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.width == width &&
        oldWidget.cursor == widget.cursor &&
        oldWidget.focused == widget.focused) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final x = widget.cursor * width;
      final offset = _TvDetailViewState._offset(scroll.position, x, x + width);
      _TvDetailViewState._move(
        scroll.position,
        (offset / width).round() * width,
      );
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24 + 52 * TvLook.font,
    child: ListView.builder(
      controller: scroll,
      padding: EdgeInsets.zero,
      scrollDirection: Axis.horizontal,
      itemExtent: width,
      itemCount: widget.entries.length,
      itemBuilder: (_, i) {
        final item = widget.entries[i];
        final selected = widget.current == i;
        final focus = widget.focused && i == widget.cursor;
        return GestureDetector(
          onTap: () => widget.onTap(i),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: focus ? tvAccent(context) : TvLook.card,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: focus
                        ? ink
                        : selected
                        ? tvLabelAccent(context)
                        : TvLook.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [if (selected) '当前', item.note].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: focus ? ink : TvLook.hint,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

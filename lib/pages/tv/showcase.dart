part of 'home.dart';

// Some app recommendations and history entries omit the publish time.
// Resolve only visible cards, serially, without delaying the grid or loading
// a full page of details when the remote scrolls through it quickly.
class _WorkByline extends StatefulWidget {
  const _WorkByline({
    required super.key,
    required this.item,
    this.featured = false,
  });
  final TvItem item;
  final bool featured;
  @override
  State<_WorkByline> createState() => _WorkBylineState();
}

class _WorkBylineState extends State<_WorkByline> {
  static final _cache = <String, ({String? author, int? published})>{};
  static Future<void> _tail = Future.value();
  ScrollableState? _scroll;
  ScrollPosition? _position;
  Timer? _timer;
  bool _queued = false;
  bool get _missing =>
      widget.item.queueEntry != null &&
      ((widget.item.published ?? 0) <= 0 ||
          (widget.item.by ?? '').trim().isEmpty) &&
      !_cache.containsKey(widget.item.bvid);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.removeListener(_schedule);
    _scroll = Scrollable.maybeOf(context);
    _position = _scroll?.position;
    _position?.addListener(_schedule);
    _schedule();
  }

  void _schedule() {
    if (_queued || !_missing) return;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || !_visible()) return;
      _queued = true;
      _tail = _tail.then((_) async {
        try {
          if (!mounted || !_visible()) return;
          if (!_missing) {
            setState(() {});
            return;
          }
          final id = widget.item.bvid!;
          final info = (await VideoHttp.videoIntro(bvid: id)).data;
          if (_cache.length >= 256) _cache.remove(_cache.keys.first);
          _cache[id] = (author: info.owner?.name, published: info.pubdate);
          if (mounted) setState(() {});
        } catch (_) {
          // Keep the original author when the metadata service is unavailable.
        } finally {
          _queued = false;
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      });
    });
  }

  bool _visible() {
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final view = _scroll?.context.findRenderObject();
    final card = context.findRenderObject();
    if (view is! RenderBox ||
        card is! RenderBox ||
        !card.attached ||
        !card.hasSize) {
      return false;
    }
    final top = card.localToGlobal(Offset.zero, ancestor: view).dy;
    return top < view.size.height && top + card.size.height > 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _position?.removeListener(_schedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final extra = _cache[item.bvid];
    return TvByline(
      (item.by ?? '').trim().isEmpty ? extra?.author : item.by,
      (item.published ?? 0) > 0 ? item.published : extra?.published,
      featured: widget.featured,
    );
  }
}

class _Showcase extends StatelessWidget {
  const _Showcase({
    required this.item,
    required this.count,
    required this.slide,
    required this.focused,
    required this.onOpen,
    required this.onSelect,
    required this.onActions,
  });
  final TvItem item;
  final int count, slide;
  final bool focused;
  final VoidCallback onOpen, onActions;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final shade = Color.lerp(const Color(0xff10141e), accent, .135)!;
    final duration = item.duration ?? 0;
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onActions,
      onHorizontalDragEnd: (details) {
        final speed = details.primaryVelocity ?? 0;
        if (speed.abs() > 90) {
          onSelect((slide + (speed < 0 ? 1 : -1)).clamp(0, count - 1));
        }
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: LayoutBuilder(
          builder: (_, size) {
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: shade),
                Positioned.fill(
                  left: size.maxWidth * .40,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    layoutBuilder: (child, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?child],
                    ),
                    child: SizedBox.expand(
                      key: ValueKey(item.identity),
                      child: TvCover(item.cover, featured: true),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        shade,
                        shade,
                        shade.withValues(alpha: .89),
                        shade.withValues(alpha: .28),
                        Colors.transparent,
                      ],
                      stops: const [0, .39, .465, .598, .72],
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Color(0x99020911),
                        Colors.transparent,
                        Color(0x09000000),
                      ],
                      stops: [0, .55, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 30,
                  top: 0,
                  bottom: 0,
                  width: size.maxWidth * .45,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: size.maxWidth * .45,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                color: accent,
                                size: 17,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                '今日精选',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.5,
                                ),
                              ),
                              if (item.badge == '充电专属') ...[
                                const SizedBox(width: 10),
                                Text(
                                  '充电专属',
                                  style: TextStyle(
                                    color: accent,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                              const SizedBox(width: 14),
                              Text(
                                '${(slide + 1).toString().padLeft(2, '0')}  /  ${count.toString().padLeft(2, '0')}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white60,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: size.maxHeight * .061),
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              fontSize: (size.maxHeight * .117).clamp(
                                25.0,
                                33.0,
                              ),
                              height: 1.22,
                              letterSpacing: .15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              if (item.by?.isNotEmpty == true ||
                                  item.queueEntry != null) ...[
                                const Icon(
                                  Icons.account_circle_outlined,
                                  color: Colors.white70,
                                  size: 17,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: _WorkByline(
                                    key: ValueKey(item.identity),
                                    item: item,
                                    featured: true,
                                  ),
                                ),
                                const SizedBox(width: 16),
                              ],
                              if (item.views != null) ...[
                                const Icon(
                                  Icons.play_circle_outline_rounded,
                                  color: Colors.white70,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  item.views!,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(width: 15),
                              ],
                              if (duration > 0)
                                Text(
                                  DurationUtils.formatDuration(duration),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                            ],
                          ),
                          SizedBox(height: size.maxHeight * .09),
                          Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                height: 41,
                                padding: const EdgeInsets.fromLTRB(
                                  15,
                                  0,
                                  19,
                                  0,
                                ),
                                decoration: BoxDecoration(
                                  color: focused ? accent : Colors.white12,
                                  borderRadius: BorderRadius.circular(24),
                                  boxShadow: focused
                                      ? [
                                          BoxShadow(
                                            color: accent.withValues(alpha: .2),
                                            blurRadius: 24,
                                            offset: const Offset(0, 4),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.play_arrow_rounded,
                                      size: 25,
                                      color: focused ? ink : Colors.white,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '立即播放',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: focused ? ink : Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 18),
                              if (item.bvid != null && focused)
                                const Text(
                                  '长按确认 更多',
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 20,
                  right: 23,
                  child: Row(
                    children: [
                      for (int i = 0; i < count; i++)
                        GestureDetector(
                          onTap: () => onSelect(i),
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 8,
                            ),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: i == slide ? 24 : 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: i == slide ? accent : Colors.white60,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: focused
                            ? accent.withValues(alpha: .72)
                            : Colors.white12,
                        width: focused ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

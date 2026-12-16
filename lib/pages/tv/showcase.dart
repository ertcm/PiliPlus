part of 'home.dart';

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
                  child: Column(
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
                          fontSize: (size.maxHeight * .117).clamp(25.0, 33.0),
                          height: 1.22,
                          letterSpacing: .15,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (item.by?.isNotEmpty == true) ...[
                            const Icon(
                              Icons.account_circle_outlined,
                              color: Colors.white70,
                              size: 17,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                item.by!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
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
                            padding: const EdgeInsets.fromLTRB(15, 0, 19, 0),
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

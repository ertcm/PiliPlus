import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

class TvEmote {
  TvEmote(this.text, Iterable<String?> urls, {this.large = false})
    : sources = {for (final url in urls) ?tvMediaUrl(url)}.toList();
  final String text;
  final List<String> sources;
  final bool large;
}

Map<String, TvEmote> tvReplyEmotes(Map? values) {
  if (values == null) return const {};
  final result = <String, TvEmote>{};
  for (final entry in values.entries) {
    final key = entry.key;
    final data = entry.value;
    if (key is! String || key.isEmpty || data is! Map) continue;
    final meta = data['meta'];
    final size = data['size'] ?? (meta is Map ? meta['size'] : null);
    final emote = TvEmote(key, [
      for (final field in const ['webp_url', 'gif_url', 'url'])
        if (data[field] case final String url) url,
    ], large: (int.tryParse('$size') ?? 1) > 1);
    if (emote.sources.isNotEmpty) result[key] = emote;
  }
  return result;
}

class TvEmoteImage extends StatelessWidget {
  const TvEmoteImage(this.emote, this.size, {super.key});
  final TvEmote emote;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget load(int index) {
      if (index == emote.sources.length) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(emote.text, maxLines: 1),
        );
      }
      final url = emote.sources[index];
      return Image(
        key: ValueKey(url),
        image: ResizeImage(
          TvCover.provider(url),
          width: 160,
          height: 160,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => load(index + 1),
      );
    }

    return Semantics(
      label: emote.text,
      image: true,
      excludeSemantics: true,
      child: SizedBox.square(dimension: size, child: load(0)),
    );
  }
}

WidgetSpan tvEmoteSpan(TvEmote item, double size) => WidgetSpan(
  alignment: PlaceholderAlignment.middle,
  child: TvEmoteImage(item, size),
);

class TvEmoteText extends StatelessWidget {
  const TvEmoteText(
    this.text, {
    super.key,
    required this.emotes,
    required this.style,
    this.maxLines,
  });
  final String text;
  final Map<String, TvEmote> emotes;
  final TextStyle style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final keys =
        emotes.keys
            .where(
              (key) =>
                  key.isNotEmpty &&
                  emotes[key]!.sources.isNotEmpty &&
                  text.contains(key),
            )
            .toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    final overflow = maxLines == null
        ? TextOverflow.clip
        : TextOverflow.ellipsis;
    if (keys.isEmpty) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    final pattern = RegExp(keys.map(RegExp.escape).join('|'));
    final spans = <InlineSpan>[];
    int start = 0;
    final font = style.fontSize ?? 16;
    for (final match in pattern.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      final item = emotes[match[0]]!;
      spans.add(
        tvEmoteSpan(
          item,
          font *
              (maxLines != null
                  ? 1.25
                  : item.large
                  ? 2.25
                  : 1.35),
        ),
      );
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}

class TvEmotePack {
  TvEmotePack(this.name, this.cover, this.items, {this.textOnly = false});
  final String name;
  final TvEmote cover;
  final List<TvEmote> items;
  final bool textOnly;
}

class TvEmotePicker extends StatefulWidget {
  const TvEmotePicker(this.packs, {super.key, this.initialPack = 0});
  final List<TvEmotePack> packs;
  final int initialPack;
  @override
  State<TvEmotePicker> createState() => _TvEmotePickerState();
}

class _TvEmotePickerState extends State<TvEmotePicker> {
  final groups = ScrollController(), grid = ScrollController();
  late int group = widget.initialPack.clamp(0, widget.packs.length - 1);
  int index = 0;
  bool sidebar = false;
  TvEmotePack get pack => widget.packs[group];
  int get columns => pack.textOnly
      ? 4
      : pack.items.first.large
      ? 6
      : 8;
  double get row => pack.textOnly
      ? 62
      : pack.items.first.large
      ? 92
      : 70;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) revealRow(groups, group, 60);
    });
  }

  @override
  void dispose() {
    groups.dispose();
    grid.dispose();
    super.dispose();
  }

  void select(int i) => Navigator.pop(context, (group, pack.items[i]));
  void change(int i, {bool enter = false}) {
    if (group != i) {
      if (grid.hasClients) grid.jumpTo(0);
      index = 0;
      group = i;
      revealRow(groups, i, 60);
    }
    setState(() => sidebar = !enter);
  }

  void key(TvKey key) {
    if (key == TvKey.back) {
      Navigator.pop(context);
      return;
    }
    final dy = key == TvKey.up
        ? -1
        : key == TvKey.down
        ? 1
        : 0;
    if (sidebar) {
      if (dy != 0) change((group + dy).clamp(0, widget.packs.length - 1));
      if (key == TvKey.right || key == TvKey.ok) change(group, enter: true);
      return;
    }
    if (key == TvKey.ok) {
      select(index);
      return;
    }
    if (key == TvKey.left && index % columns == 0) {
      change(group);
      return;
    }
    final last = pack.items.length - 1;
    setState(() {
      if (dy < 0 && index >= columns) index -= columns;
      if (dy > 0 && index ~/ columns < last ~/ columns) {
        index = (index + columns).clamp(0, last);
      }
      if (key == TvKey.left) index--;
      if (key == TvKey.right &&
          index % columns != columns - 1 &&
          index < last) {
        index++;
      }
    });
    revealRow(grid, index ~/ columns, row);
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final current = pack.items[index];
    BoxDecoration box(bool focused, {bool active = false}) => BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      color: focused
          ? accent.withValues(alpha: .26)
          : active
          ? accent.withValues(alpha: .13)
          : Colors.white.withValues(alpha: .05),
      border: Border.all(
        width: 2,
        color: focused ? accent : Colors.transparent,
      ),
    );
    return Remote(
      onKey: key,
      child: TvStage(
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              width: 884,
              height: 492,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
              decoration: tvPanel(context),
              child: Column(
                children: [
                  SizedBox(
                    height: 66,
                    child: Row(
                      children: [
                        const Text(
                          '表情',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Text(
                            pack.name,
                            style: TextStyle(color: accent, fontSize: 17),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (current.sources.isNotEmpty)
                          TvEmoteImage(current, 56),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 280),
                          child: Text(
                            current.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(
                          width: 203,
                          child: ListView.builder(
                            controller: groups,
                            itemExtent: 60,
                            itemCount: widget.packs.length,
                            itemBuilder: (_, i) {
                              final p = widget.packs[i];
                              return GestureDetector(
                                onTap: () => change(i, enter: true),
                                child: Container(
                                  margin: const EdgeInsets.all(3),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                  ),
                                  decoration: box(
                                    sidebar && i == group,
                                    active: i == group,
                                  ),
                                  child: Row(
                                    children: [
                                      if (p.cover.sources.isNotEmpty)
                                        TvEmoteImage(p.cover, 34)
                                      else
                                        const Icon(
                                          Icons.emoji_emotions_outlined,
                                          color: soft,
                                        ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            color: group == i
                                                ? accent
                                                : Colors.white,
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
                        const SizedBox(width: 18),
                        Expanded(
                          child: GridView.builder(
                            controller: grid,
                            itemCount: pack.items.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  mainAxisExtent: row,
                                ),
                            itemBuilder: (_, i) {
                              final item = pack.items[i];
                              return GestureDetector(
                                onTap: () => select(i),
                                child: Container(
                                  margin: const EdgeInsets.all(3),
                                  padding: const EdgeInsets.all(7),
                                  alignment: Alignment.center,
                                  decoration: box(!sidebar && index == i),
                                  child: item.sources.isEmpty
                                      ? FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(item.text),
                                        )
                                      : TvEmoteImage(item, row - 22),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          sidebar
                              ? '↑ ↓ 切换表情包    → 进入表情    返回 关闭'
                              : '方向键选择    首列按左切换表情包    确认 插入    返回 关闭',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, color: soft),
                        ),
                      ),
                      Text(
                        '${index + 1} / ${pack.items.length}',
                        style: const TextStyle(fontSize: 14, color: soft),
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

/// Returns a one-based track index, or zero for "off". A saved language
/// breaks ties within each tier, but cannot bypass the "skip AI" preference.
int tvSubtitleIndex(
  List<String> codes, {
  List<bool> aiTracks = const [],
  required String preferred,
  required int mode,
  required bool muted,
}) {
  if (mode == 0) return 0;
  String normalize(String code) =>
      code.toLowerCase().replaceAll('_', '-').replaceFirst(RegExp(r'^ai-'), '');
  final target = normalize(preferred);
  int human = 0, ai = 0, preferredAi = 0;
  for (final (i, code) in codes.indexed) {
    final lang = normalize(code);
    final matches =
        target.isNotEmpty && (lang == target || lang.startsWith('$target-'));
    if (aiTracks.elementAtOrNull(i) == true ||
        code.toLowerCase().startsWith('ai-') ||
        code.toLowerCase().startsWith('ai_')) {
      if (ai == 0) ai = i + 1;
      if (matches && preferredAi == 0) preferredAi = i + 1;
    } else {
      if (matches) return i + 1;
      if (human == 0) human = i + 1;
    }
  }
  if (human != 0 || mode == 2 || (mode == 3 && !muted)) return human;
  return preferredAi != 0 ? preferredAi : ai;
}

/// Produce disjoint caption intervals so the player only needs one binary
/// search on each clock tick, including after a backwards seek.
List<(int, int, String)> tvVttCues(String raw) {
  final time = RegExp(r'(?:(\d{1,7}):)?([0-5]?\d):([0-5]\d)[.,](\d{1,3})');
  int ms(Match match) =>
      ((int.parse(match[1] ?? '0') * 60 + int.parse(match[2]!)) * 60 +
              int.parse(match[3]!)) *
          1000 +
      int.parse(match[4]!.padRight(3, '0'));
  final tags = RegExp(
    r'<(?:/?(?:b|i|u|font|ruby|rt|c|v|lang)(?=[. />])[^>]*|\d[\d:.]*)>',
    caseSensitive: false,
  );
  final gap = RegExp(r'\n\s*\n');
  final cues = <(int, int, String)>[];
  final source = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  var ordered = true;
  for (final block in source.split(gap)) {
    final lines = block.trim().split('\n');
    if (lines.first == 'NOTE' || lines.first.startsWith('NOTE ')) continue;
    final i = lines.indexWhere((line) => line.contains('-->'));
    if (i < 0 || i + 1 >= lines.length) continue;
    final limits = lines[i].split('-->');
    if (limits.length != 2) continue;
    final left = limits.first.trim();
    final right = limits.last.trim();
    final start = time.matchAsPrefix(left), end = time.matchAsPrefix(right);
    if (start == null ||
        end == null ||
        start.end != left.length ||
        end.end != right.length && right[end.end].trim().isNotEmpty) {
      continue;
    }
    final a = ms(start), b = ms(end);
    if (a >= b) continue;
    final text = lines
        .skip(i + 1)
        .join('\n')
        .replaceAll(tags, '')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', '\u00a0')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&')
        .trim();
    if (text.isEmpty) continue;
    if (cues.isNotEmpty && a < cues.last.$2) ordered = false;
    cues.add((a, b, text));
  }
  if (ordered) return cues;

  // Overlapping bilingual tracks may end in a different order than they
  // started. A short caption must not erase an earlier, still-active line.
  final events = <(int, int, bool)>[];
  for (final (i, cue) in cues.indexed) {
    events
      ..add((cue.$1, i, true))
      ..add((cue.$2, i, false));
  }
  events.sort(
    (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
  );
  final active = <int, String>{};
  final result = <(int, int, String)>[];
  var previous = 0;
  for (final (t, i, enter) in events) {
    if (t > previous && active.isNotEmpty) {
      // Bound the amount of text drawn for malformed files with hundreds of
      // simultaneous rows while keeping ordinary two-language tracks intact.
      final text = active.values.take(4).toSet().join('\n');
      if (result.isNotEmpty &&
          result.last.$2 == previous &&
          result.last.$3 == text) {
        result.last = (result.last.$1, t, text);
      } else {
        result.add((previous, t, text));
      }
    }
    if (enter) {
      active[i] = cues[i].$3;
    } else {
      active.remove(i);
    }
    previous = t;
  }
  return result;
}

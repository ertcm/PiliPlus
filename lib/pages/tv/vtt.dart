/// Parse PiliPlus VTT and SRT tracks without fetching any additional content.
List<(int, int, String)> tvVttCues(String raw) {
  final time = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})');
  int ms(RegExpMatch match) =>
      ((int.parse(match[1] ?? '0') * 60 + int.parse(match[2]!)) * 60 +
              int.parse(match[3]!)) *
          1000 +
      int.parse(match[4]!.padRight(3, '0'));
  final cues = <(int, int, String)>[];
  for (final block in raw.replaceAll('\r', '').split(RegExp(r'\n\s*\n'))) {
    final lines = block.trim().split('\n');
    final i = lines.indexWhere((line) => line.contains('-->'));
    if (i < 0 || i + 1 >= lines.length) continue;
    final times = time.allMatches(lines[i]).map(ms).toList();
    if (times.length != 2 || times.last <= times.first) continue;
    final text = lines
        .skip(i + 1)
        .join('\n')
        .replaceAll(RegExp('<[^>]+>'), '')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
    cues.add((times.first, times.last, text));
  }
  cues.sort((a, b) => a.$1.compareTo(b.$1));
  return cues;
}

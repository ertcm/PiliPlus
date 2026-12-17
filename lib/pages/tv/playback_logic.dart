/// Playback positions live only as long as the originating detail page.
/// Navigating to a related video must not overwrite the current part.
class TvDetailProgress {
  TvDetailProgress(this.bvid);
  static const argument = 'tvDetailProgress';
  final String bvid;
  int? current;
  final _positions = <int, int>{};

  void record(String video, int cid, int milliseconds, int duration) {
    if (video != bvid || cid <= 0 || milliseconds <= 0) return;
    current = cid;
    _positions[cid] = duration > 0 && milliseconds >= duration - 1000
        ? 0
        : milliseconds;
  }

  int? position(int? cid) => _positions[cid];
}

String? tvAudioError(String raw) {
  const bounds = <String, Map<String, (double, double)>>{
    'dynaudnorm': {
      'g': (3, 301),
      'f': (10, 8000),
      'p': (0, 1),
      'r': (0, 1),
      'm': (1, 100),
      's': (0, 30),
    },
    'loudnorm': {'I': (-70, -5), 'LRA': (1, 50), 'TP': (-9, 0)},
  };
  final name = raw.split('=').first;
  final limits = bounds[name];
  if (limits == null || raw.length <= name.length + 1) {
    return '请填写 dynaudnorm 或 loudnorm 参数';
  }
  final seen = <String>{};
  for (final item in raw.substring(name.length + 1).split(':')) {
    final pair = item.split('='), key = pair.first;
    final v = double.tryParse(pair.last), range = limits[key];
    if (pair.length != 2 ||
        range == null ||
        !seen.add(key) ||
        v == null ||
        !v.isFinite ||
        !RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(pair.last)) {
      return '参数格式有误或重复，请参考预设';
    }
    if (v < range.$1 || v > range.$2) {
      return '$key 范围为 ${range.$1} 至 ${range.$2}';
    }
    if (key == 'g' && v % 2 != 1) return 'g 必须为奇数';
  }
  return null;
}

/// Index lookup matches PiliPlus' videoshot format, which starts with a marker
/// followed by the timestamps for the actual tiles.
typedef TvShotTile = ({int sheet, int x, int y});

TvShotTile? tvShotTile({
  required List<int> timestamps,
  required int columns,
  required int rows,
  required int sheets,
  required int second,
}) {
  if (timestamps.isEmpty || columns < 1 || rows < 1 || sheets < 1) return null;
  var lo = 0, hi = timestamps.length;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (timestamps[mid] <= second) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final perSheet = columns * rows;
  final index = (lo - 2).clamp(0, perSheet * sheets - 1);
  return (
    sheet: index ~/ perSheet,
    x: index % columns,
    y: (index % perSheet) ~/ columns,
  );
}

double tvPreviewLeft(double width, double tile, int position, int total) {
  if (total <= 0 || width <= tile) return 0;
  return (width * (position / total) - tile / 2).clamp(0.0, width - tile);
}

class TvQueueSnapshot {
  const TvQueueSnapshot(this.queue, this.index, this.cid, this.progress);
  final TvPlaylist queue;
  final int index, cid, progress;
  Map<String, Object> get record => {
    'title': queue.title,
    'index': index,
    'cid': cid,
    'progress': progress,
    'items': [
      for (final e in queue.entries) [e.bvid, e.title, e.cid, e.cover],
    ],
  };
  static TvQueueSnapshot? restore(Object? data) {
    if (data case {
      'title': String title,
      'index': int i,
      'cid': int cid,
      'progress': int progress,
      'items': List rows,
    }) {
      final queue = TvPlaylist(title, [
        for (final row in rows)
          if (row case [String bvid, String label, int? c, String? image])
            TvQueueEntry(bvid, label, cid: c, cover: image),
      ]);
      if (i >= 0 &&
          i < queue.entries.length &&
          rows.length == queue.entries.length &&
          cid > 0 &&
          progress >= 0) {
        return TvQueueSnapshot(queue, i, cid, progress);
      }
    }
    return null;
  }
}

class TvQueueEntry {
  const TvQueueEntry(
    this.bvid,
    this.title, {
    this.cid,
    this.cover,
    this.progress,
  });
  final String bvid, title;
  final int? cid, progress;
  final String? cover;
}

typedef TvQueuePage = ({List<TvQueueEntry> entries, int? next});
typedef TvPageLoader = Future<TvQueuePage> Function(int? cursor, bool reverse);

/// Keep the visible list as an independent playback session. A reversal which
/// fails to fetch or play its first item leaves the previous order intact.
class TvPlaylist {
  TvPlaylist(
    this.title,
    Iterable<TvQueueEntry> initial, {
    this.load,
    this._next,
    this.reverse = false,
  }) {
    _append(initial);
  }

  final String title;
  final bool reverse;
  final TvPageLoader? load;
  final _seen = <String>{};
  final entries = <TvQueueEntry>[];
  int? _next;
  Future<void>? _loading;
  bool get hasMore => load != null && _next != null;

  int indexOf(String bvid) => entries.indexWhere((item) => item.bvid == bvid);

  void _append(Iterable<TvQueueEntry> more) {
    for (final item in more) {
      if (item.bvid.isNotEmpty && _seen.add(item.bvid)) entries.add(item);
    }
  }

  Future<void> fetchMore() =>
      _loading ??= _fetchMore().whenComplete(() => _loading = null);

  Future<void> _fetchMore() async {
    if (!hasMore) return;
    final before = entries.length;
    final seenCursors = <int>{};
    while (hasMore && entries.length == before && seenCursors.add(_next!)) {
      final page = await load!(_next, reverse);
      _append(page.entries);
      _next = seenCursors.contains(page.next) ? null : page.next;
    }
  }

  Future<TvPlaylist> flipped() async {
    if (load == null) {
      return TvPlaylist(title, entries.reversed, reverse: !reverse);
    }
    final first = await load!(null, !reverse);
    final queue = TvPlaylist(
      title,
      first.entries,
      load: load,
      next: first.next,
      reverse: !reverse,
    );
    if (queue.entries.isEmpty && queue.hasMore) await queue.fetchMore();
    if (queue.entries.isEmpty) throw StateError('没有可以播放的视频');
    return queue;
  }

  Future<TvQueueEntry?> adjacent(
    String bvid, {
    required bool forward,
    bool loop = false,
  }) async {
    final current = indexOf(bvid);
    if (current < 0) return null;
    final target = current + (forward ? 1 : -1);
    if (target >= entries.length && hasMore) await fetchMore();
    if (target >= 0 && target < entries.length) return entries[target];
    if (!loop) return null;
    if (forward) return entries.first;
    // Do not fetch an entire remote library when pressing Previous on item 1.
    return hasMore ? null : entries.last;
  }
}

int? tvPartTarget(int current, int count, {required bool forward}) {
  if (current < 0 || current >= count) return null;
  final target = current + (forward ? 1 : -1);
  return target < 0 || target >= count ? null : target;
}

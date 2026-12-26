import 'dart:async' show Completer, StreamController;
import 'dart:ui' show AppLifecycleState;

/// Owned by the player, not by any one of its routes or native surfaces.
/// Android can deliver hidden twice and a source may finish loading between
/// paused and resumed. Resume only a play request belonging to this source.
class TvBackgroundPlayback {
  bool _suspended = false;
  bool _resume = false;

  // Native "playing" can arrive after the user has already paused, or turn
  // false on a network fault. Neither event is a new playback command.
  bool? _requested;
  bool get suspended => _suspended;
  bool get canPlayNow => !_suspended && _requested != false;
  bool get requested => _requested == true;

  void beginSource({required bool autoplay}) {
    _resume = false;
    _requested = autoplay;
  }

  // URL / track changes may complete after HOME. The temporary pause must
  // preserve playback intent, but an explicit pause or sleep timer clears it.
  bool afterChange({required bool playing, required bool failed}) =>
      _requested ?? (failed || (_suspended ? _resume : playing));

  bool requestPlay() {
    _requested = true;
    _resume = _suspended;
    return !_suspended;
  }

  void cancel() {
    _requested = false;
    _resume = false;
  }

  void update(
    AppLifecycleState state, {
    required bool playing,
    required bool allowBackground,
    required void Function() pause,
    required void Function() resume,
  }) {
    if (state == .resumed) {
      _suspended = false;
      if (_resume) {
        _resume = false;
        resume();
      }
    } else if ((state == .paused || state == .hidden || state == .detached) &&
        !_suspended &&
        !allowBackground) {
      _suspended = true;
      if (playing) {
        _resume = _requested != false;
        pause();
      }
    }
  }
}

/// Only a live source that made progress can trigger a fresh lookup. An
/// explicit pause or a new route cancels this intent. Keep a cooldown across
/// URLs so even a room returning very short playlists cannot spin forever.
class TvLiveRecovery {
  TvLiveRecovery({int Function()? clock}) : _clock = clock ?? _now;
  static final _watch = Stopwatch()..start();
  static int _now() => _watch.elapsedMilliseconds;
  final int Function() _clock;
  int _next = 0;
  bool _played = false;
  bool get hasPlayed => _played;
  bool requested = false;

  void progress(Duration value) {
    if (requested && value > Duration.zero) _played = true;
  }

  bool take({required bool visible}) {
    if (!visible || !_played || !requested || _clock() < _next) return false;
    requested = false;
    _next = _clock() + 30000;
    return true;
  }
}

/// A live edge and a not-yet-known duration must not trigger replay.
bool tvReachedEnd({
  required bool live,
  required int duration,
  required int position,
}) => !live && duration > 0 && position > 0 && duration - position <= 50;

/// Only one backend can own the player surface. If the user switches again
/// while it is opening, skip any intermediate sources still waiting to open.
class TvSourceChanges {
  int _revision = 0;
  int get revision => _revision;
  bool _closed = false;
  Future<void> _tail = Future<void>.value();

  Future<void> replace(
    Future<void> Function(bool Function() current) open,
  ) async {
    if (_closed) return;
    final id = ++_revision;
    bool current() => !_closed && id == _revision;
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      await previous;
      if (current()) await open(current);
    } finally {
      done.complete();
    }
  }

  void close() => _closed = true;
}

/// Media3 requires a positive provisional duration for every progressive part.
/// The player replaces each estimate when that part's actual timeline arrives.
List<int> tvSegmentDurations(Iterable<int> values, int totalMs) {
  final parts = values.toList();
  final missing = parts.where((d) => d <= 0).length;
  if (missing == 0) return parts;
  final known = parts.where((d) => d > 0).fold<int>(0, (a, b) => a + b);
  final remaining = totalMs - known;
  final guess = remaining >= missing
      ? remaining ~/ missing
      : known > 0
      ? known ~/ (parts.length - missing)
      : 1000;
  var extra = remaining >= missing ? remaining % missing : 0;
  for (var i = 0; i < parts.length; i++) {
    if (parts[i] > 0) continue;
    parts[i] = guess;
    if (extra > 0) {
      parts[i]++;
      extra--;
    }
  }
  return parts;
}

/// Translate known playback restrictions into actionable, local text. A
/// server message may include a request URL or credentials. Never echo it.
String tvSourceHint(String? reason, {int? code}) {
  final text = reason ?? '';
  bool mentions(List<String> words) => words.any(text.contains);
  if (code == -404 || mentions(['视频不存在', '已被删除', '已下架', '已失效'])) {
    return '视频已失效或暂时不可用，请返回选择其他视频';
  }
  if (code == 87008 || text.contains('充电')) return '该视频可能需要充电支持，请确认当前账号的观看权限';
  if (mentions(['未登录', '未登陆', '登录后', '重新登录', '登录失效'])) return '请登录有观看权限的账号后重试';
  if (mentions(['地区', '区域', '地域', '所在国家'])) return '该视频在当前地区暂时不可用';
  if (text.contains('大会员')) return '该视频需要大会员权限，请检查当前播放账号';
  if (mentions(['试看', '付费', '专属', '购买', '无权限', '观看权限'])) {
    return '该视频有观看限制，请确认当前播放账号的权限';
  }
  if (mentions(['风控验证', '站内验证'])) return '需要站内验证，请先在网络设置中完成验证';
  if (text.contains('视频片段地址缺失')) return '视频片段地址不完整，请重新加载';
  if (mentions(['网络', '连接', '超时'])) return '播放地址获取失败，请检查网络后重试';
  if (mentions(['暂无可用播放地址', '暂无可用视频流'])) return '本集暂无可用播放地址，可重新加载或选择其他分集';
  return '视频暂时无法播放，请重试或选择其他分集';
}

/// Never put a signed media URL or a platform exception in the on-screen hint.
String tvPlaybackHint(String code) {
  if (code.contains('OPEN_TIMEOUT')) return '播放器初始化超时，请重试或切换播放内核';
  if (code.contains('FRAME_TIMEOUT')) return '解码后未显示画面，请切换编码或渲染视图';
  if (code.contains('FRAME_STALL')) return '缓冲已有数据但画面停滞，请切换编码或解码器';
  if (code.contains('BUDGET_TIMEOUT')) return '多次恢复仍无法播放，请检查网络或更换线路';
  if (code.contains('READY_STALL')) return '播放进度已停滞，请重新加载或切换编码';
  if (code.contains('BUFFERING_TIMEOUT')) return '音视频缓冲没有进展，请检查网络或更换线路';
  if (code.contains('DECOD') || code.contains('FORMAT_UNSUPPORTED')) {
    return '当前设备无法解码该片源，可降低画质或在音视频设置中切换内核';
  }
  if (code.contains('BAD_HTTP_STATUS') || code.contains('BEHIND_LIVE_WINDOW')) {
    return '播放地址失效，重试将重新获取地址';
  }
  if (code.contains('FILE_NOT_FOUND') || code.contains('NO_PERMISSION')) {
    return '无法读取视频，请检查离线缓存或存储权限';
  }
  if (code.contains('NETWORK') || code.contains('TIMEOUT')) {
    return '视频连接中断，请检查网络后重试';
  }
  return '播放失败，请重试或切换画质';
}

typedef TvHistoryChange = ({int uid, int cid, String? bvid, int? seconds});

/// Keep only the latest pending position per account and part. In particular
/// an earlier (slower) request may not overwrite a seek back or completion.
/// All callers share the drain future so a sleep timer can wait for the tail.
class TvHistoryWrites {
  static final shared = TvHistoryWrites();
  final _changes = StreamController<TvHistoryChange>.broadcast();
  Stream<TvHistoryChange> get changes => _changes.stream;
  final _running = <(int, int), _HistoryWrite>{};

  Future<void> enqueue({
    required int uid,
    required int cid,
    String? bvid,
    int? seconds,
    required bool Function() allowed,
    required Future<void> Function() report,
  }) {
    final key = (uid, cid);
    final active = _running[key];
    Future<void> guarded() async {
      if (!allowed()) return;
      await report();
      if (_changes.hasListener && allowed()) {
        _changes.add((uid: uid, cid: cid, bvid: bvid, seconds: seconds));
      }
    }

    if (active != null) {
      active.pending = guarded;
      return active.done.future;
    }
    final entry = _HistoryWrite()..pending = guarded;
    _running[key] = entry;
    _drain(key, entry);
    return entry.done.future;
  }

  Future<void> _drain((int, int) key, _HistoryWrite entry) async {
    try {
      while (entry.pending != null) {
        final send = entry.pending!;
        entry.pending = null;
        try {
          await send();
        } catch (_) {
          // A network outage must neither interrupt playback nor replay
          // an older position. The next position is an independent report.
        }
      }
    } finally {
      _running.remove(key);
      entry.done.complete();
    }
  }
}

class _HistoryWrite {
  final done = Completer<void>();
  Future<void> Function()? pending;
}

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
/// One contact sheet request per video part, including negative responses.
/// An old A → B → A request may finish late. Only the current request may
/// start the cooldown. A fresh seek can retry when the cooldown expires.
class TvShotRequest<T extends Object> {
  TvShotRequest({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  (String, int)? _source;
  Future<T?>? _request;
  DateTime? _retryAfter;

  Future<T?> get((String, int) source, Future<T?> Function() fetch) {
    final active = _request;
    if (_source == source &&
        active != null &&
        (_retryAfter == null || _now().isBefore(_retryAfter!))) {
      return active;
    }
    _source = source;
    _retryAfter = null;
    late final Future<T?> request;
    request = Future<T?>.sync(fetch)
        .catchError((Object _) => null)
        .then((data) {
          if (data == null && identical(_request, request)) {
            _retryAfter = _now().add(const Duration(seconds: 30));
          }
          return data;
        });
    return _request = request;
  }
}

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

enum TvQueueKind { favorites, later, collection, uploads, search }

/// A local resume descriptor. Only identifiers and a bounded search term are
/// supported. Never persist HTTP requests, account cookies or playback URLs.
class TvQueueSource {
  const TvQueueSource(
    this.kind,
    this.id, {
    this.hot = false,
    this.word,
    this.web = false,
    this.pages,
  });
  final TvQueueKind kind;
  final int id;
  final bool hot, web;
  final String? word;
  final int? pages;

  Map<String, Object> get record => {
    'kind': kind.name,
    'id': id,
    if (hot) 'hot': true,
    if (web) 'web': true,
    'word': ?word,
    'pages': ?pages,
  };

  static TvQueueSource? restore(Object? raw) {
    if (raw case {'kind': String name, 'id': int id} when id > 0) {
      final kind = TvQueueKind.values.where((v) => v.name == name).firstOrNull;
      if (kind == null) return null;
      if (kind == TvQueueKind.search) {
        final word = raw['word'], pages = raw['pages'];
        if (word is! String ||
            word.trim().isEmpty ||
            word.length > 240 ||
            pages is! int ||
            pages < 1 ||
            pages > 1000000) {
          return null;
        }
        return TvQueueSource(
          kind,
          id,
          word: word,
          web: raw['web'] == true,
          pages: pages,
        );
      }
      return TvQueueSource(
        kind,
        id,
        hot: kind == TvQueueKind.uploads && raw['hot'] == true,
      );
    }
    return null;
  }

  bool accepts(int cursor) => switch (kind) {
    TvQueueKind.search => cursor > 0 && cursor <= (pages ?? 0),
    TvQueueKind.favorites ||
    TvQueueKind.collection ||
    TvQueueKind.later => cursor.abs() > 0,
    TvQueueKind.uploads => cursor > 0,
  };
}

typedef TvPageResolver = TvPageLoader? Function(TvQueueSource source);

class TvQueuePageLimit implements Exception {
  const TvQueuePageLimit();
}

class TvQueueSnapshot {
  const TvQueueSnapshot(this.queue, this.index, this.cid, this.progress);
  final TvPlaylist queue;
  final int index, cid, progress;
  Map<String, Object> get record => toRecord();
  Map<String, Object> toRecord({bool rememberSearch = true}) {
    final source = queue.source;
    final resume =
        source != null && (rememberSearch || source.kind != TvQueueKind.search);
    return {
      'title': queue.title,
      'index': index,
      'cid': cid,
      'progress': progress,
      'reverse': queue.reverse,
      if (resume) ...{
        'source': source.record,
        if (queue._next != null) 'next': queue._next!,
      },
      'items': [
        for (final e in queue.entries)
          [e.bvid, e.title, e.cid, e.cover, if (e.progress != null) e.progress],
      ],
    };
  }

  static TvQueueSnapshot? restore(
    Object? data, {
    Object? position,
    TvPageResolver? resolve,
  }) {
    if (data case {
      'title': String title,
      'index': int i,
      'cid': int cid,
      'progress': int progress,
      'items': List rows,
    }) {
      if (i < 0 ||
          i >= rows.length ||
          cid <= 0 ||
          progress < 0 ||
          progress > 0x7fffffffffffffff ~/ 1000) {
        return null;
      }
      final entries = <TvQueueEntry>[];
      for (final row in rows) {
        if (row case [
          String bvid,
          String label,
          int? c,
          String? image,
          ...final rest,
        ]) {
          if (bvid.isEmpty || rest.length > 1) return null;
          final p = rest.firstOrNull;
          if (p != null && (p is! int || p < 0)) return null;
          entries.add(
            TvQueueEntry(
              bvid,
              label,
              cid: c != null && c > 0 ? c : null,
              cover: image,
              progress: p as int?,
            ),
          );
        } else {
          return null;
        }
      }
      final source = TvQueueSource.restore(data['source']);
      final cursor = data['next'];
      final next = cursor is int && source?.accepts(cursor) == true
          ? cursor
          : null;
      final queue = TvPlaylist(
        title,
        entries,
        reverse: data['reverse'] == true,
        source: source,
        load: source != null && next != null ? resolve?.call(source) : null,
        next: next,
      );
      if (rows.length != queue.entries.length) return null;
      if (position
          case {
            'version': int version,
            'bvid': String bvid,
            'index': int index,
            'cid': int part,
            'progress': int ms,
          }
          when version > 0 &&
              version == data['version'] &&
              index >= 0 &&
              index < entries.length &&
              entries[index].bvid == bvid &&
              part > 0 &&
              ms >= 0 &&
              ms <= 0x7fffffffffffffff ~/ 1000) {
        return TvQueueSnapshot(queue, index, part, ms);
      }
      return TvQueueSnapshot(queue, i, cid, progress);
    }
    return null;
  }
}

/// A shape change saves the queue once. Subsequent ticks write only the active
/// item, so a long UP playlist does not get serialized on every pause.
class TvQueueCheckpoints {
  TvQueueCheckpoints(this.key);
  final String key;
  String get positionKey => '$key.position';

  (TvPlaylist, int, bool)? _saved;
  (int, int, int)? _position;
  int? _version;

  Future<void> save(
    TvQueueSnapshot snapshot, {
    required bool rememberSearch,
    required Object? previous,
    required Future<void> Function(Map<String, Object>) write,
  }) async {
    final queue = snapshot.queue;
    final shape = (queue, queue._revision, rememberSearch);
    final point = (snapshot.index, snapshot.cid, snapshot.progress);
    final last = previous is Map ? previous['version'] : null;
    final change = _saved != shape || _version == null || last != _version;
    if (!change && point == _position) return;
    final version = change
        ? (last is int && last > 0 && last < 0x7fffffffffffffff ? last + 1 : 1)
        : _version!;
    final payload = <String, Object>{
      if (change)
        key: {
          ...snapshot.toRecord(rememberSearch: rememberSearch),
          'version': version,
        },
      positionKey: {
        'version': version,
        'index': point.$1,
        'cid': point.$2,
        'progress': point.$3,
        'bvid': queue.entries[point.$1].bvid,
      },
    };
    _saved = shape;
    _position = point;
    _version = version;
    try {
      await write(payload);
    } catch (_) {
      // Retry a full save on the next tick, even if no new seek occurred.
      if (_version == version) _saved = null;
      rethrow;
    }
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
    this.source,
    this._next,
    this.reverse = false,
  }) {
    _append(initial);
  }

  final String title;
  final bool reverse;
  final TvPageLoader? load;
  final TvQueueSource? source;
  final _indices = <String, int>{};
  final _visited = <int>{};
  final entries = <TvQueueEntry>[];
  int? _next;
  int _revision = 0;
  Future<void>? _loading;
  bool get hasMore => load != null && _next != null;

  int indexOf(String bvid) => _indices[bvid] ?? -1;

  void _append(Iterable<TvQueueEntry> more) {
    for (final item in more) {
      if (item.bvid.isEmpty || _indices.containsKey(item.bvid)) continue;
      _indices[item.bvid] = entries.length;
      entries.add(item);
    }
  }

  Future<void> fetchMore() =>
      _loading ??= _fetchMore().whenComplete(() => _loading = null);

  Future<void> _fetchMore() async {
    if (!hasMore) return;
    final before = entries.length;
    for (var count = 0; hasMore && entries.length == before; count++) {
      if (count >= 4) throw const TvQueuePageLimit();
      final cursor = _next!;
      final page = await load!(cursor, reverse);
      // A failed page is retryable. A cursor returned a second time, even
      // after one or more successful pages, would otherwise loop forever.
      _visited.add(cursor);
      ++_revision;
      _append(page.entries);
      _next = _visited.contains(page.next) ? null : page.next;
    }
  }

  Future<TvPlaylist> flipped() async {
    if (_loading != null) await _loading;
    if (load == null || source != null && !hasMore) {
      return TvPlaylist(
        title,
        entries.reversed,
        source: source,
        reverse: !reverse,
      );
    }
    final first = await load!(null, !reverse);
    final queue = TvPlaylist(
      title,
      first.entries,
      load: load,
      source: source,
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
    if (target >= entries.length && hasMore) {
      await fetchMore();
    }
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

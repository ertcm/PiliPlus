import 'package:PiliPlus/models_new/pgc/pgc_index_condition/sort.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/episode.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/result.dart';

const _kinds = {1: '番剧', 4: '国创'};

/// Keep successful sources while retrying a failed calendar request. An empty
/// day (or an empty list of days) is a valid result.
class TvCalendar {
  TvCalendar._(this._sources, this._failed);
  final Map<int, List<TimelineResult>> _sources;
  final Set<int> _failed;
  bool get unavailable => _failed.length == _kinds.length;
  bool get stale => _failed.any(_sources.containsKey);
  late final days = _merge(_sources.values.expand((rows) => rows));
  late final missing = [
    for (final e in _kinds.entries)
      if (_failed.contains(e.key)) e.value,
  ].join('、');

  static Future<TvCalendar> load(
    Future<List<TimelineResult>?> Function(int type) request, {
    TvCalendar? previous,
    bool refresh = false,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    Future<List<TimelineResult>?> fetch(int type) async {
      final saved = previous?._sources[type];
      if (!refresh && saved != null && !previous!._failed.contains(type)) {
        return saved;
      }
      try {
        return await request(type).timeout(timeout);
      } catch (_) {
        return null;
      }
    }

    final parts = await Future.wait(_kinds.keys.map(fetch));
    return TvCalendar._(
      {
        // Refresh successful sources independently. A failed source retains
        // its last usable days until an explicit retry succeeds.
        for (final (i, type) in _kinds.keys.indexed)
          type: ?(parts[i] ?? previous?._sources[type]),
      },
      {
        for (final (i, type) in _kinds.keys.indexed)
          if (parts[i] == null) type,
      },
    );
  }

  static List<TvCalendarDay> _merge(Iterable<TimelineResult> days) {
    final merged = <String, TvCalendarDay>{};
    for (final row in days) {
      final date = row.date?.trim();
      if (date == null || date.isEmpty) continue;
      (merged[date] ??= TvCalendarDay._(date))._merge(row);
    }
    // The displayed date can wrap from December to January.
    final result = merged.values.toList();
    if (result.every((day) => day._timestamp != null)) {
      result.sort((a, b) => a._timestamp!.compareTo(b._timestamp!));
    }
    return result;
  }
}

class TvCalendarDay {
  TvCalendarDay._(this.date);
  final String date;
  int? _timestamp, _weekday;
  bool _today = false;
  final _items = <Object, Episode>{};
  bool get today => _today;
  String get label => [
    if (today) '今天',
    date,
    if (_weekday case final weekday?) '星期${"日一二三四五六"[weekday % 7]}',
  ].join('   ');

  void _merge(TimelineResult other) {
    if (other.isToday == 1) _today = true;
    if ((other.dateTs ?? 0) > 0) _timestamp ??= other.dateTs;
    if (other.dayOfWeek case final int day when day >= 0 && day <= 7) {
      _weekday ??= day;
    }
    for (final episode in other.episodes ?? const <Episode>[]) {
      final id = episode.episodeId ?? 0, season = episode.seasonId ?? 0;
      if (id <= 0 && season <= 0) continue;
      final title = episode.title?.trim() ?? '';
      final part = episode.pubIndex?.trim() ?? '';
      final time = episode.pubTime?.trim() ?? '';
      final Object key = id > 0 ? id : (season, part, time);
      final old = _items[key];
      // Copy into a TV projection. The upstream response may be cached.
      _items[key] = Episode(
        episodeId: id > 0 ? id : null,
        seasonId: season > 0 ? season : old?.seasonId,
        title: title.isNotEmpty ? title : old?.title,
        pubIndex: part.isNotEmpty ? part : old?.pubIndex,
        pubTime: time.isNotEmpty ? time : old?.pubTime,
        cover: episode.cover?.isNotEmpty == true ? episode.cover : old?.cover,
        follow: episode.follow == 1 || old?.follow == 1 ? 1 : 0,
      );
    }
  }

  late final _sorted = _items.values.toList()
    ..sort((a, b) {
      final clock = (a.pubTime ?? '99:99')
          .padLeft(5, '0')
          .compareTo((b.pubTime ?? '99:99').padLeft(5, '0'));
      return clock != 0 ? clock : (a.title ?? '').compareTo(b.title ?? '');
    });
  late final _following = _sorted.where((e) => e.follow == 1).toList();
  List<Episode> episodes(bool following) => following ? _following : _sorted;
}

({String order, String sort}) tvFilmOrder(PgcConditionOrder option) => (
  order: option.field?.trim().isNotEmpty == true ? option.field!.trim() : '3',
  sort: option.sort == '1' ? '1' : '0',
);

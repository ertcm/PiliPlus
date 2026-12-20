import 'dart:async';

import 'package:PiliPlus/models_new/pgc/pgc_index_condition/sort.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/episode.dart';
import 'package:PiliPlus/models_new/pgc/pgc_timeline/result.dart';
import 'package:PiliPlus/pages/tv/cinema_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a failed calendar source does not hide successful days, retry fetches only missing data', () async {
    final calls = <int>[];
    final initial = await TvCalendar.load((t) async {
      calls.add(t);
      if (t == 4) throw StateError('offline');
      return [TimelineResult(date: '01-01', dateTs: 2, isToday: 1)];
    });
    expect(calls, [1, 4]);
    expect(initial.missing, '国创');
    expect(initial.days.single.today, isTrue);
    final retried = await TvCalendar.load((t) async {
      calls.add(t);
      return [TimelineResult(date: '12-31', dateTs: 1)];
    }, previous: initial);
    expect(calls, [1, 4, 4]);
    expect(retried.missing, isEmpty);
    expect(retried.days.map((d) => d.date), ['12-31', '01-01']);
  });

  test('manual refresh retains stale days and retries only failed sources, including empty success', () async {
    final saved = await TvCalendar.load(
      (t) async => [TimelineResult(date: t == 1 ? '12-12' : '12-13')],
    );
    final calls = <int>[];
    final partial = await TvCalendar.load(
      (t) async {
        calls.add(t);
        return t == 1 ? [TimelineResult(date: '12-14')] : null;
      },
      previous: saved,
      refresh: true,
    );
    expect(calls, [1, 4]);
    expect(partial.unavailable, isFalse);
    expect(partial.stale, isTrue);
    expect(partial.days.map((d) => d.date), ['12-14', '12-13']);
    expect(partial.missing, '国创');
    final recovered = await TvCalendar.load((t) async {
      calls.add(t);
      return [];
    }, previous: partial);
    expect(calls, [1, 4, 4]);
    expect(recovered.missing, isEmpty);
    expect(recovered.days.single.date, '12-14');
    final lost = await TvCalendar.load(
      (t) async => null,
      previous: recovered,
      refresh: true,
    );
    expect(lost.unavailable, isTrue);
    expect(lost.days.single.date, '12-14');
    expect(lost.stale, isTrue);
  });

  test('null, slow and empty calendar responses remain distinct', () async {
    final stalled = Completer<List<TimelineResult>?>();
    final broken = await TvCalendar.load(
      (t) async => t == 4 ? null : stalled.future,
      timeout: Duration.zero,
    );
    expect(broken.days, isEmpty);
    expect(broken.missing, '番剧、国创');
    stalled.complete([TimelineResult(date: '01-01')]);
    final empty = await TvCalendar.load((t) async => [], previous: broken);
    expect(empty.days, isEmpty);
    expect(empty.missing, isEmpty);
  });

  test(
    'dates merge without duplicate episodes, losing follows or invalid jumps',
    () async {
      final original = Episode(
        episodeId: 7,
        title: 'Morning',
        seasonId: 8,
        pubTime: '9:30',
      );
      final calendar = await TvCalendar.load(
        (t) async => [
          TimelineResult(date: '', episodes: [original]),
          TimelineResult(
            date: '12-20',
            dayOfWeek: t == 4 ? 7 : null,
            isToday: t == 1 ? 1 : 0,
            episodes: t == 1
                ? [
                    original,
                    Episode(title: 'Unknown'),
                    Episode(episodeId: -1, seasonId: 0),
                  ]
                : [
                    Episode(episodeId: 7, follow: 1, cover: 'image'),
                    Episode(episodeId: 8, pubTime: '10:00'),
                    Episode(seasonId: 44, episodeId: 0),
                    Episode(seasonId: 44),
                  ],
          ),
        ],
      );
      final day = calendar.days.single;
      expect(day.label, '今天   12-20   星期日');
      expect(day.episodes(false).map((e) => e.episodeId), [7, 8, null]);
      final morning = day.episodes(true).single;
      expect(morning.cover, 'image');
      expect(morning.seasonId, 8);
      expect(morning.title, 'Morning');
      expect(morning.pubTime, '9:30');
      expect(original.follow, isNull);
      expect(original.cover, isNull);
    },
  );

  test('index order and sort direction are treated as a pair', () {
    expect(tvFilmOrder(PgcConditionOrder(field: '5', sort: '1')), (
      order: '5',
      sort: '1',
    ));
    expect(tvFilmOrder(PgcConditionOrder(field: '', sort: 'unexpected')), (
      order: '3',
      sort: '0',
    ));
  });
}

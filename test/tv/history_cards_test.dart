import 'package:PiliPlus/models_new/history/history.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('series records keep the episode name with empty author, plus progress and time', () {
    final item = TvItem.fromHistory(
      HistoryItemModel(
        history: History(
          business: 'pgc',
          epid: 9,
          cid: 77,
          bvid: 'BV1xx411c7mD',
        ),
        title: '节目',
        authorName: '',
        showTitle: '第 2 话',
        viewAt: 25,
        kid: 22,
        duration: 140,
        progress: 70,
      ),
    )!;
    expect(item.ep, 9);
    expect(item.by, '第 2 话');
    expect(item.historyKey, 'pgc_22');
    expect(item.queueEntry, isNull);
    expect(item.progress, 70000);
    expect(item.progressRatio, .5);
    expect(item.durationLabel, '01:10 / 02:20');
    expect(item.published, isNull);
    expect(item.viewedAt, 25);
  });

  test('multi-part history can resolve the recorded part without a CID and restarts completed videos', () {
    final item = TvItem.fromHistory(
      HistoryItemModel(
        history: History(oid: 2, business: 'archive', page: 4),
        title: '第 4 P',
        kid: 2,
        progress: -1,
        duration: 120,
        videos: 12,
      ),
    )!;
    expect(item.bvid, startsWith('BV'));
    expect(item.badge, 'P4 · 已看完');
    expect(item.partNumber, 4);
    expect(item.cid, isNull);
    expect(item.progress, 0);
    expect(item.progressRatio, 1);
    expect(item.durationLabel, '02:00');
  });

  test('course, article, live and broken records have distinct targets', () {
    final course = TvItem.fromHistory(
      HistoryItemModel(
        history: History(oid: 77, business: 'cheese'),
        uri: 'https://www.bilibili.com/cheese/play/ss22',
      ),
    );
    expect(course!.course, isTrue);
    expect(course.aid, 77);
    expect(course.queueEntry, isNull);
    final article = TvItem.fromHistory(
      HistoryItemModel(
        history: History(oid: 4, cid: 5, business: 'article-list'),
        kid: 4,
        covers: ['a'],
      ),
    );
    expect(article!.article, 5);
    expect(article.cover, 'a');
    final live = TvItem.fromHistory(
      HistoryItemModel(
        history: History(oid: 6, business: 'live'),
        kid: 7,
        liveStatus: 1,
        authorName: '直播间',
      ),
    );
    expect(live!.room, 6);
    expect(live.badge, '直播中');
    expect(live.title, '直播间');
    expect(TvItem.fromHistory(HistoryItemModel(history: History())), isNull);
    expect(
      TvItem.fromHistory(
        HistoryItemModel(history: History(business: 'live', oid: 0)),
      ),
      isNull,
    );
  });

  test('history dates do not masquerade as publish dates and work across a year boundary', () {
    final now = DateTime(2026, 1, 1, 7, 30);
    String? stamp(DateTime d) =>
        tvHistoryStamp(d.millisecondsSinceEpoch ~/ 1000, now: now);
    expect(stamp(now), '今天 07:30');
    expect(stamp(DateTime(2025, 12, 31, 23, 58)), '昨天 23:58');
    expect(stamp(DateTime(2025, 12, 29)), '2025-12-29');
    expect(tvHistoryStamp(-1), isNull);
    expect(tvHistoryStamp(9000000000000), isNull);
  });
}

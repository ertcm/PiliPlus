import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/catalog.dart' show tvRecommendationSource;
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/pages/tv/member_search.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

String get tvQueueKey => 'tv.queue.${Accounts.main.mid}';

Future<void> _start(
  BuildContext context,
  TvPlaylist list,
  TvQueueEntry v, {
  int? cid,
  int? progress,
}) async {
  final part = cid ?? v.cid ?? await SearchHttp.ab2c(bvid: v.bvid);
  if (!context.mounted || ModalRoute.isCurrentOf(context) != true) return;
  if (part == null || part <= 0) {
    SmartDialog.showToast('当前视频不可用');
    return;
  }
  await PageUtils.toVideoPage(
    bvid: v.bvid,
    cid: part,
    title: v.title,
    cover: v.cover,
    progress: progress,
    extraArguments: {'tvPlaylist': list},
  );
}

Future<void> tvPlayUploads(
  BuildContext context,
  int mid,
  String title,
  bool hot,
  String? word,
) => tvGuard(() async {
  final search = word == null ? null : TvMemberSearch(mid, word);
  var useApp = tvPref('tv.apiApp', tvRecommendationSource == RcmdSource.app);
  String? anchor;
  int? next;
  Future<TvQueuePage> load(int? cursor, bool reverse) async {
    final page = cursor ?? 1;
    if (search != null) {
      final data = await search.load(page, includeBadges: false);
      return (
        entries: [for (final hit in data.entries) hit.video],
        next: data.more ? page + 1 : null,
      );
    }
    if (useApp) {
      final result = await MemberHttp.spaceArchive(
        type: .video,
        mid: mid,
        aid: anchor,
        next: next,
        order: hot ? .click : .pubdate,
      );
      if (result.isSuccess) {
        final data = result.data;
        final last = data.item?.lastOrNull?.param;
        final more =
            data.hasNext != false && (last != anchor || next != data.next);
        anchor = last;
        next = data.next;
        return (
          entries: [
            for (final v in data.item ?? [])
              if (v.bvid != null)
                TvQueueEntry(
                  v.bvid!,
                  v.title ?? '',
                  cid: v.cid,
                  cover: v.cover,
                ),
          ],
          next: more ? page + 1 : null,
        );
      }
      if (page != 1) throw result;
      useApp = false;
    }
    final data = (await MemberHttp.searchArchive(
      mid: mid,
      pn: page,
      order: hot ? .click : .pubdate,
    )).data;
    return (
      entries: [
        for (final v in data.list?.vlist ?? [])
          if (v.bvid != null)
            TvQueueEntry(
              v.bvid!,
              v.title ?? '',
              cid: (v.cid ?? 0) > 0 ? v.cid : null,
              cover: v.cover,
            ),
      ],
      next: page * 30 < (data.page?.count ?? 0) ? page + 1 : null,
    );
  }

  final page = await load(1, false);
  if (!context.mounted) return;
  if (page.entries.isEmpty) {
    SmartDialog.showToast('没有可播放的投稿');
    return;
  }
  final queue = TvPlaylist(title, page.entries, load: load, next: page.next);
  await _start(context, queue, queue.entries.first);
});

Future<void> tvResumeQueue(BuildContext context) => tvGuard(() async {
  final key = tvQueueKey;
  final stored = TvQueueSnapshot.restore(GStorage.setting.get(key));
  if (stored == null) {
    SmartDialog.showToast('暂无播放队列');
    return;
  }
  final list = stored.queue;
  final choice = await chooseTv(context, list.title, [
    '继续播放    ${list.entries[stored.index].title}',
    '清除本机队列',
    for (final v in list.entries) v.title,
  ]);
  if (!context.mounted || choice == null || key != tvQueueKey) return;
  if (choice == 1) {
    if (await tvConfirm(context, '清除播放队列', '仅删除本机保存的播放队列。')) {
      await GStorage.setting.delete(key);
    }
    return;
  }
  await _start(
    context,
    list,
    list.entries[choice == 0 ? stored.index : choice - 2],
    cid: choice == 0 ? stored.cid : null,
    progress: choice == 0 ? stored.progress : null,
  );
});

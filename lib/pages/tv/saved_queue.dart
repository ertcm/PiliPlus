import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/catalog.dart' show tvRecommendationSource;
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/pages/tv/member_search.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/queue_source.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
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
  final owner = Accounts.main;
  if (IdUtils.videoId(v.bvid) == null) {
    SmartDialog.showToast('视频编号无效，请重新加载播放列表');
    return;
  }
  final part = cid ?? v.cid ?? await SearchHttp.ab2c(bvid: v.bvid);
  if (!context.mounted ||
      !identical(owner, Accounts.main) ||
      ModalRoute.isCurrentOf(context) != true) {
    return;
  }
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
  final owner = Accounts.main;
  late final TvQueueSource source;
  late final List<TvQueueEntry> entries;
  int? next;
  if (word != null) {
    final search = TvMemberSearch(mid, word);
    final data = await search.load(1, includeBadges: false);
    entries = [for (final hit in data.entries) hit.video];
    source = TvQueueSource(
      TvQueueKind.search,
      mid,
      word: word,
      web: search.web,
      pages: search.pageCount.clamp(1, 1000000),
    );
    next = data.more ? 2 : null;
  } else {
    source = TvQueueSource(TvQueueKind.uploads, mid, hot: hot);
    final first = await _firstUploads(mid, hot);
    entries = first.entries;
    next = first.next;
  }
  if (!context.mounted || !identical(owner, Accounts.main)) return;
  final queue = TvPlaylist(
    title,
    entries,
    source: source,
    load: tvQueueLoader(source),
    next: next,
  );
  if (queue.entries.isEmpty && queue.hasMore) await queue.fetchMore();
  if (!context.mounted || !identical(owner, Accounts.main)) return;
  if (queue.entries.isEmpty) {
    SmartDialog.showToast('没有可播放的投稿');
    return;
  }
  await _start(context, queue, queue.entries.first);
});

Future<TvQueuePage> _firstUploads(int mid, bool hot) => TvUploadSource().load(
  page: 1,
  preferApp: tvPref('tv.apiApp', tvRecommendationSource == RcmdSource.app),
  app: () async {
    final data = (await MemberHttp.spaceArchive(
      type: .video,
      handlesReadError: true,
      mid: mid,
      order: hot ? .click : .pubdate,
    )).data;
    final entries = <TvQueueEntry>[];
    for (final v in data.item ?? []) {
      final aid = int.tryParse(v.param ?? '');
      final bv = IdUtils.videoId(v.bvid, aid: aid);
      if (bv == null) continue;
      entries.add(
        TvQueueEntry(
          bv,
          v.title ?? '',
          cid: (v.cid ?? 0) > 0 ? v.cid : null,
          cover: v.cover,
        ),
      );
    }
    return (
      entries: entries,
      next: entries.isEmpty || data.hasNext == false
          ? null
          : IdUtils.bv2av(entries.last.bvid),
    );
  },
  web: () async {
    final data = (await MemberHttp.searchArchive(
      mid: mid,
      handlesReadError: true,
      pn: 1,
      order: hot ? .click : .pubdate,
    )).data;
    final entries = [
      for (final v in data.list?.vlist ?? [])
        if (IdUtils.videoId(v.bvid) case final valid?)
          TvQueueEntry(
            valid,
            v.title ?? '',
            cid: (v.cid ?? 0) > 0 ? v.cid : null,
            cover: v.cover,
          ),
    ];
    return (
      entries: entries,
      next: entries.isNotEmpty && (data.page?.count ?? 0) > 30
          ? IdUtils.bv2av(entries.last.bvid)
          : null,
    );
  },
);

Future<void> tvResumeQueue(BuildContext context) => tvGuard(() async {
  final key = tvQueueKey;
  final owner = Accounts.main;
  bool sameAccount() =>
      context.mounted && identical(owner, Accounts.main) && key == tvQueueKey;
  final storage = TvQueueCheckpoints(key);
  final stored = TvQueueSnapshot.restore(
    GStorage.setting.get(key),
    position: GStorage.setting.get(storage.positionKey),
    resolve: (source) {
      if (source.kind == TvQueueKind.search && !Pref.recordSearchHistory) {
        return null;
      }
      return tvQueueLoader(source);
    },
  );
  if (stored == null) {
    SmartDialog.showToast('暂无播放队列');
    return;
  }
  final list = stored.queue;
  int focus = 0;
  while (true) {
    if (!context.mounted || !sameAccount()) return;
    final count = list.entries.length;
    final choice = await chooseTvIndexed(
      context,
      list.title,
      count + 2 + (list.hasMore ? 1 : 0),
      (i) => switch (i) {
        0 => '继续播放    ${list.entries[stored.index].title}',
        1 => '清除本机队列',
        _ when i >= count + 2 => '加载更多',
        _ => list.entries[i - 2].title,
      },
      initial: focus,
    );
    if (!context.mounted || !sameAccount() || choice == null) return;
    if (choice == 1) {
      if (await tvConfirm(context, '清除播放队列', '仅删除本机保存的播放队列。') &&
          sameAccount()) {
        await GStorage.setting.deleteAll([key, storage.positionKey]);
        SmartDialog.showToast('已清除播放队列');
      }
      return;
    }
    if (choice >= count + 2) {
      focus = choice;
      try {
        await list.fetchMore();
        if (!sameAccount()) return;
        if (!TvPrivacy.active) {
          try {
            await storage.save(
              stored,
              rememberSearch: Pref.recordSearchHistory,
              previous: GStorage.setting.get(key),
              write: GStorage.setting.putAll,
            );
          } catch (_) {
            if (sameAccount()) SmartDialog.showToast('已加载，暂时无法保存进度');
          }
        }
      } on TvQueuePageLimit {
        if (sameAccount()) SmartDialog.showToast('未找到可播放的视频，可继续加载');
      } catch (_) {
        if (sameAccount()) SmartDialog.showToast('加载失败，按确认重试');
      }
      if (!sameAccount()) return;
      focus = focus.clamp(0, list.entries.length + (list.hasMore ? 2 : 1));
      continue;
    }
    await _start(
      context,
      list,
      list.entries[choice == 0 ? stored.index : choice - 2],
      cid: choice == 0 ? stored.cid : null,
      progress: choice == 0 ? stored.progress : null,
    );
    return;
  }
});

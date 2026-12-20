import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/pages/tv/member_search.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';

/// Keep both ends of a queue independent. The cursor is supplied by the
/// caller, so a failed reverse never moves the current queue's next page.
TvPageLoader? tvQueueLoader(TvQueueSource source) {
  final account = Accounts.main;
  if (source.kind == TvQueueKind.later &&
      (!account.isLogin || account.mid != source.id)) {
    return null;
  }
  if (source.kind == TvQueueKind.favorites && !account.isLogin) return null;

  void checkOwner() {
    if (!identical(account, Accounts.main)) throw StateError('账号已切换');
  }

  if (source.kind == TvQueueKind.search) {
    return (cursor, reverse) async {
      checkOwner();
      final page = cursor ?? (reverse ? source.pages! : 1);
      final search = TvMemberSearch(
        source.id,
        source.word!,
        fixedWeb: source.web,
      );
      final data = await search.load(page, includeBadges: false);
      checkOwner();
      final videos = data.entries.map((hit) => hit.video).toList();
      return (
        entries: reverse ? videos.reversed.toList() : videos,
        next: reverse
            ? (page > 1 ? page - 1 : null)
            : data.more
            ? page + 1
            : null,
      );
    };
  }

  final type = switch (source.kind) {
    TvQueueKind.uploads => SourceType.archive,
    TvQueueKind.favorites => SourceType.fav,
    TvQueueKind.collection => SourceType.playlist,
    TvQueueKind.later => SourceType.watchLater,
    TvQueueKind.search => throw StateError('不支持的来源'),
  };
  return (cursor, reverse) async {
    checkOwner();
    const size = 20;
    // A mixed collection can end a page on an episode (otype 24) even
    // though TV only queues UGC works. Keep that distinction in the cursor.
    final data = (await UserHttp.getMediaList(
      type: type.mediaType!,
      bizId: source.id,
      ps: size,
      oid: cursor?.abs(),
      otype: cursor == null
          ? null
          : cursor < 0
          ? 24
          : 2,
      desc: type == SourceType.watchLater ? reverse : !reverse,
      sortField: source.hot ? 2 : 1,
    )).data;
    checkOwner();
    final batch = data.mediaList;
    final last = batch.lastOrNull;
    final aid = last?.aid ?? 0;
    final more = (data.hasMore ?? batch.length >= size) && aid > 0;
    return (
      entries: [
        for (final item in batch)
          if (item.type != 24 && (item.cid ?? 0) > 0)
            if (IdUtils.videoId(item.bvid, aid: item.aid) case final valid?)
              TvQueueEntry(
                valid,
                item.title ?? '',
                cid: item.cid,
                cover: item.cover,
              ),
      ],
      next: more ? (last?.type == 24 ? -aid : aid) : null,
    );
  };
}

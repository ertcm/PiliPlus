import 'dart:async';

import 'package:PiliPlus/pages/tv/play_info.dart';

import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_relation/data.dart';
import 'package:PiliPlus/pages/tv/later.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/detail_view.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/video_actions.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Use a page route so that a player underneath can retain its decoding
/// position, including when a related video temporarily owns the player.
Future<bool?> openTvVideoDetails(
  BuildContext context,
  TvItem item, {
  bool fromPlayer = false,
  bool cardActions = false,
}) {
  if (IdUtils.videoId(item.bvid) == null) {
    SmartDialog.showToast('无效的视频编号');
    return Future.value(false);
  }
  return Navigator.of(context).push<bool>(
    PageRouteBuilder(
      settings: const RouteSettings(name: '/tv/video-details'),
      transitionDuration: const Duration(milliseconds: 150),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (_, _, _) => _VideoDetails(item, fromPlayer, cardActions),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _VideoDetails extends StatefulWidget {
  const _VideoDetails(this.item, this.fromPlayer, this.cardActions);
  final TvItem item;
  final bool fromPlayer, cardActions;
  @override
  State<_VideoDetails> createState() => _VideoDetailsState();
}

class _VideoDetailsState extends State<_VideoDetails> {
  TvItem get item => widget.item;
  late final String bvid = IdUtils.videoId(item.bvid)!;
  VideoDetailData? data;
  VideoRelation? relation;
  List<TvItem> related = [], parts = [], episodes = [];
  List<String> tags = [];
  bool loading = true, failed = false, busy = false;
  int session = 0, relationRequest = 0;
  late final watch = TvDetailProgress(bvid);
  int? get initialCid {
    if ((item.cid ?? 0) > 0) return item.cid;
    if (item.partNumber case final part? when part > 0) {
      return data?.pages?.elementAtOrNull(part - 1)?.cid ?? data?.cid;
    }
    return data?.cid;
  }

  int? get cid => widget.fromPlayer ? initialCid : watch.current ?? initialCid;
  int? _position(int? part) {
    final local = watch.position(part);
    if (local != null) return tvPref('tv.resume', true) ? local : 0;
    return part == initialCid ? item.autoProgress : null;
  }

  int get aid => (data?.aid ?? 0) > 0 ? data!.aid! : IdUtils.bv2av(bvid);
  int? get mid => data?.owner?.mid ?? item.mid;
  String get title => data?.title ?? item.title;
  String get desc => [
    if (data?.argueInfo?.argueMsg case final String msg when msg.isNotEmpty)
      msg,
    if (data?.desc case final String description
        when description.trim().isNotEmpty)
      description.trim()
    else if (data == null)
      loading ? '正在加载简介…' : '简介加载失败，仍可播放。按确认键重试'
    else
      '暂无简介',
  ].join('\n\n');
  bool get active => mounted && ModalRoute.of(context)?.isCurrent == true;

  String _duration(int? seconds) =>
      (seconds ?? 0) > 0 ? DurationUtils.formatDuration(seconds!) : '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++session;
    if (!loading || failed) {
      setState(() {
        loading = true;
        failed = false;
      });
    }
    bool valid() => mounted && request == session;
    Future<void> fetch(
      Future<VoidCallback> Function() read, {
      bool optional = false,
    }) async {
      try {
        final apply = await read();
        if (valid()) setState(apply);
      } catch (_) {
        if (valid() && !optional) setState(() => failed = true);
      }
    }

    unawaited(_relation());
    await Future.wait([
      fetch(() async {
        final info = (await VideoHttp.videoIntro(bvid: bvid)).data;
        final pages = [
          for (final (i, part) in (info.pages ?? []).indexed)
            if ((part.cid ?? 0) > 0)
              TvItem(
                part.part ?? '分 P ${i + 1}',
                cid: part.cid,
                bvid: bvid,
                cover: info.pic ?? item.cover,
                duration: part.duration,
              ),
        ];
        final queue = [
          for (final section in info.ugcSeason?.sections ?? [])
            for (final ep in section.episodes ?? [])
              if (ep.bvid?.startsWith('BV') == true)
                TvItem(
                  ep.title ?? ep.arc?.title ?? ep.bvid!,
                  bvid: ep.bvid,
                  cover: ep.cover,
                  cid: ep.cid ?? ep.page?.cid,
                  duration: ep.arc?.duration,
                ),
        ];
        return () {
          data = info;
          if (!widget.fromPlayer && info.redirectUrl?.isNotEmpty != true) {
            unawaited(TvPlayInfo.warm(bvid, cid));
          }
          parts = pages.length > 1 ? pages : [];
          episodes = queue;
        };
      }),
      fetch(() async {
        final videos = (await VideoHttp.relatedVideoList(bvid: bvid)).data;
        final seen = {bvid};
        final items = <TvItem>[
          for (final entry in videos ?? [])
            if (entry.bvid.startsWith('BV') && seen.add(entry.bvid))
              TvItem.video(entry),
        ];
        return () => related = items;
      }),
      fetch(() async {
        final result = (await UserHttp.videoTags(bvid: bvid, cid: cid)).data;
        final labels = <String>{
          for (final tag in result ?? [])
            if (tag.tagName?.trim().isNotEmpty == true) tag.tagName!.trim(),
        };
        return () => tags = labels.toList();
      }, optional: true),
    ]);
    if (valid()) setState(() => loading = false);
  }

  Future<void> _relation() async {
    final request = ++relationRequest;
    final session = Accounts.mainSession;
    VideoRelation? next;
    if (Accounts.main.isLogin) {
      try {
        next = (await VideoHttp.videoRelation(bvid: bvid)).dataOrNull;
      } catch (_) {
        // Never assume an unknown like, coin or follow status is false.
      }
    }
    if (mounted &&
        request == relationRequest &&
        session == Accounts.mainSession) {
      setState(() => relation = next);
    }
  }

  Future<void> _play(TvItem target) async {
    final sameVideo = target.bvid == bvid;
    final part = identical(target, item) ? cid : target.cid;
    final same = sameVideo && (part == null || part == cid);
    if (same && widget.fromPlayer) {
      Navigator.pop(context);
      return;
    }
    final redirect =
        target.redirect ?? (target.bvid == bvid ? data?.redirectUrl : null);
    if (redirect != null &&
        PageUtils.viewPgcFromUri(redirect, progress: target.progress)) {
      return;
    }
    await playTvVideo(
      context,
      target.bvid!,
      cid: same ? cid : part,
      pageNumber: identical(target, item) ? item.partNumber : null,
      title: target.bvid == bvid ? title : target.title,
      cover: same ? data?.pic ?? item.cover : target.cover,
      progress: sameVideo ? _position(same ? cid : part) : target.progress,
      detailProgress: sameVideo && !widget.fromPlayer ? watch : null,
    );
    if (active) {
      setState(() {});
      unawaited(_relation());
    }
  }

  Future<void> _read() async {
    if (data == null && !loading) return _load();
    await showDialog<int>(
      context: context,
      builder: (_) => TvCommentReader(
        title: title,
        note: _metadata,
        content: desc,
        actions: const ['返回'],
      ),
    );
  }

  Future<void> _more() async {
    final actions = <String, Future<void> Function()>{
      '简介': _read,
      if (parts.isNotEmpty) '分 P': () => _pick('分 P', parts, partIndex),
      if (episodes.isNotEmpty) '合集': () => _pick('合集', episodes, episodeIndex),
      if ((mid ?? 0) > 0) '查看主页': () => openTvMember(context, mid!),
      if (widget.cardActions) '卡片操作': () async => Navigator.pop(context, true),
      '举报视频': () => tvReportVideo(context, aid),
      if (!loading) '重新加载': _load,
    };
    final index = await chooseTv(context, title, actions.keys.toList());
    if (active && index != null) await actions.values.elementAt(index)();
  }

  Future<void> _pick(String name, List<TvItem> entries, int initial) async {
    final index = await chooseTv(context, name, [
      for (final (i, v) in entries.indexed) '${i + 1}   ${v.title}',
    ], initial: initial < 0 ? 0 : initial);
    if (active && index != null) await _play(entries[index]);
  }

  Future<void> _interact(TvDetailOp op) async {
    if (!Accounts.main.isLogin) {
      SmartDialog.showToast('请在「我的」登录后操作');
      return;
    }
    final user = Accounts.main.mid, session = Accounts.mainSession;
    bool valid() =>
        active && Accounts.main.isLogin && session == Accounts.mainSession;
    if (op == .favorite) {
      await tvChooseVideoFolders(
        context,
        target: (aid, 2),
        load: () => FavHttp.videoInFolder(mid: user, rid: aid, type: 2),
        current: () => mounted,
        onSaved: (_) => unawaited(_relation()),
      );
      return;
    }
    if (op == .follow) {
      await tvManageRelation(context, mid!);
      if (active) unawaited(_relation());
      return;
    }
    if (op == .later) {
      final remove = TvLater.current[aid] == true;
      if (await tvChangeLater(
            context,
            aid: aid,
            title: title,
            remove: remove,
            confirm: true,
            current: () => active,
          ) &&
          mounted) {
        setState(() {});
      }
      return;
    }
    await _relation();
    if (!mounted || !valid()) return;
    final current = relation;
    if (current == null ||
        current.like == null ||
        (op == .coin && (current.coin == null || data == null))) {
      SmartDialog.showToast('无法确认互动状态，请稍后重试');
      return;
    }
    if (op == .like) {
      final liked = current.like!;
      final success = await tvWrite(
        context,
        liked ? '取消点赞' : '点赞',
        title,
        () => VideoHttp.likeVideo(bvid: bvid, type: !liked),
        owner: user,
        current: valid,
      );
      if (success && mounted) {
        final stats = data?.stat;
        if (stats != null && (!liked || stats.like > 0)) {
          stats.like += liked ? -1 : 1;
        }
        unawaited(_relation());
      }
      return;
    }
    final remaining = (data!.copyright == 2 ? 1 : 2) - current.coin!;
    if (remaining <= 0) {
      SmartDialog.showToast('该视频已投满');
      return;
    }
    final count = await chooseTv(context, '选择投币数量', [
      '取消',
      '投 1 枚硬币',
      if (remaining >= 2) '投 2 枚硬币',
    ]);
    if (!mounted || !valid() || count == null || count <= 0) {
      return;
    }
    final confirm = await chooseTv(context, '将消耗 $count 枚硬币，投币后无法撤回', [
      '取消',
      '确认投币',
      if (!current.like!) '投币并点赞',
    ]);
    if (!mounted || !valid() || confirm == null || confirm == 0) {
      return;
    }
    final success = await tvResult(
      () => VideoHttp.coinVideo(
        bvid: bvid,
        multiply: count,
        selectLike: confirm == 2 ? 1 : 0,
      ),
      done: '投币成功',
      current: valid,
    );
    if (success && mounted) {
      final s = data?.stat;
      if (s != null) {
        s.coin += count;
        if (confirm == 2) s.like++;
      }
      unawaited(_relation());
    }
  }

  Future<void> _activate(TvDetailOp op, int position) async {
    if (busy || !active) return;
    busy = true;
    try {
      await tvGuard(() async {
        switch (op) {
          case TvDetailOp.play:
            await _play(item);
          case TvDetailOp.author:
            await openTvMember(context, mid!);
            if (active) unawaited(_relation());
          case TvDetailOp.follow ||
              TvDetailOp.like ||
              TvDetailOp.coin ||
              TvDetailOp.favorite ||
              TvDetailOp.later:
            await _interact(op);
          case TvDetailOp.comments:
            final discussion = TvDiscussion(oid: aid, type: 1, upMid: mid);
            await showDialog<void>(
              context: context,
              builder: (_) => TvComments(discussion: discussion),
            );
          case TvDetailOp.intro:
            await _read();
          case TvDetailOp.more:
            await _more();
          case TvDetailOp.tag:
            await openTvTag(context, tags[position]);
          case TvDetailOp.part:
            await _play(parts[position]);
          case TvDetailOp.season:
            await _play(episodes[position]);
          case TvDetailOp.related:
            final next = related[position];
            if (next.queueEntry == null) {
              await _play(next);
            } else {
              await openTvVideoDetails(context, next);
            }
          case TvDetailOp.playRelated:
            await _play(related[position]);
          case TvDetailOp.retry:
            unawaited(_load());
        }
      });
    } finally {
      busy = false;
    }
  }

  int get partIndex => parts.indexWhere((v) => v.cid == cid);
  int get episodeIndex => episodes.indexWhere((v) => v.bvid == bvid);

  String get _metadata {
    final s = data?.stat;
    final views = s?.view == null ? item.views : NumUtils.numFormat(s?.view);
    return [
      if (views != null) '$views 播放',
      if (s?.danmaku != null) '${NumUtils.numFormat(s?.danmaku)} 弹幕',
      if (data?.pubdate case final int stamp when stamp > 0)
        DateTime.fromMillisecondsSinceEpoch(stamp * 1000)
            .toString()
            .substring(0, 10),
      bvid,
    ].join('    ·    ');
  }

  @override
  Widget build(BuildContext context) {
    final author = data?.owner;
    final stats = data?.stat;
    final index = partIndex;
    final progress = _position(cid);
    final showPart =
        index >= 0 &&
        (index > 0 || watch.current != null || (progress ?? 0) > 0);
    final duration = showPart
        ? parts[index].duration ?? data?.duration ?? item.duration
        : data?.duration ?? item.duration;
    final watched =
        (progress ?? 0) > 0 &&
        (duration == null || progress! < duration * 1000);
    final queueTitle = data?.ugcSeason?.title;
    TvDetailButton button(
      TvDetailOp id,
      String text,
      IconData icon, {
      num? count,
      bool active = false,
    }) => (
      op: id,
      icon: icon,
      active: active,
      title: count == null ? text : '$text ${NumUtils.numFormat(count)}',
    );
    List<TvDetailChoice> choices(List<TvItem> list, String prefix) => [
      for (final (i, choice) in list.indexed)
        (
          title: choice.title,
          note: [
            '$prefix${i + 1}',
            if ((choice.duration ?? 0) > 0) _duration(choice.duration),
          ].join('  ·  '),
        ),
    ];
    return TvDetailView(
      title: title,
      metadata: _metadata,
      description: desc,
      cover: data?.pic ?? item.cover,
      badge: data?.isUpowerExclusive == true ? '充电专属' : item.badge,
      author: author?.name ?? item.by,
      avatar: author?.face,
      canOpenAuthor: (mid ?? 0) > 0,
      canFollow: (mid ?? 0) > 0 && mid != Accounts.main.mid,
      followed: Accounts.main.isLogin ? relation?.attention : false,
      duration: showPart && (duration ?? 0) > 0
          ? 'P${index + 1}  ·  ${_duration(duration)}'
          : _duration(duration),
      progress: watched && (duration ?? 0) > 0
          ? progress! / (duration! * 1000)
          : 0,
      buttons: [
        button(
          .play,
          widget.fromPlayer
              ? '返回播放'
              : watched
              ? index >= 0
                    ? '继续播放 P${index + 1}'
                    : '继续播放'
              : showPart
              ? '播放 P${index + 1}'
              : '立即播放',
          Icons.play_arrow_rounded,
        ),
        button(
          .comments,
          '评论',
          Icons.chat_bubble_outline_rounded,
          count: stats?.reply,
        ),
        button(
          .like,
          '点赞',
          Icons.thumb_up_outlined,
          count: stats?.like,
          active: relation?.like == true,
        ),
        button(
          .coin,
          '投币',
          Icons.monetization_on_outlined,
          count: stats?.coin,
          active: (relation?.coin ?? 0) > 0,
        ),
        button(
          .favorite,
          '收藏',
          Icons.star_border_rounded,
          count: stats?.favorite,
          active: relation?.favorite == true,
        ),
        button(
          .later,
          TvLater.current[aid] == true ? '移出稍后再看' : '稍后再看',
          Icons.watch_later_outlined,
          active: TvLater.current[aid] == true,
        ),
        button(.more, '更多', Icons.more_horiz_rounded),
      ],
      tags: tags,
      parts: choices(parts, 'P'),
      part: partIndex,
      seasonName: queueTitle?.isNotEmpty == true ? '合集  ·  $queueTitle' : '合集',
      episodes: choices(episodes, ''),
      episode: episodeIndex,
      related: [
        for (final video in related)
          (
            title: video.title,
            cover: video.cover,
            note: [
              ?video.by,
              ?tvPublishedDate(video.published),
              if (video.views != null) '${video.views} 播放',
            ].join('  ·  '),
            duration: _duration(video.duration),
            badge: video.badge,
          ),
      ],
      loading: loading,
      error: failed,
      activate: _activate,
    );
  }
}

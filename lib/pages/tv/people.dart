import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/catalog.dart'
    show TvItem, tvRecommendationSource;
import 'package:PiliPlus/pages/tv/video_details.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/http/black.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/pages/tv/live_photo.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/member_search.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/pages/tv/saved_queue.dart';
import 'package:PiliPlus/pages/tv/article.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/http/fan.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models_new/member_card_info/data.dart';
import 'package:PiliPlus/models_new/space/space_season_series/item.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/dynamic_actions.dart';
import 'package:PiliPlus/pages/tv/dynamic_content.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

part 'member_home.dart';

enum TvPeople {
  follow('我的关注'),
  fans('我的粉丝'),
  blocked('黑名单管理');

  const TvPeople(this.label);
  final String label;
}

Future<void> playTvVideo(
  BuildContext context,
  String bvid, {
  int? cid,
  int? pageNumber,
  String? title,
  String? cover,
  int? progress,
  TvDetailProgress? detailProgress,
}) async {
  final valid = IdUtils.videoId(bvid);
  if (valid == null) {
    SmartDialog.showToast('无效的视频编号');
    return;
  }
  bvid = valid;
  final part = (cid ?? 0) > 0
      ? cid
      : await SearchHttp.ab2c(bvid: bvid, part: pageNumber);
  if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
  if (part == null || part <= 0) {
    SmartDialog.showToast('未找到可以播放的分集');
    return;
  }
  await PageUtils.toVideoPage(
    bvid: bvid,
    cid: part,
    title: title,
    cover: cover,
    progress: progress,
    extraArguments: detailProgress == null
        ? null
        : {TvDetailProgress.argument: detailProgress},
  );
}

ShelfEntry _video(
  String title,
  String bvid,
  String? cover, {
  int? cid,
  String? summary,
  String? badge,
  int? published,
  int? duration,
  String? desc,
}) => tvVideoShelfEntry(
  TvItem(
    title,
    bvid: bvid,
    cover: cover,
    cid: cid,
    duration: duration,
    badge: badge,
    published: published,
  ),
  info: summary,
  body: desc,
);

ShelfEntry tvVideoShelfEntry(TvItem item, {String? info, String? body}) {
  final canOpenDetails = item.queueEntry != null;
  final detailsFirst = canOpenDetails && tvPref('tv.detail', false);
  Future<void> play(BuildContext ctx) => playTvVideo(
    ctx,
    item.bvid!,
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    progress: item.progress,
  );
  Future<void> details(BuildContext ctx) async {
    await openTvVideoDetails(ctx, item);
  }

  return ShelfEntry(
    item.title,
    id: item.identity,
    info: [
      ?item.badge,
      if ((item.duration ?? 0) > 0)
        DurationUtils.formatDuration(item.duration!),
      ?(info ?? item.by),
      ?tvPublishedDate(item.published),
    ].join('    ·    '),
    image: item.cover,
    body: body == null || body.trim() == '-' ? '' : body,
    verb: detailsFirst ? '查看详情' : '播放',
    open: detailsFirst ? details : play,
    actions: {
      if (detailsFirst) '播放': play else if (canOpenDetails) '查看详情': details,
    },
  );
}

Future<void> tvManageRelation(
  BuildContext context,
  int mid, {
  bool unblock = false,
  ValueChanged<int>? onChanged,
}) async {
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请在「我的」登录后操作');
    return;
  }
  final session = Accounts.mainSession;
  if (mid <= 0 || Accounts.main.mid == mid) {
    SmartDialog.showToast('无法对该账号执行操作');
    return;
  }
  int? attr = 128;
  if (!unblock) {
    final status = await UserHttp.userRelation(mid);
    if (!context.mounted ||
        session != Accounts.mainSession ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    if (!status.isSuccess) {
      await status.toast();
      return;
    }
    attr = status.data.attribute;
  }
  if (!context.mounted ||
      session != Accounts.mainSession ||
      ModalRoute.isCurrentOf(context) == false) {
    return;
  }
  if (!const {0, 1, 2, 6, 128, -10}.contains(attr)) {
    SmartDialog.showToast('暂时无法确认关注状态，请刷新后重试');
    return;
  }
  final (label, act) = switch (attr) {
    128 => ('移除黑名单', 6),
    0 => ('关注', 1),
    _ => ('取消关注', 2),
  };
  if (await chooseTv(context, '$label · UID $mid', ['取消', '确认$label']) != 1 ||
      !context.mounted ||
      session != Accounts.mainSession ||
      ModalRoute.isCurrentOf(context) == false) {
    return;
  }
  final result = await VideoHttp.relationMod(mid: mid, act: act, reSrc: 11);
  if (result.isSuccess) {
    if (session == Accounts.mainSession) onChanged?.call(act);
    SmartDialog.showToast('$label成功');
  } else {
    await result.toast();
  }
}

Future<void> openTvMember(
  BuildContext context,
  int mid, {
  bool hot = false,
  String? word,
  ValueChanged<int>? onRelation,
}) {
  if (word == null) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _MemberHome(mid, hot, onRelation),
      ),
    );
  }
  return openShelf(context, _uploads(mid, hot, word, onRelation));
}

TvShelf _uploads(
  int mid,
  bool hot,
  String? word,
  ValueChanged<int>? onRelation, {
  TvShelfController? controller,
  String? Function()? author,
  Map<String, ShelfAction> common = const {},
}) {
  String? anchor;
  int? next;
  String? name, subtitle;
  final uploads = TvUploadSource();
  final search = word == null ? null : TvMemberSearch(mid, word);
  String sort() => word != null
      ? '搜索 · $word'
      : hot
      ? '最多播放'
      : '最新发布';
  return TvShelf(
    controller: controller,
    title: 'UP主页   /   ${sort()}',
    icon: Icons.account_circle_outlined,
    empty: '没有可查看的投稿',
    tools: {
      '播放全部': (ctx) => tvPlayUploads(
        ctx,
        mid,
        '${author?.call() ?? name ?? "UID $mid"} · ${word == null ? sort() : "空间搜索"}',
        hot,
        word,
      ),
      '搜索 TA 的视频': (ctx) async {
        final query = await tvInput(ctx, '搜索空间投稿', maxLength: 60);
        if (query != null && query.trim().isNotEmpty && ctx.mounted) {
          await openTvMember(
            ctx,
            mid,
            word: query.trim(),
            onRelation: onRelation,
          );
        }
      },
      if (controller != null)
        '投稿排序': (ctx) async {
          final choice = await chooseTv(ctx, '投稿排序', [
            '最新发布',
            '最多播放',
          ], initial: hot ? 1 : 0);
          if (!ctx.mounted || choice == null || hot == (choice == 1)) return;
          hot = choice == 1;
          await controller.refresh(first: true);
        },
      ...common,
      if (word != null) ...{
        '图文': (ctx) => openShelf(ctx, _opus(mid, () => name)),
        '查看动态': (ctx) => _memberDynamics(ctx, mid),
        '搜索 TA 的动态': (ctx) => _searchDynamics(ctx, mid),
        if (mid != Accounts.main.mid) '举报用户': (ctx) => tvReportMember(ctx, mid),
        if (mid != Accounts.main.mid)
          '关注管理': (ctx) => tvManageRelation(ctx, mid, onChanged: onRelation),
      },
    },
    load: (page) async {
      if (page == 1) {
        anchor = null;
        next = null;
        if (controller == null) {
          try {
            final info = (await MemberHttp.memberCardInfo(mid: mid)).data;
            name = info.card?.name;
            subtitle = [
              'UID $mid',
              if (info.archiveCount != null) '投稿 ${info.archiveCount}',
              if (info.follower != null) '粉丝 ${info.follower}',
              '菜单键  搜索与动态',
            ].join('      ');
          } catch (_) {}
        }
      }
      name = author?.call() ?? name;
      final heading = '${name ?? 'UID $mid'}   /   ${sort()}';
      if (search != null) {
        final data = await search.load(page);
        return ShelfBatch(
          [
            for (final hit in data.entries)
              _video(
                hit.video.title,
                hit.video.bvid,
                hit.video.cover,
                cid: hit.video.cid,
                duration: hit.duration,
                desc: hit.description,
                summary: hit.author,
                published: hit.published,
                badge: hit.badge,
              ),
          ],
          more: data.more,
          heading: heading,
          summary: subtitle,
        );
      }
      return uploads.load(
        page: page,
        preferApp: tvPref(
          'tv.apiApp',
          tvRecommendationSource == RcmdSource.app,
        ),
        app: () async {
          final data = (await MemberHttp.spaceArchive(
            type: .video,
            handlesReadError: true,
            mid: mid,
            aid: anchor,
            next: next,
            order: hot ? .click : .pubdate,
          )).data;
          final last = data.item?.lastOrNull?.param;
          final more =
              data.hasNext != false && (last != anchor || next != data.next);
          anchor = last;
          next = data.next;
          return ShelfBatch(
            [
              for (final v in data.item ?? [])
                if (IdUtils.videoId(v.bvid, aid: int.tryParse(v.param ?? ''))
                    case final bv?)
                  _video(
                    v.title,
                    bv,
                    v.cover,
                    cid: v.cid,
                    duration: v.duration,
                    summary: [
                      ?(v.owner.name ?? name),
                      ?v.publishTimeText,
                    ].join('    ·    '),
                    badge: v.badges?.any((b) => b.text == '充电专属') == true
                        ? '充电专属'
                        : null,
                  ),
            ],
            more: more,
            heading: heading,
            summary: subtitle,
          );
        },
        web: () async {
          final data = (await MemberHttp.searchArchive(
            mid: mid,
            handlesReadError: true,
            pn: page,
            order: hot ? .click : .pubdate,
          )).data;
          return ShelfBatch(
            [
              for (final v in data.list?.vlist ?? [])
                if (v.bvid != null)
                  _video(
                    v.title,
                    v.bvid!,
                    v.cover,
                    cid: v.cid,
                    duration: v.duration,
                    desc: v.desc,
                    summary: v.owner.name,
                    published: v.pubdate,
                    badge: v.badge,
                  ),
            ],
            more: page * 30 < (data.page?.count ?? 0),
            heading: heading,
            summary: subtitle,
          );
        },
      );
    },
  );
}

TvShelf _opus(
  int mid,
  String? Function() author, {
  TvShelfController? controller,
  Map<String, ShelfAction> common = const {},
}) {
  String offset = '';
  return TvShelf(
    controller: controller,
    title: '图文   /   ${author() ?? "UID $mid"}',
    icon: Icons.article_outlined,
    empty: '暂无公开图文',
    tools: {
      ...common,
      if (controller == null)
        '查看空间动态': (context) => _memberDynamics(context, mid),
    },
    load: (page) async {
      final before = page == 1 ? '' : offset;
      final data = (await MemberHttp.spaceOpus(
        hostMid: mid,
        page: page,
        offset: before,
      )).data;
      final more =
          data.hasMore == true &&
          data.offset?.isNotEmpty == true &&
          data.offset != before;
      offset = data.offset ?? '';
      return ShelfBatch([
        for (final item in data.items ?? [])
          if (item.opusId != null)
            ShelfEntry(
              item.content?.isNotEmpty == true
                  ? item.content!.split('\n').first.trim()
                  : '图文',
              id: item.opusId,
              info: [
                author() ?? 'UID $mid',
                if (item.stat?.like?.isNotEmpty == true) '${item.stat!.like} 赞',
              ].join('  ·  '),
              image: item.cover?.url,
              body: item.content ?? '',
              verb: '阅读全文',
              open: (ctx) => openTvOpus(ctx, item.opusId!, mid),
            ),
      ], more: more);
    },
  );
}

bool tvPeopleMore({
  required int page,
  required int pageSize,
  required int received,
  int? total,
}) {
  if (received <= 0 || pageSize <= 0 || page <= 0) return false;
  return total == null ? received >= pageSize : page * pageSize < total;
}

Future<void> openTvPeople(BuildContext context, TvPeople list) {
  final owner = Accounts.main;
  final state = TvShelfController();
  final size = list == TvPeople.blocked ? 50 : 20;
  int? count;
  bool active() => owner.isLogin && identical(owner, Accounts.main);
  void removed(int uid) {
    if (!active()) return;
    if (count != null && count! > 0) count = count! - 1;
    state.remove(
      uid,
      numbered: true,
      summary: count == null ? '' : '共 $count 人',
    );
  }

  void changed(int uid, int act) {
    if (list == TvPeople.follow && act == 2 ||
        list == TvPeople.blocked && act == 6) {
      removed(uid);
    }
  }

  Future<void> member(BuildContext ctx, int mid) =>
      openTvMember(ctx, mid, onRelation: (act) => changed(mid, act));
  return openShelf(
    context,
    TvShelf(
      title: list.label,
      icon: Icons.people_outline,
      controller: state,
      tools: {
        if (list == TvPeople.follow)
          '关注分组管理': (c) => tvGroups(c, onUnfollow: removed),
      },
      load: (page) async {
        if (!active()) throw StateError('账号已切换');
        final mid = owner.mid;
        if (list == TvPeople.blocked) {
          final data = (await BlackHttp.blackList(pn: page, ps: size)).data;
          if (!active()) throw StateError('账号已切换');
          count = data.total;
          return ShelfBatch(
            [
              for (final u in data.list ?? [])
                if (u.mid case final uid? when uid > 0)
                  ShelfEntry(
                    u.uname ?? 'UID $uid',
                    id: uid,
                    info: 'UID $uid',
                    image: u.face,
                    avatar: true,
                    verb: '黑名单管理',
                    open: (ctx) => tvManageRelation(
                      ctx,
                      uid,
                      unblock: true,
                      onChanged: (act) => changed(uid, act),
                    ),
                    actions: {'查看主页': (ctx) => member(ctx, uid)},
                  ),
            ],
            more: tvPeopleMore(
              page: page,
              pageSize: size,
              received: data.list?.length ?? 0,
              total: count,
            ),
            summary: count == null ? null : '共 $count 人',
          );
        }
        final data =
            (list == TvPeople.follow
                    ? await FollowHttp.followings(
                        vmid: mid,
                        pn: page,
                        ps: size,
                        orderType: Pref.followOrderType.type,
                      )
                    : await FanHttp.fans(
                        vmid: mid,
                        pn: page,
                        ps: size,
                        orderType: 'attention',
                      ))
                .data;
        if (!active()) throw StateError('账号已切换');
        count = data.total;
        return ShelfBatch(
          [
            for (final u in data.list ?? [])
              if (u.mid > 0)
                ShelfEntry(
                  u.uname ?? 'UID ${u.mid}',
                  id: u.mid,
                  info: 'UID ${u.mid}',
                  body: u.sign ?? '',
                  avatar: true,
                  image: u.face,
                  verb: '查看投稿',
                  open: (ctx) => member(ctx, u.mid),
                  actions: {
                    '查看动态': (ctx) => _memberDynamics(ctx, u.mid),
                    if (list == TvPeople.follow)
                      '设置分组': (ctx) => tvGroups(ctx, mid: u.mid),
                    if (list == TvPeople.fans)
                      '移除粉丝': (ctx) async {
                        if (active() &&
                            await tvWrite(
                              ctx,
                              '移除粉丝',
                              '${u.uname ?? ""} · UID ${u.mid}',
                              () => VideoHttp.relationMod(
                                mid: u.mid,
                                act: 7,
                                reSrc: 11,
                              ),
                              owner: mid,
                            )) {
                          removed(u.mid);
                        }
                      },
                    '关注管理': (ctx) => tvManageRelation(
                      ctx,
                      u.mid,
                      onChanged: (act) => changed(u.mid, act),
                    ),
                  },
                ),
          ],
          more: tvPeopleMore(
            page: page,
            pageSize: size,
            received: data.list?.length ?? 0,
            total: count,
          ),
          summary: count == null ? null : '共 $count 人',
        );
      },
    ),
  );
}

Future<void> openTvSubscriptions(BuildContext context) => openShelf(
  context,
  TvShelf(
    title: '我的订阅',
    icon: Icons.subscriptions_outlined,
    load: (page) async {
      final data = (await UserHttp.userSubFolder(
        mid: Accounts.main.mid,
        pn: page,
        ps: 20,
      )).data;
      return ShelfBatch([
        for (final f in data.list ?? [])
          if (f.id != null)
            ShelfEntry(
              f.title ?? '我的订阅',
              id: (f.type, f.id),
              info: '${f.type2Label}    ·    ${f.mediaCount ?? 0} 个视频',
              image: f.cover,
              body: f.intro ?? '',
              verb: '进入',
              open: (ctx) => openShelf(
                ctx,
                TvShelf(
                  title: f.title ?? '订阅',
                  load: (page) async {
                    if (f.type == 11) {
                      final data = (await FavHttp.userFavFolderDetail(
                        mediaId: f.id!,
                        pn: page,
                        ps: 24,
                      )).data;
                      return ShelfBatch([
                        for (final v in data.medias ?? [])
                          if (v.bvid != null)
                            _video(
                              v.title ?? '',
                              v.bvid!,
                              v.cover,
                              cid: v.ugc?.firstCid,
                              duration: v.duration,
                              summary: v.upper?.name,
                              published: v.pubtime,
                            ),
                      ], more: data.hasMore == true);
                    }
                    final data = (await FavHttp.favSeasonList(
                      id: f.id!,
                      pn: page,
                      ps: 24,
                    )).data;
                    return ShelfBatch([
                      for (final v in data.medias ?? [])
                        if (v.bvid != null)
                          _video(
                            v.title ?? '',
                            v.bvid!,
                            v.cover,
                            duration: v.duration,
                            summary: data.info?.upper?.name ?? f.upper?.name,
                            published: v.pubtime,
                          ),
                    ], more: page * 24 < (data.info?.mediaCount ?? 0));
                  },
                ),
              ),
            ),
      ], more: data.hasMore == true);
    },
  ),
);

Future<void> openTvCoins(BuildContext context, bool experience) => openShelf(
  context,
  TvShelf(
    title: experience ? '经验记录' : '硬币记录',
    icon: Icons.receipt_long_outlined,
    load: (_) async {
      final data =
          (experience ? await UserHttp.expLog() : await UserHttp.coinLog())
              .data;
      return ShelfBatch([
        for (final item in data.list ?? [])
          ShelfEntry(item.reason, info: '${item.delta}    ·    ${item.time}'),
      ]);
    },
  ),
);

Future<void> showTvDynamic(
  BuildContext context,
  DynamicItemModel item, {
  VoidCallback? refresh,
}) async {
  final author = item.modules.moduleAuthor;
  final content = TvDynamicContent(item);
  final reply = item.basic?.replyInfo;
  final images = content.images, photos = content.photos;
  final original = content.original;
  final opusId = content.opusId;
  final sourceId = original == null ? null : TvDynamicContent(original).opusId;
  final id = TvDynamicContent.postId(item);
  final video = content.video;
  bool active() => context.mounted && ModalRoute.isCurrentOf(context) == true;
  final choices = <String, ShelfAction>{
    if (opusId != null)
      '阅读全文': (ctx) => openTvOpus(ctx, opusId, author?.mid ?? 0),
    if (content.text.isNotEmpty || opusId == null)
      (opusId == null ? '阅读动态' : '查看摘要'): (ctx) => readOnTv(
        ctx,
        author?.name ?? '动态',
        content.text.isEmpty ? '这条动态暂无文字' : content.text,
        note: author?.pubTime ?? tvPublishedDate(author?.pubTs),
        emotes: content.emotes,
      ),
    if (sourceId != null)
      '原动态全文': (ctx) =>
          openTvOpus(ctx, sourceId, original?.modules.moduleAuthor?.mid ?? 0),
    if (images.isNotEmpty)
      '图片    ${images.length} 张': (ctx) => showTvPictures(ctx, images),
    if (Pref.enableLivePhoto && photos.isNotEmpty)
      'Live Photo    ${photos.length} 张': (ctx) => tvLivePhoto(ctx, photos),
    if (video != null) ...{
      '播放视频': (ctx) => playTvVideo(
        ctx,
        video.bvid,
        title: video.item.title,
        cover: video.item.cover,
      ),
      '查看详情': (ctx) async {
        await openTvVideoDetails(
          ctx,
          TvItem(
            video.item.title ?? video.bvid,
            bvid: video.bvid,
            cover: video.item.cover,
          ),
        );
      },
    },
    if (content.series case final series?)
      (series.course ? '播放课程' : '播放剧集'): (ctx) => series.course
          ? PageUtils.viewPugv(
              seasonId: series.season,
              epId: series.ep,
              current: active,
            )
          : PageUtils.viewPgc(
              seasonId: series.season,
              epId: series.ep,
              current: active,
            ),
    if (content.room case final room?)
      '进入直播间': (ctx) async {
        PageUtils.toLiveRoom(room);
      },
    if (reply != null && reply.oid > 0 && reply.replyType > 0)
      '评论': (ctx) => showDialog<void>(
        context: ctx,
        builder: (_) => TvComments(
          discussion: TvDiscussion(
            oid: reply.oid,
            type: reply.replyType,
            upMid: author?.mid,
          ),
        ),
      ),
    if (original != null && TvDynamicContent.postId(original) != null)
      '查看原动态': (ctx) => showTvDynamic(ctx, original, refresh: refresh),
    if ((author?.mid ?? 0) > 0)
      '查看主页': (ctx) => openTvMember(ctx, author!.mid!),
    if ((author?.mid ?? 0) > 0 &&
        author!.mid != Accounts.main.mid &&
        id != null)
      '举报动态': (ctx) => tvReport(
        ctx,
        target: content.text,
        oid: id,
        author: author.mid,
      ),
    ...tvDynamicActions(item, content.text, refresh),
  };
  final i = await chooseTv(
    context,
    author?.name ?? '动态',
    choices.keys.toList(),
  );
  if (i != null && context.mounted) {
    try {
      await choices.values.elementAt(i)(context);
    } catch (_) {
      if (context.mounted) SmartDialog.showToast('操作未完成，请刷新后核对');
    }
  }
}

Future<void> _searchDynamics(BuildContext context, int mid) async {
  final word = await tvInput(context, '搜索 TA 的动态', maxLength: 60);
  if (context.mounted && word != null && word.trim().isNotEmpty) {
    await _memberDynamics(context, mid, keyword: word.trim());
  }
}

Future<void> _memberDynamics(BuildContext context, int mid, {String? keyword}) {
  final reload = ValueNotifier<int>(0);
  return openShelf(
    context,
    _dynamicShelf(mid, reload, keyword: keyword),
  ).whenComplete(reload.dispose);
}

TvShelf _dynamicShelf(
  int mid,
  ValueNotifier<int> reload, {
  String? keyword,
  TvShelfController? controller,
  Map<String, ShelfAction> common = const {},
}) {
  String? offset;
  return TvShelf(
    controller: controller,
    title: keyword == null ? '空间动态' : '动态  /  $keyword',
    tools: {
      ...common,
      '搜索 TA 的动态': (ctx) => _searchDynamics(ctx, mid),
      if (mid == Accounts.main.mid)
        '发布动态': (ctx) async {
          if (await publishTvDynamic(ctx) && ctx.mounted) reload.value++;
        },
    },
    reload: reload,
    empty: Accounts.main.isLogin ? '暂时没有公开动态' : '未获取到公开动态，可登录后重试',
    icon: Icons.explore_outlined,
    load: (page) async {
      if (page == 1) offset = null;
      final data =
          (keyword == null
                  ? await MemberHttp.memberDynamic(mid: mid, offset: offset)
                  : await MemberHttp.dynSearch(
                      mid: mid,
                      pn: page,
                      offset: offset ?? '',
                      keyword: keyword,
                    ))
              .data;
      final more =
          data.hasMore == true &&
          ((data.offset?.isNotEmpty == true && data.offset != offset) ||
              (keyword != null &&
                  data.offset?.isNotEmpty != true &&
                  data.items?.isNotEmpty == true));
      offset = data.offset;
      return ShelfBatch([
        for (final content in (data.items ?? const <DynamicItemModel>[]).map(
          TvDynamicContent.new,
        ))
          _dynamicRow(content, reload),
      ], more: more);
    },
  );
}

ShelfEntry _dynamicRow(TvDynamicContent content, ValueNotifier<int> reload) {
  final d = content.item;
  return ShelfEntry(
    content.headline,
    id: d.idStr,
    info: [
      ?d.modules.moduleAuthor?.name,
      ?d.modules.moduleAuthor?.pubTime,
    ].where((value) => value.trim().isNotEmpty).join('    ·    '),
    image: content.cover,
    body: content.text,
    emotes: content.emotes,
    verb: '查看动态',
    open: (ctx) => showTvDynamic(
      ctx,
      d,
      refresh: () {
        if (ctx.mounted) reload.value++;
      },
    ),
  );
}

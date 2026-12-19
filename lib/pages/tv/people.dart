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
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/dynamic_actions.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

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
  String? title,
  String? cover,
  int? progress,
  TvDetailProgress? detailProgress,
}) async {
  final part = (cid ?? 0) > 0 ? cid : await SearchHttp.ab2c(bvid: bvid);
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
    info: [
      ?item.badge,
      if ((item.duration ?? 0) > 0)
        DurationUtils.formatDuration(item.duration!),
      ?(info ?? item.by),
      ?tvPublishedDate(item.published),
    ].join('    ·    '),
    image: item.cover,
    body: body ?? '',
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
}) async {
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请在「我的」登录后操作');
    return;
  }
  final user = Accounts.main.mid;
  final attr = unblock
      ? 128
      : (await UserHttp.userRelation(mid)).data.attribute ?? 0;
  if (!context.mounted) return;
  final (label, act) = switch (attr) {
    128 => ('移除黑名单', 6),
    0 => ('关注', 1),
    _ => ('取消关注', 2),
  };
  if (await chooseTv(context, '$label · UID $mid', ['取消', '确认$label']) != 1 ||
      !context.mounted ||
      Accounts.main.mid != user) {
    return;
  }
  final result = await VideoHttp.relationMod(mid: mid, act: act, reSrc: 11);
  if (result.isSuccess) {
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
}) {
  String? anchor;
  int? next;
  String? name, subtitle;
  bool web = false;
  final search = word == null ? null : TvMemberSearch(mid, word);
  final sort = word != null
      ? '搜索 · $word'
      : hot
      ? '最多播放'
      : '最新发布';
  return openShelf(
    context,
    TvShelf(
      title: 'UP主页   /   $sort',
      icon: Icons.account_circle_outlined,
      empty: '没有可查看的投稿',
      tools: {
        '播放全部': (ctx) =>
            tvPlayUploads(ctx, mid, '${name ?? "UID $mid"} · $sort', hot, word),
        '图文': (ctx) => _opus(ctx, mid),
        '搜索 TA 的视频': (ctx) async {
          final query = await tvInput(ctx, '搜索空间投稿', maxLength: 60);
          if (query != null && query.trim().isNotEmpty && ctx.mounted) {
            await openTvMember(ctx, mid, word: query.trim());
          }
        },
        if (word == null)
          hot ? '最新发布' : '最多播放': (ctx) => openTvMember(ctx, mid, hot: !hot),
        '查看动态': (ctx) => _memberDynamics(ctx, mid),
        '搜索 TA 的动态': (ctx) => _searchDynamics(ctx, mid),
        if (mid != Accounts.main.mid) '举报用户': (ctx) => tvReportMember(ctx, mid),
        if (mid != Accounts.main.mid)
          '关注管理': (ctx) => tvManageRelation(ctx, mid),
      },
      load: (page) async {
        if (page == 1) {
          anchor = null;
          next = null;
          web = !tvPref('tv.apiApp', tvRecommendationSource == RcmdSource.app);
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
        final heading = '${name ?? 'UID $mid'}   /   $sort';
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
        if (!web) {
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
            return ShelfBatch(
              [
                for (final v in data.item ?? [])
                  if (v.bvid != null || int.tryParse(v.param ?? '') != null)
                    _video(
                      v.title,
                      v.bvid ?? IdUtils.av2bv(int.parse(v.param!)),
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
          }
          if (page > 1) throw result;
          web = true;
        }
        final data = (await MemberHttp.searchArchive(
          mid: mid,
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
    ),
  );
}

Future<void> _opus(BuildContext ctx, int mid) {
  String offset = '';
  return openShelf(
    ctx,
    TvShelf(
      title: '图文   /   UID $mid',
      load: (page) async {
        if (page == 1) offset = '';
        final data = (await MemberHttp.spaceOpus(
          hostMid: mid,
          page: page,
          offset: offset,
        )).data;
        final more =
            data.hasMore == true &&
            data.offset != null &&
            data.offset != offset;
        offset = data.offset ?? '';
        return ShelfBatch([
          for (final item in data.items ?? [])
            if (item.opusId != null)
              ShelfEntry(
                item.content ?? '图文',
                image: item.cover?.url,
                body: item.content ?? '',
                verb: '阅读全文',
                open: (ctx) => openTvOpus(ctx, item.opusId!, mid),
              ),
        ], more: more);
      },
    ),
  );
}

Future<void> openTvPeople(BuildContext context, TvPeople list) => openShelf(
  context,
  TvShelf(
    title: list.label,
    icon: Icons.people_outline,
    tools: {if (list == TvPeople.follow) '关注分组管理': tvGroups},
    load: (page) async {
      if (list == TvPeople.blocked) {
        final data = (await BlackHttp.blackList(pn: page)).data;
        return ShelfBatch([
          for (final u in data.list ?? [])
            if (u.mid != null)
              ShelfEntry(
                u.uname ?? 'UID ${u.mid}',
                info: 'UID ${u.mid}',
                image: u.face,
                avatar: true,
                verb: '黑名单管理',
                open: (ctx) => tvManageRelation(ctx, u.mid!, unblock: true),
                actions: {'查看主页': (ctx) => openTvMember(ctx, u.mid!)},
              ),
        ], more: page * 50 < (data.total ?? 0));
      }
      final mid = Accounts.main.mid;
      final data =
          (list == TvPeople.follow
                  ? await FollowHttp.followings(
                      vmid: mid,
                      pn: page,
                      orderType: Pref.followOrderType.type,
                    )
                  : await FanHttp.fans(
                      vmid: mid,
                      pn: page,
                      orderType: 'attention',
                    ))
              .data;
      return ShelfBatch(
        [
          for (final u in data.list ?? [])
            ShelfEntry(
              u.uname ?? 'UID ${u.mid}',
              info: 'UID ${u.mid}',
              body: u.sign ?? '',
              avatar: true,
              image: u.face,
              verb: '查看投稿',
              open: (ctx) => openTvMember(ctx, u.mid),
              actions: {
                '查看动态': (ctx) => _memberDynamics(ctx, u.mid),
                if (list == TvPeople.follow)
                  '设置分组': (ctx) => tvGroups(ctx, mid: u.mid),
                if (list == TvPeople.fans)
                  '移除粉丝': (ctx) async {
                    await tvWrite(
                      ctx,
                      '移除粉丝',
                      '${u.uname ?? ""} · UID ${u.mid}',
                      () =>
                          VideoHttp.relationMod(mid: u.mid, act: 7, reSrc: 11),
                      owner: mid,
                    );
                  },
                '关注管理': (ctx) => tvManageRelation(ctx, u.mid),
              },
            ),
        ],
        more: page * 50 < (data.total ?? 0),
        summary: '共 ${data.total ?? 0} 人',
      );
    },
  ),
);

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

String tvDynamicText(DynamicItemModel item) {
  final module = item.modules.moduleDynamic;
  final original = item.orig?.modules;
  final messages = <String?>[
    module?.major?.opus?.title,
    module?.desc?.text ?? module?.major?.opus?.summary?.text,
    module?.major?.archive?.title,
    if (original != null) '转发 @${original.moduleAuthor?.name ?? ''}',
    original?.moduleDynamic?.desc?.text ??
        original?.moduleDynamic?.major?.opus?.summary?.text,
    original?.moduleDynamic?.major?.archive?.title,
  ];
  return messages
      .whereType<String>()
      .where((e) => e.trim().isNotEmpty)
      .toSet()
      .join('\n\n');
}

String? tvDynamicCover(DynamicItemModel item) {
  final major = item.modules.moduleDynamic?.major;
  return major?.archive?.cover ??
      major?.opus?.pics?.firstOrNull?.url ??
      item.orig?.modules.moduleDynamic?.major?.archive?.cover ??
      item.modules.moduleAuthor?.face;
}

Future<void> showTvDynamic(
  BuildContext context,
  DynamicItemModel item, {
  VoidCallback? refresh,
}) async {
  final author = item.modules.moduleAuthor;
  final archive =
      item.modules.moduleDynamic?.major?.archive ??
      item.orig?.modules.moduleDynamic?.major?.archive;
  final reply = item.basic?.replyInfo;
  final images = item.modules.moduleDynamic?.major?.opus?.pics;
  final photos = <String>[
    for (final p in images ?? [])
      if (p.liveUrl?.isNotEmpty == true) p.liveUrl!,
  ];
  final choices = <String, ShelfAction>{
    if (Pref.enableLivePhoto && photos.isNotEmpty)
      'Live Photo    ${photos.length} 张': (ctx) => tvLivePhoto(ctx, photos),
    '阅读全文': (ctx) => readOnTv(
      ctx,
      author?.name ?? '动态',
      tvDynamicText(item),
      note: author?.pubTime,
    ),
    if (archive?.bvid != null)
      '播放视频': (ctx) => playTvVideo(
        ctx,
        archive!.bvid!,
        title: archive.title,
        cover: archive.cover,
      ),
    if (archive?.bvid?.startsWith('BV') == true)
      '查看详情': (ctx) async {
        await openTvVideoDetails(
          ctx,
          TvItem(
            archive!.title ?? archive.bvid!,
            bvid: archive.bvid,
            cover: archive.cover,
          ),
        );
      },
    if (images != null && images.isNotEmpty)
      '图片    ${images.length} 张': (ctx) async {
        final urls = [
          for (final p in images)
            if (p.url != null) p.url!,
        ];
        if (urls.isNotEmpty) {
          await showTvPictures(ctx, urls);
        }
      },
    if (reply != null)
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
    if (author?.mid != null) '查看主页': (ctx) => openTvMember(ctx, author!.mid!),
    if (author?.mid != null &&
        author!.mid != Accounts.main.mid &&
        item.idStr != null)
      '举报动态': (ctx) => tvReport(
        ctx,
        target: tvDynamicText(item),
        oid: item.idStr!,
        author: author.mid,
      ),
    ...tvDynamicActions(item, tvDynamicText(item), refresh),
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
  String? offset;
  final reload = ValueNotifier<int>(0);
  return openShelf(
    context,
    TvShelf(
      title: keyword == null ? '空间动态' : '动态  /  $keyword',
      tools: {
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
            (page == 1 ||
                data.offset != offset ||
                keyword != null && data.offset == null);
        offset = data.offset;
        return ShelfBatch([
          for (final d in data.items ?? [])
            ShelfEntry(
              d.modules.moduleAuthor?.name ?? '动态',
              info: d.modules.moduleAuthor?.pubTime ?? '',
              image: tvDynamicCover(d),
              body: tvDynamicText(d),
              verb: '查看动态',
              open: (ctx) => showTvDynamic(
                ctx,
                d,
                refresh: () {
                  if (ctx.mounted) reload.value++;
                },
              ),
            ),
        ], more: more);
      },
    ),
  ).whenComplete(reload.dispose);
}

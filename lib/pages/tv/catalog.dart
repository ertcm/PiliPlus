import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/search_filters.dart';
import 'package:PiliPlus/pages/tv/article_content.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/models/common/fav_order_type.dart';
import 'package:PiliPlus/models/common/later_view_type.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/pages/tv/live_guide.dart';
import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart'
    show RcmdVideoItemAppModel;
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/models/horizontal_video_model.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:material_ui/material_ui.dart';

// Keep TV navigation independent of the order of the mobile settings pages.
enum TvSettingSection {
  player(
    SettingType.playSetting,
    Icons.tune_rounded,
    '确认键暂停或继续，左右调整进度。按上键打开更多设置，按下键打开控制栏。',
  ),
  video(
    SettingType.videoSetting,
    Icons.high_quality_outlined,
    '画质和音质取决于片源及账号权限。更改后会在下次打开视频时使用。',
  ),
  danmaku(
    SettingType.dmSetting,
    Icons.subtitles_outlined,
    '设置弹幕样式和屏蔽类型。播放中可长按控制栏的「弹幕」实时调整，或从「更多设置」进入。',
  ),
  subtitle(
    null,
    Icons.closed_caption_outlined,
    '播放时按上键选择「字幕」切换字幕轨道。这里的样式设置在下次打开视频时生效。',
  ),
  sponsor(null, Icons.shield_outlined, '播放时按下键选择「空降助手」，可查看片段信息、投票或提交片段。'),
  reply(
    SettingType.replySetting,
    Icons.chat_bubble_outline_rounded,
    '在评论区选择「发表评论」或回复其他人。可从「评论记录」查看本机记录。',
  ),
  dynamics(
    SettingType.dynSetting,
    Icons.explore_outlined,
    '在动态栏目发布文字动态。选择已有动态可以转发，自己的动态还可以置顶、删除或检查可见性。',
  ),
  style(
    SettingType.styleSetting,
    Icons.palette_outlined,
    '动态取色可让焦点、进度条和背景跟随系统配色。在「应用主题」中可以指定颜色。',
  ),
  privacy(
    SettingType.privacySetting,
    Icons.manage_accounts_outlined,
    '可为主账号、记录观看、推荐和视频取流分别指定账号。无痕模式下暂停登录账号的观看记录上报。',
  ),
  recommendation(
    SettingType.recommendSetting,
    Icons.filter_alt_outlined,
    '过滤设置在重新打开推荐栏目后生效，不影响手动搜索。设为「不限」或清空关键词即可关闭对应条件。',
  ),
  layout(
    null,
    Icons.dashboard_customize_outlined,
    '选择开机打开的页面、自定义导航栏及栏目排序。设置和推荐始终可用。',
  ),
  remote(null, Icons.settings_remote_outlined, '按键仅影响播放页。返回键始终保留，长按确认可绑定一个操作。'),
  network(null, Icons.lan_outlined, 'CDN 和缓冲设置下次播放时生效，网络重试和代理设置需重启应用。'),
  live(null, Icons.live_tv, '直播缓冲填 0 使用自动设置。在直播分区中按菜单键编辑我的分区。'),
  extra(
    SettingType.extraSetting,
    Icons.settings_outlined,
    '搜索历史只保存在这台设备上。关闭记录后，已有的搜索历史仍可查看。',
  );

  const TvSettingSection(this.source, this.icon, this.description);
  final SettingType? source;
  final IconData icon;
  final String description;

  String get title => switch (this) {
    layout => '页面设置',
    remote => '遥控器设置',
    network => '网络设置',
    live => '直播设置',
    subtitle => '字幕设置',
    sponsor => '空降助手',
    _ => source!.title,
  };
}

enum Channel {
  search('搜索', Icons.search_rounded),
  home('推荐', Icons.home_rounded),
  zone('分区', Icons.grid_view_rounded),
  cinema('影视', Icons.movie_filter_outlined),
  live('直播', Icons.live_tv_rounded),
  dynamicFeed('动态', Icons.explore_outlined),
  mine('我的', Icons.person_outline_rounded),
  settings('设置', Icons.settings_outlined),
  custom('自定义页', Icons.dashboard_customize_outlined);

  const Channel(this.title, this.icon);
  final String title;
  final IconData icon;

  static final zones = RankType.values.where((v) => (v.rid ?? 0) > 0).toList();
  static final seasons = RankType.values
      .where((v) => v.seasonType != null)
      .toList();

  List<String> tabs(String keyword) => switch (this) {
    search =>
      keyword.isEmpty
          ? ['输入关键词', '大家都在搜', '搜索历史', '搜索发现', '热搜榜']
          : [
              '重新搜索',
              SearchType.all.label,
              '最新发布',
              SearchType.media_bangumi.label,
              SearchType.media_ft.label,
              SearchType.live_room.label,
              SearchType.bili_user.label,
              SearchType.article.label,
            ],
    home => ['推荐', '热门', '排行榜', '每周必看', '入站必刷'],
    zone => [for (final z in zones) z.label],
    cinema => [
      for (final s in seasons) s == RankType.documentary ? '纪录片' : s.label,
    ],
    live => ['推荐', '我的关注', '直播分区'],
    dynamicFeed => [
      DynamicsTabType.video.label,
      DynamicsTabType.all.label,
      '发布动态',
      '关注 UP 主',
    ],
    mine => [
      MineTabType.history.label,
      MineTabType.later.label,
      MineTabType.favorite.label,
      '追番',
      '追剧',
      '个人中心',
      '消息',
      '最近点赞的视频',
      '直播观看记录',
    ],
    custom => ['自定义页'],
    settings => [for (final section in TvSettingSection.values) section.title],
  };
}

class TvItem {
  const TvItem(
    this.title, {
    this.cover,
    this.by,
    this.published,
    this.mid,
    this.badge,
    this.views,
    this.bvid,
    this.cid,
    this.progress,
    this.duration,
    this.room,
    this.season,
    this.ep,
    this.folder,
    this.keyword,
    this.redirect,
    this.post,
    this.historyKey,
    this.favResource,
    this.aid,
    this.profile,
    this.article,
    this.series,
    this.feedback,
  });
  final RcmdVideoItemAppModel? feedback;
  final String title;
  final int? published;
  final String? cover, by, badge, views, bvid, keyword, redirect;
  final int? cid, progress, duration, room, season, ep, folder;
  final int? mid, aid, profile, article;
  final String? historyKey, favResource, series;
  bool get hasSeries => (season ?? 0) > 0 && series != null;
  bool get hasActions =>
      historyKey != null ||
      bvid != null ||
      hasSeries ||
      folder != null ||
      favResource != null ||
      aid != null;
  final DynamicItemModel? post;
  TvQueueEntry? get queueEntry {
    if (bvid?.startsWith('BV') != true ||
        room != null ||
        season != null ||
        ep != null ||
        (redirect?.contains('/bangumi/') ?? false) ||
        (redirect?.contains('/cheese/') ?? false)) {
      return null;
    }
    return TvQueueEntry(
      bvid!,
      title,
      cid: (cid ?? 0) > 0 ? cid : null,
      cover: cover,
      progress: progress,
    );
  }

  String get identity =>
      '${historyKey ?? favResource ?? post?.idStr ?? profile ?? article ?? bvid ?? room ?? season ?? folder ?? keyword ?? title}:$cid:$ep';

  factory TvItem.video(BaseVideoItemModel v, {String? label}) {
    final horizontal = v is HorizontalVideoModel ? v : null;
    return TvItem(
      v.title,
      cover: v.cover,
      feedback: v is RcmdVideoItemAppModel ? v : null,
      by: v.owner.name,
      published: v.pubdate,
      mid: v.owner.mid,
      bvid: v.bvid,
      cid: v.cid,
      duration: v.duration,
      redirect: horizontal?.redirectUrl,
      room: horizontal?.roomId,
      badge:
          label ??
          (v is BaseRcmdVideoItemModel && v.isChargingExclusive
              ? '充电专属'
              : horizontal?.badge),
      views: v.stat.view == null ? null : NumUtils.numFormat(v.stat.view),
    );
  }
}

RcmdSource get tvRecommendationSource =>
    GStorage.setting.containsKey(SettingBoxKey.rcmdSource) ||
        GStorage.setting.containsKey(SettingBoxKey.appRcmd)
    ? Pref.rcmdSource
    : RcmdSource.web;

class TvFeed {
  int? previousStart;
  late final _source = tvRecommendationSource;
  static final _dismissed = <int, Set<String>>{};
  final recommender = Accounts.get(.recommend);
  Set<String> get dismissed =>
      _dismissed.putIfAbsent(recommender.mid, () => <String>{});
  TvFeed(
    this.channel,
    this.tab, {
    this.keyword = '',
    this.folder,
    this.filters = const TvSearchFilters(),
    this.watchStatus = 0,
    this.librarySearch = '',
    this.libraryOrder = 0,
    this.unfinished = false,
    this.liveGroups = const [],
    this.liveArea,
    this.liveSort,
    this.indexFilters = const {},
    this.indexLabels = const {},
  });
  final Map<String, String> indexFilters, indexLabels;
  List<TvLiveGroup> liveGroups;
  TvLiveArea? liveArea;
  TvLiveSort? liveSort;
  List<TvLiveSort> liveSorts = const [];
  final bool unfinished;
  final int libraryOrder;
  final String librarySearch;
  final int account = Accounts.main.mid;
  final historyOwner = Accounts.history;
  bool get customLibrary =>
      unfinished || librarySearch.isNotEmpty || libraryOrder != 0;
  final TvSearchFilters filters;
  final int watchStatus;
  late final _searchTimes = filters.timeRange(DateTime.now());
  final Channel channel;
  final int tab;
  final String keyword;
  final TvItem? folder;
  final items = <TvItem>[];
  int page = 1;
  bool busy = false, more = true;
  String? error;
  String? _offset;
  int? _max, _viewAt;
  List<int>? weekly;
  int? _preciousId;

  bool get loginRequired => channel == Channel.mine && (tab == 0 || tab == 8)
      ? !historyOwner.isLogin
      : !Accounts.main.isLogin &&
            (channel == Channel.mine ||
                channel == Channel.dynamicFeed ||
                (channel == Channel.live && tab == 1));

  bool _visible(({bool paid, bool preview}) access) => tvShowPgc(
    access,
    GStorage.setting.get('tv.paid') != false,
    GStorage.setting.get('tv.preview') != false,
  );
  Future<void> load() async {
    if (busy || !more || loginRequired) return;
    busy = true;
    error = null;
    try {
      var data = await _fetch();
      if (channel == Channel.cinema ||
          (channel == Channel.search &&
              keyword.isNotEmpty &&
              (tab == 3 || tab == 4))) {
        for (var retries = 0; data.isEmpty && more && retries < 4; retries++) {
          page++;
          data = await _fetch();
        }
      }
      final seen = items.map((v) => v.identity).toSet();
      final previous = items.length;
      items.addAll(data.where((v) => seen.add(v.identity)));
      if (previous == items.length) more = false;
      page++;
    } catch (e) {
      error = e.toString().split('\n').first;
      if (error!.isEmpty || error!.length > 64) error = '暂时无法加载，请稍后重试';
    } finally {
      busy = false;
    }
  }

  Future<List<TvItem>> _recommendations(int offset) async {
    if (_source != RcmdSource.app) {
      final desktop = _source == RcmdSource.desktop;
      final response = await VideoHttp.rcmdVideoList(
        ps: desktop ? 30 : 24,
        freshIdx: offset,
        desktop: desktop,
      );
      if (response.isSuccess ||
          desktop ||
          GStorage.setting.containsKey(SettingBoxKey.rcmdSource)) {
        return response.data.map(TvItem.video).toList();
      }
    }
    final app = (await VideoHttp.rcmdVideoListApp(freshIdx: offset)).data;
    return [
      for (final v in app)
        if (v.bvid?.startsWith('BV') == true) TvItem.video(v),
    ];
  }

  Future<List<TvItem>> _fetch() async {
    switch (channel) {
      case Channel.home:
        if (tab == 0) {
          for (var attempt = 0; attempt < 3; attempt++) {
            final list = (await _recommendations(page - 1))
                .where((item) => !dismissed.contains(item.identity))
                .toList();
            if (list.isNotEmpty) return list;
            if (attempt != 2) page++;
          }
          return [];
        }
        if (tab == 1) {
          return (await VideoHttp.hotVideoList(
            pn: page,
            ps: 24,
          )).data.map(TvItem.video).toList();
        }
        if (tab == 3) {
          weekly ??= [
            for (final issue
                in (await VideoHttp.popularSeriesList()).data ?? [])
              if (issue.number != null) issue.number!,
          ];
          if (page > weekly!.length) {
            more = false;
            return [];
          }
          final issue = weekly![page - 1];
          more = page < weekly!.length;
          final data = (await VideoHttp.popularSeriesOne(number: issue)).data;
          return [
            for (final v in data.list ?? [])
              TvItem.video(v, label: '第 $issue 期'),
          ];
        }
        if (tab == 4) {
          final data = (await VideoHttp.popularPrecious(page: page)).data;
          _preciousId = data.mediaId;
          more = (data.list?.length ?? 0) >= 100;
          return [for (final v in data.list ?? []) TvItem.video(v)];
        }
        more = false;
        return (await VideoHttp.getRankVideoList(0)).data
            .map(TvItem.video)
            .toList();
      case Channel.zone:
        more = false;
        return (await VideoHttp.getRankVideoList(Channel.zones[tab].rid!)).data
            .map(TvItem.video)
            .toList();
      case Channel.cinema:
        final type = Channel.seasons[tab].seasonType!;
        final data = (await PgcHttp.pgcIndexResult(
          page: page,
          seasonType: type,
          type: 1,
          params: {'st': type, 'order': 3, 'sort': 0, ...indexFilters},
        )).data;
        more = data.hasNext != 0;
        return [
          for (final v in data.list ?? [])
            if (_visible(v.access))
              TvItem(
                v.title ?? '',
                cover: v.cover,
                season: v.seasonId,
                series: type == 1 || type == 4 ? '追番' : '追剧',
                by: v.indexShow ?? v.order,
                badge: v.badge,
              ),
        ];
      case Channel.live:
        if (tab == 2) {
          if (liveGroups.isEmpty) {
            final data = (await LiveHttp.liveAreaList()).data;
            liveGroups = tvLiveGroups([
              for (final g in data ?? [])
                (
                  name: g.name ?? '分类',
                  entries: [
                    for (final a in g.areaList ?? [])
                      (
                        name: a.name ?? '',
                        id: a.id.toString(),
                        parent: a.parentId.toString(),
                        group: g.name ?? '分类',
                      ),
                  ],
                ),
            ]);
            final saved = GStorage.setting.get('tv.liveAreas.$account');
            if (saved is List) {
              final areas = tvValidAreas(liveGroups.expand((g) => g.entries));
              final pinned = [
                for (final id in saved)
                  for (final a in areas)
                    if ('${a.parent}/${a.id}' == id)
                      (group: '我的分区', name: a.name, id: a.id, parent: a.parent),
              ];
              if (pinned.isNotEmpty) {
                liveGroups = [(name: '我的分区', entries: pinned), ...liveGroups];
              }
            }
            if (liveGroups.isEmpty) throw StateError('没有可用的直播分区');
          }
          final area = liveArea ??= liveGroups.first.entries.first;
          final data = (await LiveHttp.liveSecondList(
            pn: page,
            areaId: area.id,
            parentAreaId: area.parent,
            sortType: liveSort?.sort,
          )).data;
          if (page == 1) {
            liveSorts = [
              for (final tag in data.newTags ?? [])
                if (tag.name?.isNotEmpty == true)
                  (name: tag.name!, sort: tag.sortType),
            ];
            liveSort ??= liveSorts.firstOrNull;
          }
          final rooms = data.cardList ?? [];
          more =
              rooms.isNotEmpty &&
              (data.count == null || page * 20 < data.count!);
          return [
            for (final v in rooms)
              if ((v.roomid ?? 0) > 0)
                TvItem(
                  v.title ?? v.uname ?? '',
                  cover: v.systemCover,
                  room: v.roomid,
                  by: v.uname,
                  badge: v.areaName ?? area.name,
                  views: v.watchedShow?.textLarge,
                ),
          ];
        }
        if (tab == 1) {
          final follow = (await LiveHttp.liveFollow(page)).data;
          more = page < (follow.totalPage ?? 1);
          return [
            for (final v in follow.list ?? [])
              TvItem(
                v.title ?? '',
                cover: v.roomCover,
                room: v.roomid,
                by: v.uname,
                badge: v.areaName,
                views: v.textSmall,
              ),
          ];
        }
        final live = (await LiveHttp.liveFeedIndex(pn: page)).data;
        more = live.hasMore != 0;
        return [
          for (final card in live.cardList ?? [])
            if (card.cardData?.smallCardV1 case final v?)
              TvItem(
                v.title ?? '',
                by: v.uname,
                cover: v.systemCover,
                room: v.roomid,
                badge: v.areaName,
                views: v.watchedShow?.textLarge,
              ),
        ];
      case Channel.dynamicFeed:
        if (tab == 3) {
          final updates =
              (page == 1
                      ? await DynamicsHttp.followUp()
                      : await DynamicsHttp.dynUpList(_offset))
                  .data;
          if (account != Accounts.main.mid) throw StateError('账号已切换，请刷新');
          more =
              updates.hasMore == true &&
              updates.offset != null &&
              updates.offset != _offset;
          _offset = updates.offset;
          return [
            for (final person in updates.upList ?? [])
              if (person.mid > 0)
                TvItem(
                  person.uname ?? 'UID ${person.mid}',
                  profile: person.mid,
                  cover: person.face,
                  by: '查看主页',
                  badge:
                      person.hasUpdate == true &&
                          GStorage.setting.get('tv.updates') != false
                      ? '● 有更新'
                      : null,
                ),
          ];
        }
        final data = (await DynamicsHttp.followDynamic(
          type: tab == 0 ? .video : .all,
          offset: _offset,
        )).data;
        more = data.hasMore == true && _offset != data.offset;
        _offset = data.offset;
        if (tab == 1) {
          return [
            for (final d in data.items ?? [])
              TvItem(
                tvDynamicText(d).trim().isEmpty
                    ? '查看动态'
                    : tvDynamicText(d).replaceAll('\n', ' '),
                cover: tvDynamicCover(d),
                by: d.modules.moduleAuthor?.name,
                published: d.modules.moduleAuthor?.pubTs,
                post: d,
                mid: d.modules.moduleAuthor?.mid,
                badge: d.modules.moduleAuthor?.pubTs == null
                    ? d.modules.moduleAuthor?.pubTime
                    : null,
              ),
          ];
        }
        return [
          for (final d in data.items ?? [])
            if (d.modules.moduleDynamic?.major?.archive case final v?)
              TvItem(
                v.title ?? '',
                cover: v.cover,
                by: d.modules.moduleAuthor?.name,
                published: d.modules.moduleAuthor?.pubTs,
                mid: d.modules.moduleAuthor?.mid,
                bvid: v.bvid,
                duration: DurationUtils.parseDuration(v.durationText),
                season: v.seasonId,
                ep: v.epid,
              ),
        ];
      case Channel.mine:
        if (folder != null) {
          final data = (await FavHttp.userFavFolderDetail(
            mediaId: folder!.folder!,
            keyword: librarySearch,
            order: FavOrderType.values[libraryOrder],
            pn: page,
            ps: 24,
          )).data;
          more = data.hasMore != false;
          return [
            for (final v in data.medias ?? [])
              if (v.bvid?.isNotEmpty == true || v.ogv != null)
                TvItem(
                  v.title ?? '',
                  by: v.upper?.name,
                  published: v.pubtime,
                  mid: v.upper?.mid,
                  favResource: v.id != null && v.type != null
                      ? '${v.id}:${v.type}'
                      : null,
                  cover: v.cover,
                  bvid: v.bvid,
                  cid: v.ugc?.firstCid,
                  duration: v.duration,
                  season: v.ogv?.seasonId,
                ),
          ];
        }
        if (tab == 7) {
          if (account != Accounts.main.mid) throw StateError('账号已切换，请刷新');
          final data = (await MemberHttp.likeArc(
            mid: account,
            page: page,
          )).data;
          if (account != Accounts.main.mid) throw StateError('账号已切换，请刷新');
          final likes = data.item ?? [];
          more =
              likes.length >= 20 &&
              (data.count == null || page * 20 < data.count!);
          return [
            for (final v in likes)
              if (int.tryParse(v.param ?? '') case final aid? when aid > 0)
                TvItem(
                  v.title ?? '',
                  bvid: IdUtils.av2bv(aid),
                  cover: v.cover,
                  duration: v.duration,
                  views: v.play == null ? null : NumUtils.numFormat(v.play),
                  badge: '已点赞',
                ),
          ];
        }
        if (tab == 0 || tab == 8) {
          if (historyOwner != Accounts.history) {
            throw StateError('观看记录账号已切换，请刷新');
          }
          final history =
              (librarySearch.isNotEmpty
                      ? (await UserHttp.searchHistory(
                          pn: page,
                          keyword: librarySearch,
                          account: historyOwner,
                        )).data
                      : (await UserHttp.historyList(
                          account: historyOwner,
                          type: tab == 8 ? 'live' : 'archive',
                          max: _max,
                          viewAt: _viewAt,
                        )).data)
                  .list;
          _max = history?.lastOrNull?.history.oid;
          _viewAt = history?.lastOrNull?.viewAt;
          if (historyOwner != Accounts.history) {
            throw StateError('观看记录账号已切换，请刷新');
          }
          if (tab == 8) {
            return [
              for (final v in history ?? [])
                if (v.history.business == 'live' && (v.history.oid ?? 0) > 0)
                  TvItem(
                    v.title ?? v.authorName ?? '',
                    room: v.history.oid,
                    by: v.authorName,
                    mid: v.authorMid,
                    historyKey: v.kid == null ? null : 'live_${v.kid}',
                    cover: v.cover,
                    badge: v.liveStatus == 1 ? '直播中' : '未开播',
                  ),
            ];
          }
          return [
            for (final v in history ?? [])
              if (v.history.bvid?.isNotEmpty == true ||
                  (v.history.epid ?? 0) > 0)
                TvItem(
                  v.title ?? '',
                  by: v.authorName ?? v.showTitle,
                  mid: v.authorMid,
                  historyKey: v.history.business != null && v.kid != null
                      ? '${v.history.business}_${v.kid}'
                      : null,
                  cover: v.cover,
                  bvid: v.history.bvid,
                  cid: v.history.cid,
                  duration: v.duration,
                  progress: v.playbackProgress,
                  ep: (v.history.epid ?? 0) > 0 ? v.history.epid : null,
                  badge: v.progress == -1 ? '已看完' : null,
                ),
          ];
        }
        if (tab == 1) {
          final later = (await UserHttp.seeYouLater(
            page: page,
            keyword: librarySearch,
            asc: libraryOrder == 1,
            viewed: unfinished
                ? LaterViewType.unfinished.type
                : LaterViewType.all.type,
          )).data;
          more = (later.list?.length ?? 0) >= 20;
          return [
            for (final v in later.list ?? [])
              TvItem(
                v.title ?? '',
                by: v.owner?.name,
                published: v.pubdate,
                mid: v.owner?.mid,
                aid: v.aid,
                cover: v.pic,
                bvid: v.bvid,
                cid: v.cid,
                duration: v.duration,
                redirect: v.redirectUrl,
                progress: (v.progress ?? 0) * 1000,
              ),
          ];
        }
        if (tab == 2) {
          final data = (await FavHttp.userfavFolder(
            pn: page,
            ps: 20,
            mid: Accounts.main.mid,
          )).data;
          more = data.hasMore == true;
          return [
            for (final f in data.list ?? [])
              TvItem(
                f.title,
                folder: f.id,
                cover: f.cover,
                by: '${f.mediaCount} 个视频',
                badge: '收藏夹',
              ),
          ];
        }
        final pgc = (await FavHttp.favPgc(
          type: tab - 2,
          pn: page,
          followStatus: watchStatus == 0 ? null : watchStatus,
        )).data;
        return [
          for (final v in pgc.list ?? [])
            TvItem(
              v.title ?? '',
              series: tab == 3 ? '追番' : '追剧',
              by: v.progress ?? v.renewalTime,
              cover: v.cover,
              season: v.seasonId,
              badge: v.badge,
            ),
        ];
      case Channel.search:
        if (keyword.isEmpty) {
          more = false;
          if (tab == 2) {
            return [for (final s in searchHistory) TvItem(s, keyword: s)];
          }
          final data = tab == 3
              ? (await SearchHttp.searchRecommend()).data
              : (await SearchHttp.searchTrending(
                  limit: tab == 4 ? 30 : 10,
                  needsTop: tab == 4,
                )).data;
          return [
            for (final v in data.list ?? [])
              TvItem(v.showName, keyword: v.keyword),
          ];
        }
        final type = TvSearchTab.values[tab];
        if (type == TvSearchTab.user) {
          final result = (await SearchHttp.searchByType<SearchUserData>(
            searchType: .bili_user,
            keyword: keyword,
            page: page,
            order: filters.order(type),
            orderSort: filters.userOrder.orderSort,
            userType: filters.userType,
            onSuccess: (_) {},
          )).data;
          return [
            for (final v in result.list ?? const <SearchUserItemModel>[])
              if ((v.mid ?? 0) > 0)
                TvItem(
                  v.uname ?? '用户 ${v.mid}',
                  profile: v.mid,
                  cover: v.upic,
                  by: '${NumUtils.numFormat(v.fans ?? 0)} 粉丝    ${v.videos ?? 0} 投稿',
                  badge: v.officialVerify?.type == 0 ? '认证用户' : null,
                ),
          ];
        }
        if (type == TvSearchTab.article) {
          final result = (await SearchHttp.searchByType<SearchArticleData>(
            searchType: .article,
            keyword: keyword,
            page: page,
            order: filters.order(type),
            categoryId: filters.articleZone,
            onSuccess: (_) {},
          )).data;
          return [
            for (final v in result.list ?? const <SearchArticleItemModel>[])
              if ((v.id ?? 0) > 0)
                TvItem(
                  v.subTitle ?? '专栏',
                  article: v.id,
                  published: v.pubTime,
                  mid: v.mid,
                  cover: tvArticleCover(v.imageUrls),
                  by: '${NumUtils.numFormat(v.view ?? 0)} 阅读    ${v.reply ?? 0} 评论',
                  badge: v.categoryName ?? '专栏',
                ),
          ];
        }
        if (type == TvSearchTab.live) {
          final result = (await SearchHttp.searchByType<SearchLiveData>(
            searchType: .live_room,
            keyword: keyword,
            page: page,
            onSuccess: (_) {},
          )).data;
          return [
            for (final v in result.list ?? [])
              TvItem(
                v.title.map((i) => i.text).join(),
                cover: v.userCover ?? v.cover,
                room: v.roomid,
                by: v.uname,
                badge: v.cateName,
              ),
          ];
        }
        if (type == TvSearchTab.bangumi || type == TvSearchTab.cinema) {
          final result = (await SearchHttp.searchByType<SearchPgcData>(
            searchType: type == TvSearchTab.bangumi
                ? .media_bangumi
                : .media_ft,
            keyword: keyword,
            page: page,
            onSuccess: (_) {},
          )).data;
          more = (result.list?.isNotEmpty ?? false);
          return [
            for (final v in result.list ?? [])
              if (_visible(v.access))
                TvItem(
                  v.title.map((i) => i.text).join(),
                  cover: v.cover,
                  season: v.seasonId,
                  series: type == TvSearchTab.bangumi ? '追番' : '追剧',
                  by: v.styles ?? v.areas,
                  published: v.pubtime,
                  badge: v.seasonTypeName,
                ),
          ];
        }
        if (isTvBvid(keyword)) {
          more = false;
          final info = (await VideoHttp.videoIntro(bvid: keyword)).data;
          return [
            TvItem(
              info.title ?? keyword,
              cover: info.pic,
              bvid: keyword,
              cid: info.cid,
              by: info.owner?.name,
              published: info.pubdate,
              mid: info.owner?.mid,
              duration: info.duration,
            ),
          ];
        }
        final result = (await SearchHttp.searchByType<SearchVideoData>(
          searchType: .video,
          keyword: keyword,
          order: filters.order(type),
          duration: filters.duration,
          tids: filters.zone,
          pubBegin: _searchTimes?.start,
          pubEnd: _searchTimes?.end,
          page: page,
          onSuccess: (_) {},
        )).data;
        return [
          for (final v in result.list ?? [])
            if (v.isPugv != true) TvItem.video(v),
        ];
      case Channel.settings || Channel.custom:
        return [];
    }
  }

  bool get supportsPlaylist =>
      channel == Channel.zone ||
      channel == Channel.home && tab >= 2 ||
      channel == Channel.mine &&
          (tab == 1 || folder != null) &&
          (!customLibrary || !more);

  TvPlaylist playlistFor(TvItem selected) {
    final issue = channel == Channel.home && tab == 3;
    final title = issue
        ? '每周必看 · ${selected.badge}'
        : folder?.title ?? channel.tabs(keyword)[tab];
    final later = channel == Channel.mine && tab == 1;
    final type = later
        ? SourceType.watchLater
        : folder != null
        ? SourceType.fav
        : SourceType.playlist;
    final owner = Accounts.main.mid;
    final mediaId = later ? owner : folder?.folder ?? _preciousId;
    final initial = [
      for (final item in items)
        if (item.queueEntry case final entry?)
          if (!issue || selected.badge == item.badge) entry,
    ];
    if (mediaId == null || mediaId <= 0 || initial.isEmpty || !more) {
      return TvPlaylist(title, initial);
    }
    // Use the same cursor and ordering as PiliPlus' media list. The first
    // screen is already available in the grid and does not need another fetch.
    Future<TvQueuePage> loadPage(int? cursor, bool reverse) async {
      if (Accounts.main.mid != owner) throw StateError('账号已切换');
      const size = 20;
      final result = await UserHttp.getMediaList(
        type: type.mediaType!,
        bizId: mediaId,
        ps: size,
        oid: cursor,
        otype: cursor == null ? null : 2,
        desc: later ? reverse : !reverse,
      );
      final batch = result.data.mediaList;
      return (
        entries: [
          for (final item in batch)
            if (item.bvid?.startsWith('BV') == true &&
                (item.cid ?? 0) > 0 &&
                item.type != 24)
              TvQueueEntry(
                item.bvid!,
                item.title ?? '',
                cid: item.cid,
                cover: item.cover,
              ),
        ],
        next: batch.length < size ? null : batch.last.aid,
      );
    }

    return TvPlaylist(
      title,
      initial,
      load: loadPage,
      next: IdUtils.bv2av(initial.last.bvid),
    );
  }

  static List<String> get searchHistory => List<String>.from(
    GStorage.setting.get('tvSearchHistory', defaultValue: const <String>[]),
  );

  static void remember(String word) {
    if (!TvPrivacy.current.remember(Pref.recordSearchHistory)) return;
    final history = searchHistory
      ..remove(word)
      ..insert(0, word);
    GStorage.setting.put('tvSearchHistory', history.take(32).toList());
  }
}

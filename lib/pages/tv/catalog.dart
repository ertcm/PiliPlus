import 'package:PiliPlus/pages/tv/later.dart';
import 'package:PiliPlus/pages/tv/verification.dart';
import 'package:PiliPlus/pages/tv/tv_filters.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/tv/dynamic_content.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/search_filters.dart';
import 'package:PiliPlus/pages/tv/article_content.dart';
import 'package:PiliPlus/pages/tv/queue_source.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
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
  general(
    null,
    Icons.tune_rounded,
    '选择启动页面、视频卡片的点击和长按操作，调整付费内容、预告片和搜索偏好。',
  ),
  layout(
    null,
    Icons.dashboard_customize_outlined,
    '调整侧栏、顶部栏目和首页精选大图。视频、动态和影视可分别设置每行显示数量。',
  ),
  style(
    SettingType.styleSetting,
    Icons.palette_outlined,
    '动态取色可让焦点、进度条和背景跟随系统配色。在「应用主题」中可以指定颜色。',
  ),
  remote(
    null,
    Icons.settings_remote_outlined,
    '调整导航焦点、播放快捷键和快进步长。长按快进的速度与单次按键可以分别设置。',
  ),
  player(
    SettingType.playSetting,
    Icons.play_circle_outline_rounded,
    '设置续播、播放顺序、倍速和番剧跳过规则。播放中可按菜单键调整当前视频。',
  ),
  controls(
    null,
    Icons.video_settings_outlined,
    '调整控制栏、进度条和跳转预览。控制栏收起后，时钟、在线人数和播放信息可以独立显示。',
  ),
  video(
    SettingType.videoSetting,
    Icons.high_quality_outlined,
    '选择播放内核、解码方式、默认画质和音质。超分辨率和音量均衡取决于所选内核与设备能力。',
  ),
  danmaku(
    SettingType.dmSetting,
    Icons.subtitles_outlined,
    '设置弹幕样式和屏蔽类型。播放中可长按控制栏的「弹幕」实时调整，或从「更多设置」进入。',
  ),
  subtitle(
    null,
    Icons.closed_caption_outlined,
    '播放中打开「播放设置」→「字幕设置」，可切换字幕轨道并即时调整样式。',
  ),
  sponsor(null, Icons.shield_outlined, '播放时按下键选择「空降助手」，可查看片段信息、投票或提交片段。'),
  live(
    null,
    Icons.live_tv,
    '设置直播画质、线路、缓冲、弹幕和醒目留言。直播缓冲填 0 使用自动设置。',
  ),
  recommendation(
    SettingType.recommendSetting,
    Icons.filter_alt_outlined,
    '过滤设置在重新打开推荐栏目后生效，不影响手动搜索。设为「不限」或清空关键词即可关闭对应条件。',
  ),
  interaction(
    null,
    Icons.chat_bubble_outline_rounded,
    '管理评论记录、评论和动态反诈、内容屏蔽、关注提醒和关注列表排序。',
  ),
  privacy(
    null,
    Icons.manage_accounts_outlined,
    '可为主账号、记录观看、推荐和视频取流分别指定账号。无痕模式下暂停登录账号的观看记录上报。',
  ),
  network(null, Icons.lan_outlined, 'CDN 和缓冲设置下次播放时生效，网络重试和代理设置需重启应用。'),
  system(
    null,
    Icons.settings_outlined,
    '检查更新，查看设备信息和解码能力，管理缓存、日志和本机配置。',
  );

  const TvSettingSection(this.source, this.icon, this.description);
  final SettingType? source;
  final IconData icon;
  final String description;

  String get title => switch (this) {
    general => '通用设置',
    layout => '页面设置',
    controls => '播放界面',
    interaction => '评论与动态',
    privacy => '账号与隐私',
    system => '系统与更新',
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
    this.viewedAt,
    this.partNumber,
    this.course = false,
    this.finished = false,
    this.duration,
    this.room,
    this.season,
    this.ep,
    this.folder,
    this.folderAttr,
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
  final int? published, viewedAt, partNumber;
  final bool finished, course;
  final String? cover, by, badge, views, bvid, keyword, redirect;
  final int? cid, progress, duration, room, season, ep, folder;
  final int? mid, aid, profile, article, folderAttr;
  bool get defaultFolder => BiliUtils.isDefaultFav(folderAttr);

  factory TvItem.favoriteFolder(FavFolderInfo info) {
    final attr = info.attr < 0 ? null : info.attr;
    return TvItem(
      info.title,
      folder: info.id,
      folderAttr: attr,
      cover: info.cover,
      by: '${info.mediaCount} 个视频',
      badge: attr == null ? '收藏夹' : '收藏夹 · ${BiliUtils.isPublicFavText(attr)}',
    );
  }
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
    final valid = IdUtils.videoId(bvid);
    if (valid == null ||
        room != null ||
        season != null ||
        ep != null ||
        course ||
        (redirect?.contains('/bangumi/') ?? false) ||
        (redirect?.contains('/cheese/') ?? false)) {
      return null;
    }
    return TvQueueEntry(
      valid,
      title,
      cid: (cid ?? 0) > 0 ? cid : null,
      cover: cover,
      progress: progress,
    );
  }

  String get identity =>
      '${historyKey ?? favResource ?? post?.idStr ?? profile ?? article ?? bvid ?? room ?? season ?? folder ?? keyword ?? title}:$cid:$ep';

  /// History carries a watched timestamp, not a publication date. A completed
  /// entry draws a full bar but must restart from zero when opened.
  static TvItem? fromHistory(HistoryItemModel value) {
    final h = value.history, kind = h.business;
    final key = kind != null && kind.isNotEmpty && (value.kid ?? 0) > 0
        ? '${kind}_${value.kid}'
        : null;
    final author = value.authorName?.trim() ?? '';
    final name = value.title?.trim() ?? '';
    final cover = value.cover?.isNotEmpty == true
        ? value.cover
        : value.covers?.firstOrNull;
    if (kind == 'live') {
      if ((h.oid ?? 0) <= 0) return null;
      return TvItem(
        name.isEmpty ? author : name,
        by: author,
        mid: value.authorMid,
        cover: cover,
        historyKey: key,
        viewedAt: value.viewAt,
        room: h.oid,
        badge: value.liveStatus == 1 ? '直播中' : '未开播',
      );
    }
    if (kind == 'article' || kind == 'article-list') {
      final id = kind == 'article' ? h.oid : h.cid;
      if ((id ?? 0) <= 0) return null;
      return TvItem(
        name,
        by: author,
        mid: value.authorMid,
        cover: cover,
        article: id,
        historyKey: key,
        viewedAt: value.viewAt,
        badge: '专栏',
      );
    }
    final course = kind == 'cheese';
    final ep = (h.epid ?? 0) > 0 ? h.epid : null;
    final episode = ep != null || kind == 'pgc' || course;
    final aid = (h.oid ?? 0) > 0 ? h.oid : null;
    final bv = IdUtils.videoId(
      h.bvid,
      aid: !episode && kind == 'archive' ? aid : null,
    );
    final destination = episode ? value.uri : null;
    if (bv == null &&
        ep == null &&
        (destination == null || PageUtils.pgcTarget(destination) == null)) {
      return null;
    }
    final part = !episode && (h.page ?? 0) > 0 ? h.page : null;
    final isMulti = part != null && (part > 1 || (value.videos ?? 0) > 1);
    final show = value.showTitle?.trim() ?? '';
    final by = episode && show.isNotEmpty && show != name
        ? show
        : (author.isNotEmpty ? author : show);
    return TvItem(
      name.isEmpty ? show : name,
      by: by,
      mid: value.authorMid,
      historyKey: key,
      cover: cover,
      bvid: bv,
      aid: !episode || course ? aid : null,
      cid: h.cid,
      duration: value.duration,
      progress: (value.progress ?? 0) < 0 ? 0 : value.playbackProgress,
      ep: ep,
      redirect: destination,
      course: course,
      partNumber: part,
      viewedAt: value.viewAt,
      finished: value.progress == -1,
      badge: value.progress == -1
          ? (isMulti ? 'P$part · 已看完' : '已看完')
          : isMulti
          ? 'P$part'
          : null,
    );
  }

  double get progressRatio {
    if (finished) return 1;
    if ((duration ?? 0) <= 0 || (progress ?? 0) <= 0) return 0;
    return (progress! / (duration! * 1000)).clamp(0.0, 1.0);
  }

  int? get autoProgress =>
      !TvPrivacy.current.anonymousHistory &&
          GStorage.setting.get('tv.resume') != false
      ? progress
      : 0;

  String get durationLabel {
    final seconds = duration ?? 0;
    final total = seconds > 0 ? DurationUtils.formatDuration(seconds) : '';
    if ((progress ?? 0) <= 0 || finished) return total;
    final pos = DurationUtils.formatDuration(progress! ~/ 1000);
    return total.isEmpty ? pos : '$pos / $total';
  }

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
  bool get currentSource =>
      channel != Channel.home || tab != 0 || _source == tvRecommendationSource;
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
  final accountSession = Accounts.mainSession;
  int laterRevision = TvLater.current.revision;
  final historyOwner = Accounts.history;
  bool get customLibrary =>
      unfinished || librarySearch.isNotEmpty || libraryOrder != 0;
  final TvSearchFilters filters;
  late final searchVerification = TvSearchVerification();
  final int watchStatus;
  late final _searchTimes = filters.timeRange(DateTime.now());
  final Channel channel;
  final int tab;
  final String keyword;
  final TvItem? folder;
  final items = <TvItem>[];
  int folderRevision = 0;
  final pendingFolders = <int>{};
  final _removed = <String>{};
  int _pendingRemovals = 0;
  bool filteredPage = false;

  // A successful progress report for this account may reach us after the
  // player exits. Never overwrite another part, or assume progress is monotone.
  bool applyLaterProgress(TvHistoryChange event) {
    final seconds = event.seconds;
    final bv = event.bvid;
    if (channel != Channel.mine ||
        tab != 1 ||
        accountSession != Accounts.mainSession ||
        account != event.uid ||
        event.cid <= 0 ||
        bv == null ||
        bv.isEmpty ||
        seconds == null ||
        seconds == 0 ||
        seconds < -1) {
      return false;
    }
    final i = items.indexWhere(
      (v) => v.bvid == bv && ((v.cid ?? 0) <= 0 || v.cid == event.cid),
    );
    if (i < 0) return false;
    final v = items[i];
    final progress = seconds == -1 ? 0 : seconds * 1000;
    if (v.progress == progress &&
        v.finished == (seconds == -1) &&
        v.cid == event.cid) {
      return false;
    }
    items[i] = TvItem(
      v.title,
      by: v.by,
      published: v.published,
      mid: v.mid,
      aid: v.aid,
      cover: v.cover,
      bvid: bv,
      cid: event.cid,
      duration: v.duration,
      redirect: v.redirect,
      progress: progress,
      finished: seconds == -1,
      badge: seconds == -1 ? '已看完' : null,
    );
    return true;
  }

  // Completed items should leave an unfinished view, but remain in the list.
  int? reconcileLater(TvLater changes, int focus) {
    if (channel != Channel.mine ||
        tab != 1 ||
        accountSession != Accounts.mainSession) {
      return null;
    }
    final removed = items
        .where((v) => changes[v.aid] == false || unfinished && v.finished)
        .toSet();
    if (removed.isEmpty) return null;
    final before = focus < 0 ? null : items.elementAtOrNull(focus);
    accountForRemoval(
      removed.map((e) => e.aid).whereType<int>().map((id) => id.toString()),
    );
    items.removeWhere(removed.contains);
    final keep = before == null ? -1 : items.indexOf(before);
    if (keep >= 0) return keep;
    return items.isEmpty ? 0 : focus.clamp(0, items.length - 1);
  }

  /// Reconcile a changed first history page without losing the tail that
  /// has already been paged in. A new part of the same video has the same
  /// history key even when its CID differs.
  int? applyRecentHistory(TvFeed fresh, int focus) {
    if (channel != Channel.mine ||
        tab != 0 ||
        fresh.tab != tab ||
        fresh.channel != channel ||
        !identical(fresh.historyOwner, historyOwner) ||
        librarySearch != fresh.librarySearch ||
        fresh.error != null ||
        fresh.items.isEmpty ||
        busy ||
        fresh.busy) {
      return null;
    }
    String key(TvItem v) => v.historyKey ?? v.identity;
    final previous = focus < 0 ? null : items.elementAtOrNull(focus);
    final retain = page > fresh.page && fresh.more;
    final seen = <String>{};
    final rows = [
      for (final v in fresh.items)
        if (seen.add(key(v))) v,
      if (retain)
        for (final v in items)
          if (seen.add(key(v))) v,
    ];
    if (!retain) {
      page = fresh.page;
      more = fresh.more;
      _max = fresh._max;
      _viewAt = fresh._viewAt;
      filteredPage = fresh.filteredPage;
    }
    error = null;
    items
      ..clear()
      ..addAll(rows);
    final index = previous == null
        ? -1
        : items.indexWhere((v) => key(v) == key(previous));
    return index >= 0 ? index : focus.clamp(0, items.length - 1);
  }

  // Page-number pagination moves towards the start after deletions. Re-read
  // the overlap and filter stale copies until the user explicitly refreshes.
  void accountForRemoval(Iterable<String> ids) {
    final previous = _removed.length;
    _removed.addAll(ids);
    if (more) _pendingRemovals += _removed.length - previous;
  }

  int get nextPage {
    final size = folder == null ? 20 : 24;
    return (page - (_pendingRemovals + size - 1) ~/ size).clamp(1, page);
  }

  bool _included(TvItem v) => !_removed.contains(
    v.historyKey ?? (folder == null ? v.aid?.toString() : v.favResource),
  );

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
    filteredPage = false;
    page = nextPage;
    _pendingRemovals = 0;
    error = null;
    try {
      final filteredSearch =
          channel == Channel.search &&
          keyword.isNotEmpty &&
          (tab == 3 || tab == 4);
      final filteredCinema = channel == Channel.cinema || filteredSearch;
      final batch = await tvDistinctPage<TvItem>(
        existing: items,
        identity: (v) => v.identity,
        skipEmpty:
            _removed.isNotEmpty ||
            filteredCinema ||
            channel == Channel.dynamicFeed ||
            channel == Channel.live ||
            channel == Channel.home && tab == 0 ||
            channel == Channel.mine && (tab == 0 || tab == 8 || folder != null),
        maxPages: filteredCinema ? 5 : 3,
        fetch: () async {
          // A parsing or network error must not lose the page being retried.
          final cursor = (_offset, _max, _viewAt, more);
          try {
            _checkAccount();
            final data = await _fetch();
            _checkAccount();
            page++;
            return (
              items: _removed.isEmpty ? data : data.where(_included).toList(),
              more: more,
            );
          } catch (_) {
            _offset = cursor.$1;
            _max = cursor.$2;
            _viewAt = cursor.$3;
            more = cursor.$4;
            rethrow;
          }
        },
      );
      _checkAccount();
      items.addAll(
        _removed.isEmpty ? batch.items : batch.items.where(_included),
      );
      more = batch.more;
      filteredPage = more && batch.items.isEmpty;
    } catch (e) {
      error = tvLoadMessage(e);
    } finally {
      busy = false;
    }
  }

  bool get _isHistory => channel == Channel.mine && (tab == 0 || tab == 8);
  bool get currentAccount => _isHistory
      ? identical(historyOwner, Accounts.history)
      : accountSession == Accounts.mainSession &&
            account == Accounts.main.mid &&
            (channel != Channel.home ||
                identical(recommender, Accounts.get(.recommend)));

  void _checkAccount() {
    if (!currentAccount) {
      throw StateError(_isHistory ? '观看记录账号已切换，请刷新' : '账号已切换，请刷新');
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
          return (await _recommendations(page - 1))
              .where((item) => !dismissed.contains(item.identity))
              .toList();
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
        more = data.hasNext == 1 && data.list?.isNotEmpty == true;
        return [
          for (final v in data.list ?? [])
            if ((v.seasonId ?? 0) > 0 && _visible(v.access))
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
          _checkAccount();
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
        more =
            data.hasMore == true &&
            data.offset?.isNotEmpty == true &&
            _offset != data.offset;
        _offset = data.offset;
        if (tab == 1) {
          return [
            for (final content
                in (data.items ?? const <DynamicItemModel>[]).map(
                  TvDynamicContent.new,
                ))
              TvItem(
                content.title,
                cover: content.cover,
                by: content.item.modules.moduleAuthor?.name,
                published: content.item.modules.moduleAuthor?.pubTs,
                post: content.item,
                mid: content.item.modules.moduleAuthor?.mid,
                badge: content.item.modules.moduleAuthor?.pubTs == null
                    ? content.item.modules.moduleAuthor?.pubTime
                    : null,
              ),
          ];
        }
        return [
          for (final d in data.items ?? [])
            if (d.modules.moduleDynamic?.major case final major?)
              if (major.archive ?? major.ugcSeason ?? major.pgc case final v?)
                if (major.blocked == null &&
                    (IdUtils.videoId(v.bvid, aid: v.aid) != null ||
                        (v.epid ?? 0) > 0 ||
                        (v.seasonId ?? 0) > 0))
                  TvItem(
                    v.title ?? '',
                    cover: v.cover,
                    by: d.modules.moduleAuthor?.name,
                    published: d.modules.moduleAuthor?.pubTs,
                    mid: d.modules.moduleAuthor?.mid,
                    bvid: IdUtils.videoId(v.bvid, aid: v.aid),
                    duration: DurationUtils.parseDuration(v.durationText),
                    season: (v.seasonId ?? 0) > 0 ? v.seasonId : null,
                    ep: (v.epid ?? 0) > 0 ? v.epid : null,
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
          more = data.hasMore != false && data.medias?.isNotEmpty == true;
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
          _checkAccount();
          final data = (await MemberHttp.likeArc(
            mid: account,
            page: page,
          )).data;
          _checkAccount();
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
          _checkAccount();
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
          final tail = history?.lastOrNull;
          more =
              tail != null &&
              (librarySearch.isNotEmpty ||
                  (tail.history.oid != null &&
                      tail.viewAt != null &&
                      (tail.history.oid != _max || tail.viewAt != _viewAt)));
          _max = tail?.history.oid;
          _viewAt = tail?.viewAt;
          _checkAccount();
          return [
            for (final v in history ?? const <HistoryItemModel>[])
              if (librarySearch.isNotEmpty ||
                  (v.history.business == 'live') == (tab == 8))
                ?TvItem.fromHistory(v),
          ];
        }
        if (tab == 1) {
          final state = TvLater.current, started = state.revision;
          final later = (await UserHttp.seeYouLater(
            page: page,
            keyword: librarySearch,
            asc: libraryOrder == 1,
            viewed: unfinished
                ? LaterViewType.unfinished.type
                : LaterViewType.all.type,
          )).data;
          _checkAccount();
          state.observe(
            (later.list ?? []).map((v) => v.aid),
            started: started,
            complete:
                page == 1 &&
                !customLibrary &&
                (later.list?.length ?? 0) < 20 &&
                (later.count ?? 0) <= (later.list?.length ?? 0),
          );
          more =
              (later.list?.length ?? 0) >= 20 &&
              (later.count == null ||
                  later.count! <= 0 ||
                  page * 20 < later.count!);
          return [
            for (final v in later.list ?? [])
              TvItem(
                v.title ?? '',
                by: v.owner?.name,
                published: v.pubdate,
                mid: v.owner?.mid,
                aid: v.aid,
                cover: v.pic,
                bvid: IdUtils.videoId(v.bvid, aid: v.aid),
                cid: v.cid,
                duration: v.duration,
                redirect: v.redirectUrl,
                progress: (v.progress ?? 0) > 0
                    ? v.progress! * 1000
                    : (v.progress == null ? null : 0),
                finished: v.progress == -1,
                badge: v.progress == -1 ? '已看完' : null,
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
              if (f.id > 0) TvItem.favoriteFolder(f),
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
            verificationScope: searchVerification,
            gaiaVtoken: searchVerification.take(),
            onSuccess: searchVerification.accepted,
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
            verificationScope: searchVerification,
            gaiaVtoken: searchVerification.take(),
            onSuccess: searchVerification.accepted,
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
            verificationScope: searchVerification,
            gaiaVtoken: searchVerification.take(),
            onSuccess: searchVerification.accepted,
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
            verificationScope: searchVerification,
            gaiaVtoken: searchVerification.take(),
            onSuccess: searchVerification.accepted,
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
          verificationScope: searchVerification,
          gaiaVtoken: searchVerification.take(),
          onSuccess: searchVerification.accepted,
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
        ? TvQueueKind.later
        : folder != null
        ? TvQueueKind.favorites
        : TvQueueKind.collection;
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
    final source = TvQueueSource(type, mediaId);
    return TvPlaylist(
      title,
      initial,
      source: source,
      load: tvQueueLoader(source),
      next: IdUtils.bv2av(initial.last.bvid),
    );
  }

  static List<String> get searchHistory {
    final raw = GStorage.setting.get('tvSearchHistory');
    if (raw is! List) return [];
    return raw
        .whereType<String>()
        .where((v) => v.trim().isNotEmpty)
        .toSet()
        .take(32)
        .toList();
  }

  /// History is device-wide. Search-based playlists also remember a query
  /// as a paging cursor. Forget just that cursor, never the videos, position,
  /// explicit pinned searches or a different search term.
  static Future<void> forgetSearch([String? word]) async {
    final box = GStorage.setting;
    final updated = <String, Object>{
      'tvSearchHistory': word == null
          ? <String>[]
          : (searchHistory
              ..removeWhere((entry) => entry.trim() == word.trim())),
    };
    final keyPattern = RegExp(r'^tv\.queue\.\d+$');
    for (final key in box.keys.whereType<String>().where(keyPattern.hasMatch)) {
      final value = box.get(key);
      if (value case {'source': {'kind': 'search', 'word': String query}}
          when word == null || query.trim() == word.trim()) {
        updated[key] = Map.of(value)
          ..remove('source')
          ..remove('next');
      }
    }
    await box.putAll(updated);
  }

  static void remember(String word) {
    if (!TvPrivacy.current.remember(Pref.recordSearchHistory)) return;
    final history = searchHistory
      ..remove(word)
      ..insert(0, word);
    GStorage.setting.put('tvSearchHistory', history.take(32).toList());
  }
}

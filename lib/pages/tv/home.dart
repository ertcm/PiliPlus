import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/pages/blacklist/uid_list.dart';
import 'package:PiliPlus/common/widgets/color_palette.dart';
import 'package:PiliPlus/pages/tv/later.dart';
import 'package:PiliPlus/pages/tv/color_wheel.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart' show ColorExtension;
import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/pages/tv/pictures.dart' show tvMediaUrl;
import 'package:PiliPlus/pages/tv/video_details.dart';

import 'dart:async';

import 'package:cached_network_image_ce/cached_network_image.dart'
    show CachedNetworkImageProvider;

import 'package:PiliPlus/models/common/video/subtitle_pref_type.dart';

import 'package:PiliPlus/pages/tv/maintenance.dart';
import 'package:PiliPlus/pages/tv/updates.dart';

import 'package:PiliPlus/pages/tv/interface_profile.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/play_info.dart';
import 'package:PiliPlus/pages/tv/verification.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';

import 'package:PiliPlus/pages/tv/saved_queue.dart';

import 'package:PiliPlus/pages/tv/search_board.dart';

import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/pages/tv/cinema_data.dart';
import 'package:PiliPlus/pages/tv/shelf.dart'
    show openShelf, TvShelf, ShelfBatch, ShelfEntry;

import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/pages/tv/cdn_probe.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart' show TvCommentReader;
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart'
    show CdnSelectDialog;
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';

import 'dart:math' as math;

import 'package:PiliPlus/models/common/follow_order_type.dart';

import 'package:PiliPlus/main.dart' show MyApp;
import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/models/common/super_chat_type.dart';
import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models/common/theme/theme_color_type.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:get/get.dart' show Get;
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart' show LoadingState;
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/hwdec_type.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/tv/account.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/search_filters.dart';
import 'package:PiliPlus/pages/tv/series.dart';
import 'package:PiliPlus/pages/tv/dynamic_actions.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicsDataModel;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/pages/tv/library_panel.dart';
import 'package:PiliPlus/pages/tv/local_network.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/live_guide.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/models/common/fav_order_type.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/pages/tv/series_logic.dart';
import 'package:PiliPlus/pages/tv/article.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/tv/shelf.dart' show readOnTv;
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/inbox.dart';
import 'package:PiliPlus/pages/tv/offline.dart';
import 'package:PiliPlus/pages/tv/dm_rules.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:PiliPlus/plugin/pl_player/utils/danmaku_options.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

part 'settings.dart';
part 'privacy.dart';
part 'recommendation.dart';
part 'library.dart';
part 'history.dart';
part 'network.dart';
part 'layout.dart';
part 'cinema.dart';
part 'showcase.dart';
part 'appearance.dart';

enum _Area { rail, tabs, filters, content }

// Cache list data and focus, never offscreen grids, images or focus trees.
// Pending requests continue to populate their original feed.
typedef _SavedPage = ({
  TvFeed feed,
  int index,
  int slide,
  double offset,
  TvFeed? parent,
  int parentIndex,
  double parentOffset,
});

// The new scroll position starts at the saved offset on its first frame.
// A jump after layout could flash row one and fire the pagination listener.
class _RailGrid extends ScrollController {
  _RailGrid() : super(keepScrollOffset: false);
  double start = 0;
  @override
  double get initialScrollOffset => start;
}

class TvHome extends StatefulWidget {
  const TvHome({super.key});
  @override
  State<TvHome> createState() => _TvHomeState();
}

class _TvHomeState extends State<TvHome> {
  late final _profileUpdates = GStorage.userInfo.watch(key: 'userInfoCache');
  Channel channel = Channel.home;
  int rail = Channel.home.index, cursor = 0, index = 0;
  int? _railFocus;
  int get _highlight => area == _Area.rail ? _railFocus ?? rail : rail;
  _Area area = _Area.content;
  String keyword = '';
  final searchBoard = GlobalKey<TvSearchBoardState>();
  TvSearchPosition searchPos = TvSearchPosition();
  void _returnToSearch() {
    keyword = '';
    area = _Area.content;
    _selectTab(1);
  }

  Future<List<String>> _suggest(String word) async {
    if (!Pref.searchSuggestion) return const [];
    final data = (await SearchHttp.searchSuggest(term: word)).data;
    return [
      for (final v in data.tag ?? [])
        if (v.term?.isNotEmpty == true) v.term!,
    ];
  }

  Widget _searchBoard() => TvSearchBoard(
    key: searchBoard,
    position: searchPos,
    active: area != _Area.rail && (!_custom || area == _Area.content),
    exit: () => setState(() => area = _custom ? _Area.tabs : _Area.rail),
    search: _search,
    input: _input,
    edit: _input,
    history: () => TvFeed.searchHistory,
    clear: (word) async {
      if (await tvConfirm(
        context,
        word == null ? '清空搜索历史' : '删除历史记录',
        word ?? '删除这台设备上全部搜索历史。',
        accept: '确认删除',
      )) {
        await TvFeed.forgetSearch(word);
      }
    },
    suggest: _suggest,
    trending: () async {
      final data = (await SearchHttp.searchTrending(
        limit: 30,
        needsTop: true,
      )).data;
      return {
        for (final v in data.list ?? [])
          if (v.keyword.isNotEmpty) v.keyword as String,
      }.toList();
    },
    discover: () async {
      if (!Pref.enableSearchRcmd) return [];
      final data = (await SearchHttp.searchRecommend()).data;
      return [
        for (final v in data.list ?? [])
          if (v.keyword.isNotEmpty) v.keyword,
      ];
    },
  );
  TvSearchFilters filters = const TvSearchFilters();
  int filterFocus = 0;
  List<TvSearchField> get fields => search && keyword.isNotEmpty
      ? TvSearchTab.values[tab].fields(keyword)
      : const [];
  TvFeed feed = TvFeed(Channel.home, 0);
  TvFeed? parent;
  late final StreamSubscription<TvHistoryChange> _watchChanges;
  TvFeed? _historyDirty;
  Timer? _historyTimer;
  bool _historySyncing = false, _front = false;
  int parentIndex = 0;
  double parentOffset = 0;
  final grid = _RailGrid();
  final _pages = <(int, int), _SavedPage>{};
  final _lastTab = <int, int>{};
  TvFeed? _renderedFeed;
  final _refreshing = <TvFeed>{};
  final _initialWaits = <TvFeed, Timer>{};
  bool get _slowStart => _initialWaits[feed]?.isActive == false;
  final tabScroll = ScrollController();
  final tabKeys = <int, GlobalKey>{};
  int customCursor = 0;
  DateTime? backAt;
  bool opening = false;
  int get tab => feed.tab;
  List<String> get labels => channel.tabs(keyword);
  bool get seriesShelf => channel == Channel.mine && (tab == 3 || tab == 4);
  bool get personal => channel == Channel.mine && (tab == 5 || tab == 6);
  bool get settings => channel == Channel.settings || personal;
  bool get search => channel == Channel.search;
  bool get dynamicFeed => channel == Channel.dynamicFeed;
  bool _commandTab(int i) =>
      !_custom && (search && i == 0 || dynamicFeed && i == 2);

  Future<void> _postDynamic() async {
    if (opening) return;
    final source = feed;
    _setOpening(true);
    try {
      if (await publishTvDynamic(context) && mounted && source == feed) {
        _selectTab(1);
      }
    } finally {
      if (mounted) _setOpening(false);
    }
  }

  bool get words => search && keyword.isEmpty;
  bool get posters =>
      channel == Channel.cinema ||
      (channel == Channel.mine && (tab == 3 || tab == 4)) ||
      (search && !words && (tab == 3 || tab == 4));
  int get columns => settings
      ? 1
      : words
      ? 3
      : posters
      ? tvPref('tv.filmCols', 5).clamp(3, 6)
      : dynamicFeed
      ? tvPref('tv.dynCols', 4).clamp(3, 6)
      : density;
  int get length => settings ? _settings.length : feed.items.length;
  double rowExtent = 0, gridStart = 0;
  int slide = 0;
  int get featured =>
      channel == Channel.home &&
          tab == 0 &&
          feed.items.length >= 6 &&
          GStorage.setting.get('tvShowcase', defaultValue: true) == true
      ? 5
      : 0;
  int get position => index - featured;
  bool get onFeature => index < featured;
  int get density => tvPref('tvColumns', 4).clamp(3, 5);

  @override
  void initState() {
    super.initState();
    bindTvUpdates(context);
    _watchChanges = TvHistoryWrites.shared.changes.listen(_historyChanged);
    _readAppearance();
    // Use the same disk cache with a synchronous, stable ImageProvider key.
    // Rebuilding the grid must not replay a fade or wait for a layout pass.
    TvCover.cached = (src) => CachedNetworkImageProvider(
      src,
      headers: const {
        'user-agent': BrowserUa.pc,
        'referer': '${HttpString.baseUrl}/',
      },
    );
    final startup = tvPref('tv.start', 1);
    rail = _channels.contains(startup) ? startup : Channel.home.index;
    channel = Channel.values[rail];
    if (channel == Channel.settings) area = _Area.tabs;
    cursor = search ? 1 : _tabs.first;
    if (_custom) _bindPage(cursor);
    feed = TvFeed(
      channel,
      _custom ? _customPages[cursor].$2 : cursor,
      keyword: keyword,
    );
    _load();
    grid.addListener(_nearEnd);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final wasFront = _front;
    _front = ModalRoute.isCurrentOf(context) == true;
    if (_front) _scheduleHistory();
    if (!wasFront && _front && feed.channel == Channel.mine && feed.tab == 1) {
      final source = feed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_validLibrary(source) && _front) _syncLater(source);
      });
    }
  }

  @override
  void dispose() {
    _watchChanges.cancel();
    for (final wait in _initialWaits.values) {
      wait.cancel();
    }
    _initialWaits.clear();
    _historyTimer?.cancel();
    unbindTvUpdates();
    grid.dispose();
    tabScroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (_renderedFeed != feed ||
        !grid.hasClients ||
        settings ||
        feed.busy ||
        feed.error != null ||
        feed.items.isEmpty ||
        !feed.more) {
      return;
    }
    // Scroll metrics can still describe the previous page while the D-pad
    // animation runs. Check the loaded rows against the actual viewport.
    final view = grid.position;
    final rows = ((feed.items.length - featured) / columns).ceil();
    final remaining =
        gridStart + rows * rowExtent - view.pixels - view.viewportDimension;
    if (remaining < rowExtent * 1.5) _load();
  }

  Future<void> _load({bool explicit = false}) async {
    if (words ||
        settings ||
        feed.busy ||
        _refreshing.contains(feed) ||
        !feed.more ||
        feed.loginRequired ||
        (!explicit && feed.filteredPage)) {
      return;
    }
    if (explicit && _searchBlocked) {
      await _verifySearch();
      return;
    }
    final loading = feed;
    final result = loading.load();
    if (loading.busy && loading.items.isEmpty) {
      _initialWaits[loading] = Timer(const Duration(seconds: 6), () {
        if (mounted && feed == loading && loading.busy) setState(() {});
      });
    }
    if (loading.items.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && feed == loading && loading.busy) setState(() {});
      });
    }
    try {
      await result;
    } finally {
      _initialWaits.remove(loading)?.cancel();
    }
    if (!mounted || feed != loading) return;
    setState(() {});
    if (explicit &&
        feed.error != null &&
        ModalRoute.isCurrentOf(context) == true) {
      SmartDialog.showToast('加载失败，按下键重试');
    }
  }

  // Only dormant lists live in the map. The rail remembers which tab to
  // resume, while every tab keeps its own pagination and focus.
  void _savePage() {
    if (feed.accountSession != Accounts.mainSession) {
      _pages.clear();
      _lastTab.clear();
      searchPos = TvSearchPosition();
    } else if (_historyDirty != feed &&
        !(_historySyncing && channel == Channel.mine && tab == 0)) {
      _pages[(rail, _activeTab)] = (
        feed: feed,
        index: index,
        slide: slide,
        offset: _renderedFeed == feed && grid.hasClients
            ? grid.offset
            : grid.start,
        parent: parent,
        parentIndex: parentIndex,
        parentOffset: parentOffset,
      );
    }
    _historyDirty = null;
    _historyTimer?.cancel();
  }

  bool _canRestore(int id, TvFeed saved) {
    if (!saved.currentAccount ||
        saved.accountSession != Accounts.mainSession ||
        (saved.channel == Channel.live &&
            !identical(saved.recommender, Accounts.get(.recommend))) ||
        !saved.currentSource) {
      return false;
    }
    if (!_custom) {
      return saved.channel == channel &&
          saved.tab == id &&
          (search
              ? id < channel.tabs(saved.keyword).length
              : _tabs.contains(id));
    }
    if (!_tabs.contains(id)) return false;
    final (destination, tab, _) = _customPages[id];
    return saved.channel == destination &&
        saved.tab == tab &&
        saved.keyword ==
            (id < _destinations.length
                ? ''
                : _pins[id - _destinations.length].$2);
  }

  bool _restorePage(int id) {
    final page = _pages.remove((rail, id));
    if (page == null || !_canRestore(id, page.feed)) return false;
    if (_custom) customCursor = id;
    cursor = id;
    feed = page.feed;
    channel = feed.channel;
    keyword = feed.keyword;
    filters = feed.filters;
    filterFocus = 0;
    parent = page.parent;
    parentIndex = page.parentIndex;
    parentOffset = page.parentOffset;
    index = page.index.clamp(0, math.max(0, length - 1));
    slide = page.slide.clamp(0, math.max(0, featured - 1));
    grid.start = page.offset;
    if (channel == Channel.mine && tab == 1) _syncLater(feed);
    return true;
  }

  // Returns true when this selects an existing feed. A first visit already
  // starts its own load, even when activated with the menu key.
  bool _selectChannel(int next, {bool enter = false, int? jumpTo}) {
    _cancelCard();
    _railFocus = null;
    var reused = true;
    if (rail != next || jumpTo != null) {
      _lastTab[rail] = _activeTab;
      _savePage();
      rail = next;
      channel = Channel.values[next];
      parent = null;
      keyword = '';
      filters = const TvSearchFilters();
      filterFocus = 0;
      final first = jumpTo ?? (search ? 1 : _tabs.first);
      final id = jumpTo ?? _lastTab[next] ?? first;
      reused = _restorePage(id);
      if (!reused && id != first) reused = _restorePage(first);
      if (!reused) _showPage(first);
    }
    // Enter settings through the category strip. Explicit shortcuts already
    // name a category and should take the user straight to its options.
    final focusTabs = channel == Channel.settings && jumpTo == null;
    setState(() {
      area = !enter
          ? _Area.rail
          : focusTabs
          ? _Area.tabs
          : _Area.content;
      cursor = words && !_custom ? 0 : _activeTab;
    });
    _showTab();
    return reused;
  }

  bool _switchTab(int id) {
    if (id == _activeTab) return true;
    _cancelCard();
    _savePage();
    if (!_restorePage(id)) {
      parent = null;
      _showPage(id);
      return false;
    }
    _rebuild();
    _showTab();
    return true;
  }

  void _activateTab(int id, {bool stay = false, bool down = false}) {
    final current = id == _activeTab;
    final reused = _switchTab(id);
    setState(() {
      cursor = _activeTab;
      if (!stay) area = down && _hasFilters ? _Area.filters : _Area.content;
    });
    if (reused && (stay || current && !down && !settings)) {
      _refreshColumn();
    } else if (!stay && (current || settings)) {
      _reveal();
    }
  }

  void _selectTab(
    int next, {
    TvItem? folder,
    int? watchStatus,
    String? librarySearch,
    int? libraryOrder,
    bool? unfinished,
    TvLiveArea? liveArea,
    TvLiveSort? liveSort,
    Map<String, String>? indexFilters,
    Map<String, String>? indexLabels,
  }) {
    _cancelCard();
    _pages.remove((rail, _custom ? customCursor : next));
    if (!_custom &&
        search &&
        (keyword != feed.keyword || filters != feed.filters)) {
      _pages.removeWhere((key, _) => key.$1 == rail);
    }
    final sameList =
        channel == feed.channel &&
        keyword == feed.keyword &&
        next == tab &&
        folder?.folder == feed.folder?.folder;
    grid.start = 0;
    _historyDirty = null;
    _historyTimer?.cancel();
    setState(() {
      cursor = _custom ? customCursor : next;
      index = slide = 0;
      gridStart = 0;
      if (area != _Area.filters) filterFocus = 0;
      feed = TvFeed(
        channel,
        next,
        keyword: keyword,
        folder: folder,
        librarySearch: librarySearch ?? (sameList ? feed.librarySearch : ''),
        libraryOrder: libraryOrder ?? (sameList ? feed.libraryOrder : 0),
        unfinished: unfinished ?? (sameList && feed.unfinished),
        liveGroups: sameList ? feed.liveGroups : const [],
        liveArea: liveArea ?? (sameList ? feed.liveArea : null),
        liveSort:
            liveSort ?? (sameList && liveArea == null ? feed.liveSort : null),
        filters: filters,
        indexFilters: indexFilters ?? (sameList ? feed.indexFilters : const {}),
        indexLabels: indexLabels ?? (sameList ? feed.indexLabels : const {}),
        watchStatus:
            watchStatus ??
            (channel == feed.channel && tab == next ? feed.watchStatus : 0),
      );
    });
    _showTab();
    _load();
  }

  bool _tabRevealPending = false;
  void _showTab() {
    if (_tabRevealPending) return;
    _tabRevealPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabRevealPending = false;
      if (!mounted || !tabScroll.hasClients) return;
      final ctx = tabKeys[cursor]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .45,
          duration:
              channel == Channel.settings ||
                  tabScroll.position.isScrollingNotifier.value
              ? Duration.zero
              : TvLook.motion(context, 140),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _goBack() {
    if (area == _Area.rail && _highlight != rail) {
      setState(() => _railFocus = null);
      return;
    }
    if (!_custom && search && area != _Area.rail) {
      if (words) {
        setState(() => area = _Area.rail);
      } else {
        _returnToSearch();
      }
      return;
    }
    if (_listSearch && area != _Area.rail) {
      _clearListSearch();
      return;
    }
    if (parent != null) {
      setState(() {
        feed = parent!;
        parent = null;
        index = parentIndex;
        area = _Area.content;
      });
      grid.start = parentOffset;
    } else if (area != _Area.rail && tvPref('tv.back', 0) == 1) {
      setState(() => area = _Area.rail);
    } else if (area == _Area.content && featured > 0 && !onFeature) {
      setState(() => index = slide);
      _reveal();
    } else if (area == _Area.content || area == _Area.filters) {
      setState(() {
        area = _Area.tabs;
        cursor = _activeTab;
      });
      _showTab();
    } else if (area == _Area.tabs) {
      if (!_custom && search && keyword.isNotEmpty) {
        keyword = '';
        _selectTab(1);
      } else {
        setState(() => area = _Area.rail);
      }
    } else if (_custom || channel != Channel.home) {
      _selectChannel(Channel.home.index);
    } else {
      final now = DateTime.now();
      if (backAt != null && now.difference(backAt!).inSeconds < 2) {
        SystemNavigator.pop();
      } else {
        backAt = now;
        SmartDialog.showToast('再按一次返回键退出');
      }
    }
  }

  void _setOpening(bool value) => setState(() => opening = value);

  void _activateRail(int target, {bool stay = false}) {
    final refresh = stay || target == rail && channel != Channel.settings;
    final reused = _selectChannel(target, enter: !stay);
    if (refresh && reused) _refreshColumn();
  }

  void _menuHold() {
    if (opening) return;
    if (_historyFocused) {
      _librarySearch();
    } else if (words && area != _Area.rail) {
      _input();
    } else if (!_custom && channel == Channel.cinema && area != _Area.rail) {
      _pickCinema(0);
    } else {
      _quickMenu();
    }
  }

  void _key(TvKey key) {
    if (_openingCard != null) {
      if (key == TvKey.ok || key == TvKey.play || key == TvKey.toggle) return;
      _cancelCard();
      if (key == TvKey.back) return;
    }
    if (key == TvKey.menu) {
      if (area == _Area.rail) {
        _activateRail(_highlight, stay: true);
      } else if (area == _Area.tabs && !_commandTab(cursor)) {
        _activateTab(cursor, stay: true);
      } else {
        _refreshColumn();
      }
      return;
    }
    if (words && area != _Area.rail && (!_custom || area == _Area.content)) {
      searchBoard.currentState?.key(key);
      return;
    }
    if (opening && (settings || _inLibrary) && key != TvKey.back) return;
    if (key == TvKey.back) {
      _goBack();
      return;
    }
    backAt = null;
    final dx = key == TvKey.left
        ? -1
        : key == TvKey.right
        ? 1
        : 0;
    final dy = key == TvKey.up
        ? -1
        : key == TvKey.down
        ? 1
        : 0;
    final ok = key == TvKey.ok || key == TvKey.play || key == TvKey.toggle;
    switch (area) {
      case _Area.rail:
        if (dy != 0) {
          final ids = _channels;
          setState(
            () => _railFocus =
                ids[(ids.indexOf(_highlight) + dy).clamp(0, ids.length - 1)],
          );
        }
        if (ok) _activateRail(_highlight);
        if (dx > 0) _selectChannel(rail, enter: true);
      case _Area.tabs:
        if (dx < 0 && cursor == _tabs.first) {
          setState(() => area = _Area.rail);
        } else if (dx != 0) {
          final next =
              _tabs[(_tabs.indexOf(cursor) + dx).clamp(0, _tabs.length - 1)];
          if (next == cursor) return;
          if (_commandTab(next) || !tvPref('tv.followFocus', true)) {
            setState(() => cursor = next);
            _showTab();
          } else if (next != _activeTab) {
            _switchTab(next);
          } else {
            setState(() => cursor = next);
          }
        } else if (ok && _commandTab(cursor)) {
          if (search) {
            _returnToSearch();
          } else {
            _postDynamic();
          }
        } else if (dy > 0 || ok) {
          _activateTab(_commandTab(cursor) ? _activeTab : cursor, down: dy > 0);
        }
      case _Area.filters:
        if (dy < 0) {
          setState(() => area = _Area.tabs);
          _showTab();
        } else if (dy > 0) {
          setState(() => area = _Area.content);
          _reveal();
        } else if (dx < 0 && filterFocus == 0) {
          setState(() => area = _Area.rail);
        } else if (dx != 0) {
          setState(
            () => filterFocus = (filterFocus + dx).clamp(0, _lastFilter),
          );
        } else if (ok) {
          _pickFilter(filterFocus);
        }
      case _Area.content:
        if (ok) {
          if (settings) {
            final options = _settings;
            if (options.isNotEmpty) {
              options[index.clamp(0, options.length - 1)].action();
            }
          } else if (feed.loginRequired) {
            _login();
          } else if (length > 0) {
            _open(feed.items[index]);
          } else if (feed.busy && _slowStart) {
            _refreshColumn();
          } else if (!feed.busy) {
            if (_searchBlocked) {
              _verifySearch();
            } else if (feed.filteredPage) {
              _load(explicit: true);
            } else if (_noListMatches) {
              _librarySearch();
            } else if (words && feed.error == null) {
              _input();
            } else {
              _selectTab(tab, folder: feed.folder); // Retain active filters.
            }
          }
          return;
        }
        if (onFeature && (dx != 0 || dy > 0)) {
          if (dy > 0) {
            setState(() => index = featured);
          } else if (dx < 0 && slide == 0) {
            setState(() => area = _Area.rail);
          } else {
            setState(() => index = slide = (slide + dx).clamp(0, featured - 1));
          }
          _reveal();
          return;
        }
        if (dy < 0 && !onFeature && featured > 0 && position < columns) {
          setState(() => index = slide);
          _reveal();
          return;
        }
        if (dy < 0 && position < columns) {
          if (parent != null) {
            _goBack();
            return;
          }
          setState(() {
            area = _hasFilters ? _Area.filters : _Area.tabs;
            if (filterFocus > _lastFilter) filterFocus = 0;
            cursor = _activeTab;
          });
          _showTab();
        } else if (dx < 0 && position % columns == 0) {
          if (parent != null) {
            _goBack();
            return;
          }
          setState(() => area = _Area.rail);
        } else {
          // Building a settings list also resolves all of its current values.
          final count = length;
          if (count == 0) return;
          if (dx > 0 && position % columns == columns - 1) return;
          if (dy > 0 &&
              position ~/ columns == (count - featured - 1) ~/ columns) {
            if (!settings) {
              _load(explicit: true);
            }
            return;
          }
          setState(
            () => index = (index + dx + dy * columns).clamp(0, count - 1),
          );
          _reveal();
          if (!settings && feed.error == null && count - index < columns * 3) {
            _load();
          }
        }
    }
  }

  void _reveal() {
    if (_renderedFeed != feed || !grid.hasClients) return;
    if (settings) {
      _revealSetting();
    } else if (onFeature || (featured > 0 && position < columns)) {
      tvRevealOffset(grid, onFeature ? 0 : gridStart - 34, ms: 230);
    } else {
      revealRow(
        grid,
        position ~/ columns,
        rowExtent,
        padding: 8,
        start: gridStart,
      );
    }
  }

  // A refresh can finish on a different tab. Only replace the list that
  // initiated it, whether it is still visible or has since been saved.
  Future<void> _refreshKeepingList(TvFeed source) async {
    if (!_refreshing.add(source)) return;
    final target = (rail, _activeTab);
    final recommendations = source.channel == Channel.home && source.tab == 0;
    final fresh = TvFeed(
      source.channel,
      source.tab,
      liveGroups: source.liveGroups,
      liveArea: source.liveArea,
      liveSort: source.liveSort,
      indexFilters: source.indexFilters,
      indexLabels: source.indexLabels,
    );
    _rebuild();
    try {
      await fresh.load();
      if (!mounted ||
          (feed != source && _pages[target]?.feed != source) ||
          !source.currentAccount ||
          !fresh.currentAccount ||
          !fresh.currentSource ||
          !identical(fresh.recommender, Accounts.get(.recommend))) {
        return;
      }
      if (fresh.error != null ||
          (source.channel != Channel.live && fresh.items.isEmpty)) {
        if (feed == source) {
          SmartDialog.showToast(
            recommendations ? '暂未获取新内容，已保留上次的推荐' : '刷新失败，已保留当前列表',
          );
        }
        return;
      }
      if (recommendations && Pref.enableSaveLastData) {
        final previous = tvOlderRecommendations(
          source.items,
          fresh.items,
          (e) => e.identity,
        );
        if (previous.isNotEmpty && Pref.savedRcmdTip) {
          fresh.previousStart = fresh.items.length;
        }
        fresh.items.addAll(previous);
      }
      if (feed == source) {
        if (_renderedFeed == source && grid.hasClients && grid.offset != 0) {
          grid.jumpTo(0);
        }
        grid.start = gridStart = 0;
        index = slide = 0;
        feed = fresh;
      } else {
        _pages[target] = (
          feed: fresh,
          index: 0,
          slide: 0,
          offset: 0.0,
          parent: null,
          parentIndex: 0,
          parentOffset: 0.0,
        );
      }
    } finally {
      _refreshing.remove(source);
      if (mounted && (feed == source || feed == fresh)) _rebuild();
    }
  }

  Future<void> _refreshColumn() async {
    if (opening || feed.busy && feed.items.isEmpty && !_slowStart) return;
    if (words) {
      final board = searchBoard.currentState;
      if (board == null) {
        searchPos.invalidate();
      } else {
        board.refresh();
      }
      return;
    }
    if (settings) {
      _readAppearance();
      _refreshOptions();
      SmartDialog.showToast('已刷新当前页面');
      return;
    }
    // Keep a usable page while a public feed refreshes. Only the recommendation
    // preference controls whether older items are appended after success.
    final keep =
        channel == Channel.live ||
        channel == Channel.home ||
        channel == Channel.zone ||
        channel == Channel.cinema;
    if (keep &&
        feed.items.isNotEmpty &&
        feed.currentAccount &&
        feed.currentSource &&
        identical(feed.recommender, Accounts.get(.recommend))) {
      await _refreshKeepingList(feed);
    } else {
      _selectTab(tab, folder: feed.folder);
    }
  }

  void _previousRecommendations() {
    final start = feed.previousStart;
    if (start == null || start >= feed.items.length) return;
    setState(() {
      area = _Area.content;
      index = start;
      if (start < featured) slide = start;
    });
    _reveal();
  }

  bool get _searchBlocked =>
      search &&
      feed.error != null &&
      TvVerification.forSearch(feed.searchVerification) != null;
  Future<void> _verifySearch() async {
    final source = feed;
    final pending = TvVerification.forSearch(source.searchVerification);
    if (pending == null || source.busy || opening) return;
    _setOpening(true);
    try {
      if (await TvVerification.verify(context, challenge: pending) &&
          mounted &&
          source == feed &&
          source.accountSession == Accounts.mainSession &&
          ModalRoute.isCurrentOf(context) != false) {
        await _load(explicit: true);
      }
    } finally {
      if (mounted) _setOpening(false);
    }
  }

  void _resetSearch() {
    keyword = '';
    filters = const TvSearchFilters();
    searchPos = TvSearchPosition();
    _pages.removeWhere((_, page) => page.feed.channel == Channel.search);
    if (search) {
      area = _Area.content;
      _selectTab(1);
    } else {
      setState(() {});
    }
  }

  void _rebuild() => setState(() {});

  void _refreshOptions() {
    if (!mounted || !settings) return;
    setState(() => index = index.clamp(0, math.max(0, _settings.length - 1)));
    _showTab();
    // Applying a new scale can shrink the viewport without changing index.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && settings && area == _Area.content) _reveal();
    });
  }

  Future<void> _login() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const TvLogin()),
    );
    if (mounted && Accounts.main.isLogin) {
      if (settings) {
        _refreshOptions();
      } else {
        _selectTab(tab);
      }
    }
  }

  Future<void> _input([String? initial]) async {
    final word = await tvInput(
      context,
      '搜索',
      initial: initial ?? (words ? searchPos.query : keyword),
      hint: '输入关键词或 BV 号',
      search: true,
      suggest: _suggest,
    );
    if (mounted && word != null && word.trim().isNotEmpty) _search(word.trim());
  }

  bool get _liveChannels => channel == Channel.live && tab == 2;
  bool get _hasFilters =>
      channel == Channel.cinema || fields.isNotEmpty || _liveChannels;
  int get _lastFilter => channel == Channel.cinema
      ? _filmBarItems.length - 1
      : _liveChannels
      ? (feed.liveSorts.length > 1 ? 1 : 0)
      : fields.length;

  Future<void> _liveFilter(int i) async {
    final source = feed;
    if (source.liveGroups.isEmpty) {
      if (!source.busy) _selectTab(tab);
      return;
    }
    if (i == 0) {
      final next = await showDialog<TvLiveArea>(
        context: context,
        builder: (_) =>
            TvLiveGuide(groups: source.liveGroups, current: source.liveArea),
      );
      if (!mounted || source != feed || next == null) return;
      area = _Area.content;
      if (next == source.liveArea && source.error == null) {
        setState(() {});
        _reveal();
      } else {
        _selectTab(tab, liveArea: next);
      }
    } else {
      final list = source.liveSorts;
      final next = await chooseTv(context, '排序', [
        for (final s in list) s.name,
      ], initial: list.indexWhere((s) => s == source.liveSort));
      if (!mounted || next == null || source != feed) return;
      area = _Area.content;
      _selectTab(tab, liveSort: list[next]);
    }
  }

  Widget _liveBar() {
    final active = feed.liveArea;
    final label = active == null
        ? '选择分区'
        : '${active.group}  /  ${active.name}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 0, 12),
      child: Row(
        children: [
          TvButton(
            label,
            focused: area == _Area.filters && filterFocus == 0,
            icon: Icons.grid_view_rounded,
            selected: true,
            onTap: () => _liveFilter(0),
          ),
          const SizedBox(width: 12),
          if (feed.liveSorts.length > 1)
            TvButton(
              feed.liveSort?.name ?? '排序',
              focused: area == _Area.filters && filterFocus == 1,
              icon: Icons.sort_rounded,
              onTap: () => _liveFilter(1),
            ),
          const SizedBox(width: 18),
          Flexible(
            child: Text(
              '长按菜单键编辑我的分区',
              style: TextStyle(fontSize: 14, color: TvLook.hint),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickFilter(int i) async {
    if (channel == Channel.cinema) return _pickCinema(i);
    if (_liveChannels) return _liveFilter(i);
    if (fields.isEmpty) return;
    setState(() {
      filterFocus = i;
      area = _Area.filters;
    });
    if (i == fields.length) {
      filters = filters.reset(fields);
      filterFocus = 0;
    } else {
      final field = fields[i];
      final current = filters.value(field);
      final result = await chooseTv(
        context,
        field.title,
        field.labels,
        initial: current,
      );
      if (!mounted || result == null || result == current) return;
      filters = filters.select(field, result);
    }
    _selectTab(tab);
  }

  void _search(String word) {
    if (_custom) _selectChannel(Channel.search.index, enter: true);
    filters = const TvSearchFilters();
    searchPos
      ..query = word
      ..middle = 0;
    keyword = word;
    TvFeed.remember(word);
    area = _Area.content;
    _selectTab(1);
  }

  bool _detailsFirst(TvItem item) =>
      item.queueEntry != null &&
      (channel == Channel.home ? _homeDetails : tvPref('tv.detail', false));

  Future<void> _open(TvItem item, {bool direct = false}) async {
    if (_openingCard != null) _cancelCard();
    if (opening) return;
    if (item.profile case final mid?) {
      await openTvMember(context, mid);
      return;
    }
    if (item.article case final id?) {
      await openTvArticle(context, id, item.title, item.mid);
      return;
    }
    if (item.post != null) {
      final source = feed;
      await showTvDynamic(
        context,
        item.post!,
        refresh: () {
          if (mounted && source == feed) _selectTab(tab);
        },
      );
      return;
    }
    if (item.keyword != null) {
      _search(item.keyword!);
      return;
    }
    if (item.folder != null) {
      parent = feed;
      parentIndex = index;
      parentOffset = grid.offset;
      _selectTab(tab, folder: item);
      return;
    }
    if (!direct && _detailsFirst(item)) {
      await _details(item);
      return;
    }
    if (item.room != null) {
      if (item.badge == '未开播') {
        SmartDialog.showToast('直播未开播');
        return;
      }
      PageUtils.toLiveRoom(item.room);
      return;
    }
    final redirect = item.redirect;
    final destination = redirect != null ? PageUtils.pgcTarget(redirect) : null;
    if ((item.season ?? 0) > 0 || (item.ep ?? 0) > 0 || destination != null) {
      await _resolveCard((current) async {
        final season = (item.season ?? 0) > 0
            ? item.season
            : destination?.season;
        final ep = (item.ep ?? 0) > 0 ? item.ep : destination?.episode;
        if (item.course || redirect?.contains('/cheese/') == true) {
          await PageUtils.viewPugv(
            seasonId: season,
            epId: ep,
            aid: item.course ? item.aid : null,
            progress: item.autoProgress,
            current: current,
          );
        } else {
          await PageUtils.viewPgc(
            seasonId: season,
            epId: ep,
            progress: item.autoProgress,
            current: current,
          );
        }
      });
      return;
    }
    final bvid = IdUtils.videoId(item.bvid, aid: item.aid);
    if (bvid == null) {
      SmartDialog.showToast('该内容暂时不能播放');
      return;
    }
    await _resolveCard((current) async {
      final cid = (item.cid ?? 0) > 0
          ? item.cid
          : await SearchHttp.ab2c(bvid: bvid, part: item.partNumber);
      if (!current()) return;
      if (cid == null || cid <= 0) {
        SmartDialog.showToast('没有获取到视频分集，请重试');
        return;
      }
      await PageUtils.toVideoPage(
        bvid: bvid,
        cid: cid,
        title: item.title,
        cover: item.cover,
        progress: item.autoProgress,
      );
    });
  }

  // Navigating away while resolving a CID or season cancels the pending jump.
  // A delayed response must never open the old video over the new selection.
  Object? _openingCard;

  void _cancelCard() {
    if (_openingCard == null) return;
    _openingCard = null;
    _setOpening(false);
  }

  Future<void> _resolveCard(
    Future<void> Function(bool Function() current) resolve,
  ) async {
    if (opening) return;
    final token = _openingCard = Object();
    final source = feed;
    bool current() =>
        mounted &&
        token == _openingCard &&
        feed == source &&
        source.accountSession == Accounts.mainSession &&
        ModalRoute.isCurrentOf(context) == true;
    _setOpening(true);
    try {
      await resolve(current);
    } catch (_) {
      if (current()) SmartDialog.showToast('打开失败，请稍后重试');
    } finally {
      if (mounted && token == _openingCard) _cancelCard();
    }
  }

  List<String> _queueActions(TvItem item) =>
      feed.supportsPlaylist && item.queueEntry != null
      ? ['播放全部', '继续播放', '倒序播放']
      : const [];

  Future<void> _startQueue(TvItem item, String choice) async {
    if (opening) return;
    final source = feed;
    await _resolveCard((current) async {
      var queue = source.playlistFor(item);
      if (choice == '倒序播放') queue = await queue.flipped();
      if (!current()) return;
      final start = choice == '继续播放'
          ? item.queueEntry
          : queue.entries.firstOrNull;
      if (start == null) {
        SmartDialog.showToast('没有可以播放的视频');
        return;
      }
      final cid = start.cid ?? await SearchHttp.ab2c(bvid: start.bvid);
      if (!current()) return;
      if (cid == null || cid <= 0) {
        SmartDialog.showToast('视频不可用，请选择其它条目继续播放');
        return;
      }
      await PageUtils.toVideoPage(
        bvid: start.bvid,
        cid: cid,
        title: start.title,
        cover: start.cover,
        progress: choice == '继续播放' ? start.progress : null,
        extraArguments: {'tvPlaylist': queue},
      );
    });
  }

  Future<void> _filterSeries() async {
    final choice = await chooseTv(
      context,
      labels[tab],
      tvWatchStates,
      initial: feed.watchStatus,
    );
    if (mounted && choice != null && choice != feed.watchStatus) {
      _selectTab(tab, watchStatus: choice);
    }
  }

  Future<void> _series(TvItem item) async {
    if (opening || !item.hasSeries) return;
    if (!Accounts.main.isLogin) {
      if (await chooseTv(context, '登录后可管理${item.series}', ['返回', '登录']) == 1 &&
          mounted) {
        await _login();
      }
      return;
    }
    final source = feed;
    setState(() => opening = true);
    try {
      final updated = await manageTvSeries(
        context,
        item.season!,
        item.title,
        item.series!,
      );
      if (mounted && updated != null && feed == source && seriesShelf) {
        _selectTab(tab);
      }
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> _details(TvItem item) async {
    if (opening || item.queueEntry == null) return;
    final source = feed;
    final more = await openTvVideoDetails(context, item, cardActions: true);
    if (more == true && mounted && source == feed) {
      await _actions(item, fromDetails: true);
    }
  }

  Future<void> _addLater(TvItem item) async {
    if (!Accounts.main.isLogin) {
      await _login();
      return;
    }
    final video = IdUtils.videoId(item.bvid, aid: item.aid);
    if (video == null) return;
    await tvChangeLater(
      context,
      aid: IdUtils.bv2av(video),
      title: item.title,
      remove: false,
    );
  }

  bool _canDismiss(TvItem item) =>
      channel == Channel.home && tab == 0 && item.bvid != null;
  Future<void> _dismissVideo(TvItem item) => tvGuard(() async {
    final source = feed, model = item.feedback;
    final reasons = <(String, int, bool)>[];
    if (!TvPrivacy.active &&
        source.recommender.isLogin &&
        model?.param != null &&
        model?.goto != null &&
        source.recommender.accessKey?.isNotEmpty == true) {
      for (final r in model!.threePoint?.dislikeReasons ?? const []) {
        if (r.id != null && r.name != null) {
          reasons.add((r.name!, r.id!, false));
        }
      }
      for (final r in model.threePoint?.feedbacks ?? const []) {
        if (r.id != null && r.name != null) reasons.add((r.name!, r.id!, true));
      }
    }
    final choice = await chooseTv(context, '不感兴趣', [
      '本次使用期间隐藏这条推荐',
      for (final reason in reasons) '反馈给 B 站    ${reason.$1}',
    ]);
    if (!mounted ||
        choice == null ||
        source != feed ||
        !source.currentAccount) {
      return;
    }
    if (choice > 0) {
      final reason = reasons[choice - 1];
      final res = await VideoHttp.feedDislike(
        id: model!.param!,
        goto: model.goto!,
        reasonId: reason.$3 ? null : reason.$2,
        feedbackId: reason.$3 ? reason.$2 : null,
      );
      if (!res.isSuccess) {
        await res.toast();
        return;
      }
    }
    if (!mounted || source != feed || !source.currentAccount) return;
    source.dismissed.add(item.identity);
    setState(() {
      source.items.remove(item);
      index = index.clamp(0, math.max(0, source.items.length - 1));
      slide = slide.clamp(0, math.max(0, featured - 1));
    });
    if (source.items.length < 8) _load();
    SmartDialog.showToast(choice == 0 ? '已在本次使用期间隐藏' : '已提交反馈');
  });

  // History reserves Menu for search. Long OK on its tab still exposes
  // list tools when a card's long OK has been remapped to a direct action.
  String get _moreHold => tvPref('tv.holdCard', 0) == 0 ? '长按确认' : '长按菜单';

  void _longCard(TvItem v) {
    switch (tvPref('tv.holdCard', 0)) {
      case 1 when (v.mid ?? 0) > 0:
        openTvMember(context, v.mid!);
      case 2:
        _open(v, direct: true);
      case 3 when v.queueEntry != null:
        _details(v);
      case 4
          when v.queueEntry != null && !(channel == Channel.mine && tab == 1):
        _addLater(v);
      case 5 when _canDismiss(v):
        _dismissVideo(v);
      default:
        _actions(v);
    }
  }

  Future<void> _actions(TvItem item, {bool fromDetails = false}) async {
    final source = feed;
    final later = channel == Channel.mine && tab == 1;
    final candidate = IdUtils.videoId(item.bvid, aid: item.aid);
    final laterId = candidate == null ? null : IdUtils.bv2av(candidate);
    final inLater = TvLater.current[laterId] == true;
    final remove = item.historyKey != null
        ? '删除记录'
        : later && item.aid != null
        ? '移出稍后再看'
        : item.favResource != null
        ? '从此收藏夹移除'
        : null;
    final library = {..._libraryActions(item), ..._historyActions(item)};
    final options = [
      item.folder != null
          ? '打开收藏夹'
          : item.article != null
          ? '阅读专栏'
          : '播放',
      if (!fromDetails && item.queueEntry != null) '查看详情',
      ...library.keys,
      ..._queueActions(item),
      if (item.hasSeries) item.series!,
      if (seriesShelf) '筛选',
      if (!later && item.queueEntry != null) inLater ? '移出稍后再看' : '加入稍后再看',
      if (_canDismiss(item)) '不感兴趣',
      if ((item.mid ?? 0) > 0) '查看主页',
      ?remove,
    ];
    final i = await chooseTv(context, item.title, options);
    if (!mounted || i == null || source != feed) return;
    final action = library[options[i]];
    if (action != null) {
      await action();
      return;
    }
    switch (options[i]) {
      case '查看详情':
        await _details(item);
      case '打开收藏夹' || '阅读专栏' || '播放':
        await _open(item, direct: true);
      case '播放全部' || '继续播放' || '倒序播放':
        await _startQueue(item, options[i]);
      case '追番' || '追剧':
        await _series(item);
      case '筛选':
        await _filterSeries();
      case '查看主页':
        await openTvMember(context, item.mid!);
      case '加入稍后再看':
        if (source.accountSession == Accounts.mainSession) {
          await _addLater(item);
        }
      case '移出稍后再看':
        if (laterId == null || source.accountSession != Accounts.mainSession) {
          return;
        }
        if (await tvChangeLater(
              context,
              aid: laterId,
              title: item.title,
              remove: true,
              current: () => source == feed,
            ) &&
            later &&
            _validLibrary(source)) {
          _syncLater(source);
        }
      case '不感兴趣':
        await _dismissVideo(item);
      default:
        if (remove == null ||
            await chooseTv(context, '确定$remove？', ['取消', '确认移除']) != 1 ||
            !mounted) {
          return;
        }
        if (source != feed ||
            item.historyKey == null && !_validLibrary(source)) {
          SmartDialog.showToast('列表或账号已切换，请刷新');
          return;
        }
        try {
          final LoadingState<void> result;
          if (item.historyKey != null) {
            if (source != feed ||
                !source.currentAccount ||
                !source.historyOwner.isLogin) {
              SmartDialog.showToast('观看记录账号已切换，请刷新');
              return;
            }
            result = await UserHttp.delHistory(
              item.historyKey!,
              account: source.historyOwner,
            );
          } else {
            result = await FavHttp.favVideo(
              resources: item.favResource!,
              delIds: source.folder!.folder.toString(),
            );
          }
          if (!result.isSuccess) {
            await result.toast();
            return;
          }
          if (mounted && source == feed && source.currentAccount) {
            setState(() {
              if (item.historyKey != null) {
                feed.items.removeWhere(
                  (entry) => entry.historyKey == item.historyKey,
                );
              } else {
                feed.items.remove(item);
              }
              if (item.historyKey != null) {
                // Search uses page numbers. Re-read the overlap after a removal.
                feed.accountForRemoval([item.historyKey!]);
              }
              if (item.historyKey == null && item.favResource != null) {
                feed.accountForRemoval([item.favResource!]);
              }
              index = index.clamp(0, math.max(0, feed.items.length - 1));
            });
            if (length - index < columns * 3 && feed.more) _load();
            _reveal();
          }
        } catch (_) {
          SmartDialog.showToast('未能移除，请稍后再试');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Multiple D-pad events can arrive before the new grid is laid out.
    _renderedFeed = feed;
    return Remote(
      onKey: _key,
      onMenuHold: _menuHold,
      onHold: words && area != _Area.rail && (!_custom || area == _Area.content)
          ? () => searchBoard.currentState?.hold()
          : area == _Area.tabs && _historyFocused
          ? _quickMenu
          : area == _Area.content &&
                !settings &&
                feed.items.isNotEmpty &&
                feed.items[index].hasActions
          ? () => _longCard(feed.items[index])
          : area == _Area.content &&
                channel == Channel.mine &&
                !feed.loginRequired &&
                feed.items.isEmpty &&
                (_historyList || _inLibrary)
          ? _quickMenu
          : null,

      child: TvBackdrop(
        child: SafeArea(
          left: tvPref('tv.safe', false) || !tvPref('tv.full', true),
          right: tvPref('tv.safe', false) || !tvPref('tv.full', true),
          top: tvPref('tv.safe', false) || !tvPref('tv.full', true),
          bottom: tvPref('tv.safe', false) || !tvPref('tv.full', true),
          child: TvStage(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    tvPref('tv.collapse', true) ? 83 : 197,
                    0,
                    24,
                    0,
                  ),
                  child: Column(
                    children: [
                      _header(),
                      if (channel == Channel.cinema) _cinemaBar(),
                      if (_liveChannels) _liveBar(),
                      if (fields.isNotEmpty)
                        TvSearchBar(
                          fields: fields,
                          filters: filters,
                          focus: area == _Area.filters ? filterFocus : null,
                          onSelect: _pickFilter,
                        ),
                      Expanded(
                        key: channel == Channel.live
                            ? ValueKey((rail, tab))
                            : ObjectKey(feed),
                        child: words
                            ? _searchBoard()
                            : settings
                            ? _settingsView()
                            : _content(),
                      ),
                    ],
                  ),
                ),
                if (area == _Area.rail)
                  GestureDetector(
                    onTap: () => _selectChannel(rail, enter: true),
                    child: const ColoredBox(color: Color(0x64000000)),
                  ),
                Align(alignment: Alignment.centerLeft, child: _rail()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get ifLoggedInLabel => !Accounts.main.isLogin
      ? '游客模式'
      : Accounts.main.mid == Pref.userInfoCache?.mid
      ? Pref.userInfoCache?.uname ?? '已登录'
      : 'UID ${Accounts.main.mid}';

  Widget _header() {
    final accent = tvLabelAccent(context);
    return SizedBox(
      height: 68,
      child: Row(
        children: [
          const SizedBox(width: 7),
          if (tvPref('tv.collapse', true)) ...[
            Opacity(
              opacity: area == _Area.rail ? 0 : 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 151),
                child: const FittedBox(fit: BoxFit.scaleDown, child: TvBrand()),
              ),
            ),
            Container(
              width: 1,
              height: 21,
              margin: const EdgeInsets.symmetric(horizontal: 20),
              color: Colors.white24,
            ),
          ],
          if (words && !_custom)
            const Expanded(
              child: Text(
                '搜索',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
            )
          else if (feed.folder != null)
            Expanded(
              child: GestureDetector(
                onTap: _goBack,
                child: Text(
                  '‹   ${feed.folder!.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) {
                  // Materialize custom tabs once, including potentially long pinned queries.
                  final pages = _custom ? _customPages : null;
                  final names = pages == null
                      ? labels
                      : [for (final page in pages) page.$3];
                  final order = pages == null
                      ? _tabOrder(channel)
                      : _order('tv.pages', pages.length);
                  return _TabViewport(
                    controller: tabScroll,
                    onResize: _showTab,
                    child: SingleChildScrollView(
                      controller: tabScroll,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final i in order)
                            Padding(
                              key: tabKeys.putIfAbsent(i, GlobalKey.new),
                              padding: EdgeInsets.only(right: search ? 3 : 8),
                              child: _NavigationTab(
                                names[i],
                                maxWidth: math.min(
                                  300,
                                  math.max(100, box.maxWidth - 54),
                                ),
                                active:
                                    _activeTab == i &&
                                    !(_commandTab(i) && search),
                                focus: area == _Area.tabs && cursor == i,
                                search: !_custom && search && i == 0,
                                compact: search && keyword.isNotEmpty,
                                onTap: () {
                                  if (_commandTab(i)) {
                                    if (search) {
                                      _returnToSearch();
                                    } else {
                                      _postDynamic();
                                    }
                                    return;
                                  }
                                  _activateTab(i);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(width: 10),
          if (channel == Channel.mine &&
              !feed.loginRequired &&
              (_historyList || _inLibrary))
            _libraryStatus(accent)
          else if (area == _Area.content &&
              !settings &&
              feed.supportsPlaylist &&
              feed.items.isNotEmpty &&
              feed.items[index].queueEntry != null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Text(
                '$_moreHold · 播放全部',
                style: TextStyle(color: TvLook.hint, fontSize: 13),
              ),
            ),
          if (seriesShelf && Accounts.main.isLogin)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '长按菜单筛选 · ${tvWatchStates[feed.watchStatus]}',
                style: TextStyle(color: accent, fontSize: 13),
              ),
            )
          else if (area == _Area.content &&
              !settings &&
              feed.items.isNotEmpty &&
              feed.items[index].hasSeries &&
              !_listSearch &&
              !_inLibrary &&
              channel != Channel.mine)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '$_moreHold · ${feed.items[index].series}',
                style: TextStyle(color: TvLook.hint, fontSize: 13),
              ),
            ),
          if (feed.items.isNotEmpty &&
              (feed.error != null || feed.filteredPage) &&
              !feed.busy)
            GestureDetector(
              onTap: () => _load(explicit: true),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  _searchBlocked
                      ? '需要验证 · ↓ 开始'
                      : feed.filteredPage
                      ? '暂无新内容 · ↓ 继续'
                      : '加载失败 · ↓ 重试',
                  style: TextStyle(color: accent, fontSize: 13),
                ),
              ),
            ),
          if (_refreshing.contains(feed) ||
              feed.busy && feed.items.isNotEmpty ||
              opening && ModalRoute.of(context)!.isCurrent)
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(color: accent, strokeWidth: 2),
            ),
          if (!_custom && search && keyword.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxWidth: 118),
              margin: const EdgeInsets.only(left: 10),
              child: Text(
                '“$keyword”',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: accent, fontSize: 14),
              ),
            ),
          if (TvPrivacy.active)
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Tooltip(
                message: '无痕模式 · ${TvPrivacy.current.label}',
                child: Icon(
                  Icons.visibility_off_outlined,
                  size: 20,
                  color: accent,
                ),
              ),
            ),
          const SizedBox(width: 14),
          const TvSystemClock(
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 7),
        ],
      ),
    );
  }

  Widget _rail() {
    final focused = area == _Area.rail;
    final open = focused || !tvPref('tv.collapse', true);
    final accent = tvAccent(context);
    return AnimatedContainer(
      width: open ? 181 : 65,
      duration: TvLook.motion(context, 170),
      curve: Curves.easeOutCubic,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: TvLook.mode != 0
            ? TvLook.card
            : open
            ? const Color(0xff11151d)
            : const Color(0x7206080d),
        border: const Border(right: BorderSide(color: Color(0x11ffffff))),
      ),
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: 180,
        maxWidth: 180,
        child: Column(
          children: [
            SizedBox(
              height: 68,
              child: Row(
                children: [
                  StreamBuilder(
                    stream: _profileUpdates,
                    builder: (context, _) {
                      final account = Accounts.main;
                      final profile = Pref.userInfoCache;
                      return TvRailIdentity(
                        face: account.isLogin && account.mid == profile?.mid
                            ? tvMediaUrl(profile?.face)
                            : null,
                        onTap: () =>
                            _selectChannel(Channel.mine.index, enter: true),
                      );
                    },
                  ),
                  if (open)
                    const Flexible(
                      child: FittedBox(fit: BoxFit.scaleDown, child: TvBrand()),
                    ),
                ],
              ),
            ),
            for (final (i, ch) in [
              for (final id in _channels) (id, Channel.values[id]),
            ]) ...[
              if (ch == Channel.settings) const Spacer(),
              Expanded(
                flex: 4,
                child: Center(
                  child: GestureDetector(
                    onTap: () => _activateRail(i),
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      children: [
                        const SizedBox(width: 11),
                        AnimatedContainer(
                          duration: TvLook.motion(context, 140),
                          height: 42,
                          width: open ? 158 : 43,
                          decoration: BoxDecoration(
                            color: focused && _highlight == i
                                ? accent
                                : rail == i
                                ? accent.withValues(alpha: .16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: 158,
                            maxWidth: 158,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 43,
                                  child: Icon(
                                    ch.icon,
                                    size: 23,
                                    color: _highlight == i
                                        ? (focused
                                              ? ink
                                              : tvLabelAccent(context))
                                        : TvLook.hint,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Text(
                                  ch.title,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: _highlight == i && focused
                                        ? ink
                                        : TvLook.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 13),
          ],
        ),
      ),
    );
  }

  Widget _content() {
    if (length == 0) {
      if (feed.busy) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: tvAccent(context)),
              if (_slowStart) ...[
                const SizedBox(height: 18),
                Text(
                  '加载时间较长，可以先切换栏目，或按菜单键重试',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: TvLook.hint, fontSize: 16),
                ),
                const SizedBox(height: 16),
                TvButton(
                  '重新加载',
                  focused: area == _Area.content,
                  onTap: _refreshColumn,
                ),
              ],
            ],
          ),
        );
      }
      final locked = feed.loginRequired;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              locked
                  ? Icons.qr_code_rounded
                  : _noListMatches
                  ? Icons.search_off_rounded
                  : Icons.video_library_outlined,
              size: 58,
              color: TvLook.hint,
            ),
            const SizedBox(height: 17),
            Text(
              locked
                  ? '登录后查看${labels[tab]}'
                  : _noListMatches
                  ? '没有找到匹配的内容，按返回键清除搜索'
                  : feed.filteredPage
                  ? '这几页没有匹配的内容'
                  : feed.error ??
                        (channel == Channel.home && tab == 0
                            ? '没有匹配的推荐，请刷新或检查推荐流设置'
                            : '这里暂时没有内容'),
              textAlign: TextAlign.center,
              style: TextStyle(color: TvLook.hint, fontSize: 17),
            ),
            const SizedBox(height: 22),
            TvButton(
              locked
                  ? '登录'
                  : words && feed.error == null
                  ? '输入关键词'
                  : _noListMatches
                  ? '重新搜索'
                  : _searchBlocked
                  ? '开始验证'
                  : feed.filteredPage
                  ? '继续加载'
                  : '重新加载',
              focused: area == _Area.content,
              onTap: () {
                area = _Area.content;
                _key(.ok);
              },
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (_, constraints) {
        final count = featured;
        final width =
            (constraints.maxWidth - 16 - (columns - 1) * 17) / columns;
        rowExtent = words
            ? 59
            : (posters ? width * 1.32 : width * 9 / 16) + 29 + 54 * TvLook.font;
        final fit = tvShowcaseFit(constraints.maxHeight, width);
        final height = fit.height;
        gridStart = count == 0 ? 0 : height + 49;
        return CustomScrollView(
          controller: grid,
          slivers: [
            if (count > 0)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: gridStart,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        child: SizedBox(
                          height: height,
                          child: _Showcase(
                            item: feed.items[slide],
                            moreHold: _moreHold,
                            detailsFirst: _detailsFirst(feed.items[slide]),
                            count: count,
                            slide: slide,
                            focused: area == _Area.content && onFeature,
                            onOpen: () {
                              setState(() {
                                index = slide;
                                area = _Area.content;
                              });
                              _open(feed.items[slide]);
                            },
                            onActions: () => _longCard(feed.items[slide]),
                            onSelect: (i) {
                              setState(() {
                                index = slide = i;
                                area = _Area.content;
                              });
                              _reveal();
                            },
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 11, 8, 0),
                          child: Row(
                            children: [
                              const Text(
                                '为你推荐',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.swap_horiz_rounded,
                                color: tvAccent(context),
                                size: 17,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                onFeature
                                    ? '左右切换精选    ·    下键浏览视频'
                                    : '$_moreHold查看更多操作',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: TvLook.hint,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 18),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: rowExtent,
                  crossAxisSpacing: 17,
                ),
                itemCount: length - count,
                itemBuilder: (_, cell) {
                  final i = cell + count;
                  final v = feed.items[i];
                  final focused = area == _Area.content && index == i;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() {
                        index = i;
                        area = _Area.content;
                      });
                      _open(v);
                    },
                    onLongPress: v.hasActions ? () => _longCard(v) : null,
                    child: words
                        ? Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 15),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: focused
                                  ? tvAccent(context)
                                  : Colors.white.withValues(alpha: .06),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                if (tab == 1)
                                  SizedBox(
                                    width: 30,
                                    child: Text(
                                      '${i + 1}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: focused
                                            ? ink
                                            : i < 3
                                            ? tvAccent(context)
                                            : soft,
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: Text(
                                    v.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: focused ? ink : Colors.white,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : _Card(
                            item: v,
                            previous: i == feed.previousStart,
                            focused: focused,
                            portrait: posters,
                            lines: onFeature && cell < columns ? fit.lines : 2,
                          ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A clipped label indicates more tabs. Fade just that edge, including after
/// a resize caused by the library hint, and never fade the outermost tab.
class _TabViewport extends StatelessWidget {
  const _TabViewport({
    required this.controller,
    required this.onResize,
    required this.child,
  });
  final ScrollController controller;
  final VoidCallback onResize;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (event) {
          if (event.depth == 0 && event.metrics.axis == Axis.horizontal) {
            onResize();
          }
          return false;
        },
        child: RepaintBoundary(
          child: ListenableBuilder(
            listenable: controller,
            child: child,
            builder: (_, tabs) => ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) {
                final pos = controller.hasClients ? controller.position : null;
                final ready = pos != null && pos.hasContentDimensions;
                final fade = math.min(.18, 36 / math.max(1, rect.width));
                return LinearGradient(
                  colors: [
                    ready && pos.extentBefore > 1
                        ? Colors.transparent
                        : Colors.white,
                    Colors.white,
                    Colors.white,
                    ready && pos.extentAfter > 1
                        ? Colors.transparent
                        : Colors.white,
                  ],
                  stops: [0, fade, 1 - fade, 1],
                ).createShader(rect);
              },
              child: tabs,
            ),
          ),
        ),
      );
}

class _NavigationTab extends StatelessWidget {
  const _NavigationTab(
    this.label, {
    required this.active,
    required this.maxWidth,
    required this.focus,
    required this.search,
    required this.compact,
    required this.onTap,
  });
  final String label;
  final double maxWidth;
  final bool active, focus, search, compact;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: TvLook.motion(context, 145),
        decoration: BoxDecoration(
          color: focus ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 13),
        height: 40,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (search) ...[
                  Icon(
                    Icons.search_rounded,
                    color: focus ? ink : TvLook.hint,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: active || focus
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: focus
                          ? ink
                          : active
                          ? TvLook.text
                          : TvLook.hint,
                    ),
                  ),
                ),
              ],
            ),
            if (active && !focus)
              Positioned(
                bottom: 1,
                child: Container(
                  width: 19,
                  height: 3,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    this.previous = false,
    required this.item,
    required this.focused,
    required this.portrait,
    required this.lines,
  });
  final TvItem item;
  final bool previous;
  final bool focused, portrait;
  final int lines;
  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final focusColor = focused ? tvLabelAccent(context) : TvLook.text;
    final duration = item.durationLabel;
    final watched = tvHistoryStamp(item.viewedAt);
    final metric = watched ?? item.views;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedScale(
          scale: focused && !TvLook.reducedMotion(context) ? 1.045 : 1,
          duration: TvLook.motion(context, 110),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                width: 3,
                color: focused ? focusColor : Colors.transparent,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: AspectRatio(
                aspectRatio: portrait ? 1 / 1.32 : 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.profile != null)
                      ColoredBox(
                        color: accent.withValues(alpha: .12),
                        child: Center(
                          child: FractionallySizedBox(
                            heightFactor: .8,
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: ClipOval(
                                child: TvCover(item.cover, avatar: true),
                              ),
                            ),
                          ),
                        ),
                      )
                    else if (item.article != null && item.cover == null)
                      const ColoredBox(
                        color: surface,
                        child: Icon(
                          Icons.article_outlined,
                          color: soft,
                          size: 40,
                        ),
                      )
                    else
                      TvCover(item.cover, portrait: portrait),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xb8000000)],
                          stops: [.57, 1],
                        ),
                      ),
                    ),
                    if (previous ||
                        item.room != null ||
                        item.badge?.isNotEmpty == true)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          decoration: BoxDecoration(
                            color: item.room != null && item.badge != '未开播'
                                ? const Color(0xffdc355e)
                                : const Color(0xaa000000),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Text(
                            previous
                                ? '上次看到这里'
                                : item.room != null && item.badge != '未开播'
                                ? '● 直播'
                                : item.badge!,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      bottom: 8,
                      left: 10,
                      right: 10,
                      child: Row(
                        children: [
                          if (metric != null && metric.isNotEmpty) ...[
                            Icon(
                              watched != null
                                  ? Icons.history_rounded
                                  : item.room == null
                                  ? Icons.smart_display_outlined
                                  : Icons.people_outline_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                metric,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ] else
                            const Spacer(),
                          if (duration.isNotEmpty)
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: watched != null ? 135 : 156,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  duration,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (item.progressRatio > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: item.progressRatio,
                          color: accent,
                          backgroundColor: Colors.black38,
                          minHeight: 4,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 9),
        if (lines > 0)
          Text(
            item.title,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15.3,
              color: focusColor,
              height: 1.23,
              fontWeight: FontWeight.w600,
            ),
          ),
        const SizedBox(height: 5),
        _WorkByline(key: ValueKey(item.identity), item: item),
      ],
    );
  }
}

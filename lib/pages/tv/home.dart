import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart' show TvCommentReader;

import 'dart:async';

import 'package:cached_network_image_ce/cached_network_image.dart'
    show CachedNetworkImage;

import 'package:PiliPlus/models/common/video/subtitle_pref_type.dart';

import 'package:PiliPlus/pages/tv/maintenance.dart';
import 'package:PiliPlus/pages/tv/updates.dart';

import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/verification.dart';
import 'package:PiliPlus/plugin/pl_player/utils/fullscreen.dart';

import 'package:PiliPlus/pages/tv/saved_queue.dart';

import 'package:PiliPlus/pages/tv/search_board.dart';

import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/pages/tv/shelf.dart'
    show openShelf, TvShelf, ShelfBatch, ShelfEntry;

import 'package:PiliPlus/models/common/video/cdn_type.dart';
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

class TvHome extends StatefulWidget {
  const TvHome({super.key});
  @override
  State<TvHome> createState() => _TvHomeState();
}

class _TvHomeState extends State<TvHome> {
  Channel channel = Channel.home;
  int rail = Channel.home.index, cursor = 0, index = 0;
  _Area area = _Area.content;
  String keyword = '';
  final searchBoard = GlobalKey<TvSearchBoardState>();
  TvSearchPosition searchPos = TvSearchPosition();
  void _returnToSearch() {
    keyword = '';
    area = _Area.content;
    _selectTab(1);
  }

  Widget _searchBoard() => TvSearchBoard(
    key: searchBoard,
    position: searchPos,
    active: area != _Area.rail && (!_custom || area == _Area.content),
    exit: () => setState(() => area = _custom ? _Area.tabs : _Area.rail),
    search: _search,
    input: _input,
    history: () => TvFeed.searchHistory,
    clear: (word) async {
      if (await tvConfirm(
        context,
        word == null ? '清空搜索历史' : '删除历史记录',
        word ?? '删除这台设备上全部搜索历史。',
        accept: '确认删除',
      )) {
        if (word == null) {
          await GStorage.setting.delete('tvSearchHistory');
        } else {
          await GStorage.setting.put(
            'tvSearchHistory',
            TvFeed.searchHistory..remove(word),
          );
        }
      }
    },
    suggest: (word) async {
      if (!Pref.searchSuggestion) return [];
      final data = (await SearchHttp.searchSuggest(term: word)).data;
      return [
        for (final v in data.tag ?? [])
          if (v.term?.isNotEmpty == true) v.term!,
      ];
    },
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
  int parentIndex = 0;
  double parentOffset = 0;
  final grid = ScrollController();
  final tabScroll = ScrollController();
  final tabKeys = <int, GlobalKey>{};
  int customCursor = 0;
  String _normalKeyword = '';
  TvSearchFilters _normalFilters = const TvSearchFilters();
  DateTime? backAt;
  bool opening = false;
  late final Timer timer;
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
      ? tvPref('tv.filmCols', 5)
      : dynamicFeed
      ? tvPref('tv.dynCols', density)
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
  int get density => GStorage.setting.get('tvColumns', defaultValue: 4) as int;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(tvAutoUpdate(context));
    });
    _readAppearance();
    TvCover.cached = (src, fallback) => CachedNetworkImage(
      imageUrl: src,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 110),
      placeholder: (_, _) => fallback,
      errorBuilder: (_, _, _) => fallback,
    );
    final startup = tvPref('tv.start', 1);
    rail = _channels.contains(startup) ? startup : Channel.home.index;
    channel = Channel.values[rail];
    cursor = search ? 1 : _tabs.first;
    if (_custom) _bindPage(cursor);
    feed = TvFeed(
      channel,
      _custom ? _customPages[cursor].$2 : cursor,
      keyword: keyword,
    );
    _load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    grid.addListener(_nearEnd);
  }

  @override
  void dispose() {
    timer.cancel();
    grid.dispose();
    tabScroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (grid.hasClients &&
        grid.position.extentAfter < rowExtent * 1.5 &&
        !settings &&
        feed.error == null &&
        feed.items.isNotEmpty) {
      _load();
    }
  }

  Future<void> _load() async {
    if (words || settings || feed.busy || !feed.more || feed.loginRequired) {
      return;
    }
    final loading = feed;
    await loading.load();
    if (!mounted || feed != loading) return;
    setState(() {});
  }

  void _selectChannel(int next, {bool enter = false}) {
    if (rail != next) {
      if (_custom) {
        keyword = _normalKeyword;
        filters = _normalFilters;
      }
      rail = next;
      channel = Channel.values[next];
      parent = null;
      if (_custom) {
        _normalKeyword = keyword;
        _normalFilters = filters;
        _showPage(_tabs.first);
      } else {
        _selectTab(search ? 1 : _tabs.first);
      }
    }
    setState(() {
      area = enter ? _Area.content : _Area.rail;
      cursor = search && !_custom ? 0 : _activeTab;
    });
    _showTab();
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
    final sameList =
        channel == feed.channel &&
        next == tab &&
        folder?.folder == feed.folder?.folder;
    if (grid.hasClients) grid.jumpTo(0);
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

  void _showTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = tabKeys[cursor]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .45,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _goBack() {
    if (!_custom && search && area != _Area.rail) {
      if (words) {
        setState(() => area = _Area.rail);
      } else {
        _returnToSearch();
      }
      return;
    }
    if (parent != null) {
      setState(() {
        feed = parent!;
        parent = null;
        index = parentIndex;
        area = _Area.content;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (grid.hasClients) {
          grid.jumpTo(parentOffset.clamp(0.0, grid.position.maxScrollExtent));
        }
      });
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

  void _key(TvKey key) {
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
    if (key == TvKey.menu) {
      if (!_custom && channel == Channel.cinema) {
        _pickCinema(0);
        return;
      }
      _quickMenu();
      return;
    }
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
          _selectChannel(
            _channels[(_channels.indexOf(rail) + dy).clamp(
              0,
              _channels.length - 1,
            )],
          );
        }
        if (ok || dx > 0) _selectChannel(rail, enter: true);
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
            _showPage(next);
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
          if (cursor != _activeTab && !_commandTab(cursor)) _showPage(cursor);
          setState(() {
            area = dy > 0 && _hasFilters ? _Area.filters : _Area.content;
            cursor = _activeTab;
          });
          _reveal();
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
            _settings[index].action();
          } else if (feed.loginRequired) {
            _login();
          } else if (length > 0) {
            _open(feed.items[index]);
          } else if (!feed.busy) {
            if (search &&
                feed.error != null &&
                TvVerification.current?.playback == false) {
              _verifySearch();
            } else if (words && feed.error == null) {
              _input();
            } else {
              _selectTab(tab, folder: feed.folder);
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
        } else if (length > 0) {
          if (dx > 0 && position % columns == columns - 1) return;
          if (dy > 0 &&
              position ~/ columns == (length - featured - 1) ~/ columns) {
            if (!settings) {
              _load();
              if (feed.error != null) SmartDialog.showToast('继续加载失败，请重试');
            }
            return;
          }
          setState(
            () => index = (index + dx + dy * columns).clamp(0, length - 1),
          );
          _reveal();
          if (!settings && length - index < columns * 3) _load();
        }
    }
  }

  void _reveal() {
    if (!grid.hasClients) return;
    if (onFeature || (featured > 0 && position < columns)) {
      grid.animateTo(
        onFeature
            ? 0
            : (gridStart - 34).clamp(0.0, grid.position.maxScrollExtent),
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
      );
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

  Future<void> _refreshColumn() async {
    final source = feed;
    if (channel != Channel.home ||
        tab != 0 ||
        !Pref.enableSaveLastData ||
        source.items.isEmpty) {
      _selectTab(tab, folder: source.folder);
      return;
    }
    if (opening) return;
    _setOpening(true);
    final latest = TvFeed(channel, tab);
    try {
      await latest.load();
      if (!mounted || feed != source || source.account != Accounts.main.mid) {
        return;
      }
      if (latest.items.isEmpty) {
        SmartDialog.showToast('暂未获取新内容，已保留上次的推荐');
        return;
      }
      final previous = tvOlderRecommendations(
        source.items,
        latest.items,
        (e) => e.identity,
      );
      if (previous.isNotEmpty && Pref.savedRcmdTip) {
        latest.previousStart = latest.items.length;
      }
      latest.items.addAll(previous);
      if (grid.hasClients) grid.jumpTo(0);
      setState(() {
        feed = latest;
        index = slide = 0;
        gridStart = 0;
        area = _Area.content;
      });
    } finally {
      if (mounted) _setOpening(false);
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

  Future<void> _verifySearch() async {
    final source = feed;
    if (await TvVerification.verify(context) && mounted && source == feed) {
      _selectTab(tab);
    }
  }

  void _resetSearch() {
    keyword = '';
    filters = const TvSearchFilters();
    if (search) {
      searchPos = TvSearchPosition();
      area = _Area.content;
      _selectTab(1);
    } else {
      setState(() {});
    }
  }

  void _rebuild() => setState(() {});

  void _refreshOptions() {
    setState(() => index = index.clamp(0, _settings.length - 1));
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

  Future<void> _input() async {
    final word = await showDialog<String>(
      context: context,
      builder: (_) => _SearchInput(words ? searchPos.query : keyword),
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
          const Flexible(
            child: Text(
              '菜单键编辑我的分区',
              style: TextStyle(fontSize: 14, color: soft),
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
    searchPos.query = word;
    keyword = word;
    TvFeed.remember(word);
    area = _Area.content;
    _selectTab(1);
  }

  Future<void> _open(TvItem item, {bool direct = false}) async {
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
    if (!direct && item.queueEntry != null && tvPref('tv.detail', false)) {
      await _details(item);
      return;
    }
    if (item.room != null) {
      if (item.historyKey != null && item.badge == '未开播') {
        SmartDialog.showToast('直播未开播');
        return;
      }
      PageUtils.toLiveRoom(item.room);
      return;
    }
    if ((item.season ?? 0) > 0 || (item.ep ?? 0) > 0) {
      await PageUtils.viewPgc(
        seasonId: item.season,
        epId: item.ep,
        progress: item.progress,
      );
      return;
    }
    if (item.redirect != null &&
        PageUtils.viewPgcFromUri(item.redirect!, progress: item.progress)) {
      return;
    }
    final bvid = item.bvid;
    if (bvid == null || !bvid.startsWith('BV')) {
      SmartDialog.showToast('该内容暂时不能播放');
      return;
    }
    final source = feed;
    try {
      setState(() => opening = true);
      final cid = (item.cid ?? 0) > 0
          ? item.cid
          : await SearchHttp.ab2c(bvid: bvid);
      if (!mounted || source != feed || !ModalRoute.of(context)!.isCurrent) {
        return;
      }
      if (cid == null || cid <= 0) {
        SmartDialog.showToast('没有获取到视频分集，请重试');
        return;
      }
      await PageUtils.toVideoPage(
        bvid: bvid,
        cid: cid,
        title: item.title,
        cover: item.cover,
        progress: item.progress,
      );
    } catch (_) {
      SmartDialog.showToast('打开失败，请稍后重试');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  List<String> _queueActions(TvItem item) =>
      feed.supportsPlaylist && item.queueEntry != null
      ? ['播放全部', '继续播放', '倒序播放']
      : const [];

  Future<void> _startQueue(TvItem item, String choice) async {
    if (opening) return;
    final source = feed;
    setState(() => opening = true);
    try {
      var queue = source.playlistFor(item);
      if (choice == '倒序播放') queue = await queue.flipped();
      final start = choice == '继续播放'
          ? item.queueEntry
          : queue.entries.firstOrNull;
      if (start == null) {
        SmartDialog.showToast('没有可以播放的视频');
        return;
      }
      final cid = start.cid ?? await SearchHttp.ab2c(bvid: start.bvid);
      if (!mounted ||
          source != feed ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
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
    } catch (_) {
      SmartDialog.showToast('无法打开播放列表，请稍后重试');
    } finally {
      if (mounted) setState(() => opening = false);
    }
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
    if (opening || item.bvid == null) return;
    final source = feed;
    final video = item.bvid!;
    VideoDetailData? data;
    setState(() => opening = true);
    try {
      data = (await VideoHttp.videoIntro(bvid: video)).data;
    } catch (_) {
      // The card still offers playback if the separate details API fails.
    } finally {
      if (mounted) setState(() => opening = false);
    }
    if (!mounted || source != feed || !ModalRoute.of(context)!.isCurrent) {
      return;
    }
    final mid = data?.owner?.mid ?? item.mid;
    final title = data?.title ?? item.title;
    final pages = data?.pages?.where((p) => (p.cid ?? 0) > 0).toList();
    final actions = [
      '立即播放',
      if (pages != null && pages.length > 1) '分 P',
      if ((mid ?? 0) > 0) '查看主页',
      '更多操作',
    ];
    final note = [
      if ((data?.owner?.name ?? item.by) case final String name) name,
      if ((data?.duration ?? item.duration) case final int seconds)
        DurationUtils.formatDuration(seconds),
      video,
    ].join('   ·   ');
    final body = [
      if (data?.stat case final s?)
        '${s.view ?? 0} 播放    ${s.danmaku ?? 0} 弹幕    ${s.like} 赞',
      if (data?.argueInfo?.argueMsg case final String msg when msg.isNotEmpty)
        msg,
      if (data == null)
        '暂时无法加载简介，仍可尝试播放。'
      else if (data.desc case final String desc when desc.trim().isNotEmpty)
        desc.trim()
      else
        '暂无简介',
    ].join('\n\n');
    while (true) {
      if (!mounted || feed != source) return;
      final picked = await showDialog<int>(
        context: context,
        builder: (_) => TvCommentReader(
          title: title,
          note: note,
          content: body,
          actions: actions,
        ),
      );
      if (picked == null || !mounted || feed != source) return;
      switch (actions[picked]) {
        case '立即播放':
          return _open(item, direct: true);
        case '查看主页':
          await openTvMember(context, mid!);
        case '更多操作':
          return _actions(item, fromDetails: true);
        case '分 P':
          final i = await chooseTv(context, '分 P', [
            for (final (i, p) in pages!.indexed)
              'P${i + 1}   ${p.part ?? title}',
          ], initial: math.max(0, pages.indexWhere((p) => p.cid == item.cid)));
          if (i != null && mounted && source == feed) {
            return _open(
              TvItem(
                title,
                bvid: video,
                cover: data?.pic ?? item.cover,
                cid: pages[i].cid,
                progress: pages[i].cid == item.cid ? item.progress : null,
              ),
              direct: true,
            );
          }
      }
    }
  }

  Future<void> _addLater(TvItem item) async {
    if (!Accounts.main.isLogin) {
      await _login();
      return;
    }
    final result = await UserHttp.toViewLater(bvid: item.bvid);
    if (result.isSuccess) {
      SmartDialog.showToast('已加入稍后再看');
    } else {
      await result.toast();
    }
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
        source.recommender != Accounts.get(.recommend)) {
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
    if (!mounted || source != feed) return;
    source.dismissed.add(item.identity);
    setState(() {
      source.items.remove(item);
      index = index.clamp(0, math.max(0, source.items.length - 1));
      slide = slide.clamp(0, math.max(0, featured - 1));
    });
    if (source.items.length < 8) _load();
    SmartDialog.showToast(choice == 0 ? '已在本次使用期间隐藏' : '已提交反馈');
  });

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
    final remove = item.historyKey != null
        ? '删除记录'
        : later && item.aid != null
        ? '移出稍后再看'
        : item.favResource != null
        ? '从此收藏夹移除'
        : null;
    final library = {..._libraryActions(item), ..._historyActions(item)};
    final options = [
      item.folder != null ? '打开收藏夹' : '播放',
      if (!fromDetails && item.queueEntry != null) '查看详情',
      ...library.keys,
      ..._queueActions(item),
      if (item.hasSeries) item.series!,
      if (seriesShelf) '筛选',
      if (!later && item.bvid != null) '加入稍后再看',
      if (_canDismiss(item)) '不感兴趣',
      if ((item.mid ?? 0) > 0) '查看主页',
      ?remove,
    ];
    final i = await chooseTv(context, item.title, options);
    if (!mounted || i == null) return;
    final action = library[options[i]];
    if (action != null) {
      await action();
      return;
    }
    switch (options[i]) {
      case '查看详情':
        await _details(item);
      case '打开收藏夹' || '播放':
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
        await _addLater(item);
      case '不感兴趣':
        await _dismissVideo(item);
      default:
        if (remove == null ||
            await chooseTv(context, '确定$remove？', ['取消', '确认移除']) != 1 ||
            !mounted) {
          return;
        }
        try {
          final LoadingState<void> result;
          if (item.historyKey != null) {
            if (source != feed ||
                source.historyOwner != Accounts.history ||
                !source.historyOwner.isLogin) {
              SmartDialog.showToast('观看记录账号已切换，请刷新');
              return;
            }
            result = await UserHttp.delHistory(
              item.historyKey!,
              account: source.historyOwner,
            );
          } else if (later) {
            result = await UserHttp.toViewDel(aids: item.aid!);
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
          if (mounted && source == feed) {
            setState(() {
              feed.items.remove(item);
              index = index.clamp(0, math.max(0, feed.items.length - 1));
            });
            if (length == 0) _load();
            _reveal();
          }
        } catch (_) {
          SmartDialog.showToast('未能移除，请稍后再试');
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Remote(
      onKey: _key,
      onHold: words && area != _Area.rail && (!_custom || area == _Area.content)
          ? () => searchBoard.currentState?.hold()
          : area == _Area.content &&
                !settings &&
                feed.items.isNotEmpty &&
                feed.items[index].hasActions
          ? () => _longCard(feed.items[index])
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
                      _header(now),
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

  String get ifLoggedInLabel =>
      Accounts.main.isLogin ? Pref.userInfoCache?.uname ?? '已登录' : '游客模式';

  Widget _header(DateTime now) {
    final accent = tvLabelAccent(context);
    return SizedBox(
      height: 68,
      child: Row(
        children: [
          const SizedBox(width: 7),
          Opacity(opacity: area == _Area.rail ? 0 : 1, child: const TvBrand()),
          Container(
            width: 1,
            height: 21,
            margin: const EdgeInsets.symmetric(horizontal: 20),
            color: Colors.white24,
          ),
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
              child: SingleChildScrollView(
                controller: tabScroll,
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, label) in [
                      for (final id in _tabs) (id, _pageName(id)),
                    ])
                      Padding(
                        key: tabKeys.putIfAbsent(i, GlobalKey.new),
                        padding: EdgeInsets.only(right: search ? 3 : 8),
                        child: _NavigationTab(
                          label,
                          active:
                              _activeTab == i && !(_commandTab(i) && search),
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
                            area = _Area.content;
                            _showPage(i);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 10),
          if (channel == Channel.mine &&
              (tab == 0 || tab == 8) &&
              feed.historyOwner.isLogin &&
              feed.historyOwner != Accounts.main)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '记录观看 · UID ${feed.historyOwner.mid}',
                style: TextStyle(color: accent, fontSize: 13),
              ),
            ),
          if (_inLibrary && Accounts.main.isLogin)
            Container(
              constraints: const BoxConstraints(maxWidth: 210),
              margin: const EdgeInsets.only(right: 12),
              child: Text(
                _libraryHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: feed.customLibrary ? accent : soft,
                  fontSize: 13,
                ),
              ),
            )
          else if (area == _Area.content &&
              !settings &&
              feed.supportsPlaylist &&
              feed.items.isNotEmpty &&
              feed.items[index].queueEntry != null)
            const Padding(
              padding: EdgeInsets.only(right: 14),
              child: Text(
                '长按确认 · 播放全部',
                style: TextStyle(color: soft, fontSize: 13),
              ),
            ),
          if (seriesShelf && Accounts.main.isLogin)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '菜单筛选 · ${tvWatchStates[feed.watchStatus]}',
                style: TextStyle(color: accent, fontSize: 13),
              ),
            )
          else if (area == _Area.content &&
              !settings &&
              feed.items.isNotEmpty &&
              feed.items[index].hasSeries)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '长按确认 · ${feed.items[index].series}',
                style: const TextStyle(color: soft, fontSize: 13),
              ),
            ),
          if (feed.busy || opening && ModalRoute.of(context)!.isCurrent)
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(color: accent, strokeWidth: 2),
            )
          else if (!settings)
            GestureDetector(
              onTap: _refreshColumn,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.refresh_rounded, color: soft, size: 19),
              ),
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
          const SizedBox(width: 15),
          GestureDetector(
            onTap: () => _selectChannel(Channel.mine.index, enter: true),
            child: CircleAvatar(
              radius: 14,
              backgroundColor: accent.withValues(alpha: .15),
              child: Icon(
                Accounts.main.isLogin
                    ? Icons.person
                    : Icons.person_outline_rounded,
                color: accent,
                size: 18,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Text(
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
            style: const TextStyle(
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
    final open = area == _Area.rail || !tvPref('tv.collapse', true);
    final accent = tvAccent(context);
    return AnimatedContainer(
      width: open ? 181 : 65,
      duration: const Duration(milliseconds: 170),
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
                  SizedBox(
                    width: 65,
                    child: Icon(Icons.live_tv_rounded, size: 29, color: accent),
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
                    onTap: () {
                      _selectChannel(i, enter: true);
                      if (ch == Channel.search && keyword.isNotEmpty) {
                        _returnToSearch();
                      }
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      children: [
                        const SizedBox(width: 11),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          height: 42,
                          width: open ? 158 : 43,
                          decoration: BoxDecoration(
                            color: rail != i
                                ? Colors.transparent
                                : open
                                ? accent
                                : accent.withValues(alpha: .16),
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
                                    color: rail == i
                                        ? (open ? ink : tvLabelAccent(context))
                                        : TvLook.hint,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Text(
                                  ch.title,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: rail == i && open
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
          child: CircularProgressIndicator(color: tvAccent(context)),
        );
      }
      final locked = feed.loginRequired;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              locked ? Icons.qr_code_rounded : Icons.video_library_outlined,
              size: 58,
              color: soft,
            ),
            const SizedBox(height: 17),
            Text(
              locked
                  ? '登录后查看${labels[tab]}'
                  : feed.error ??
                        (channel == Channel.home && tab == 0
                            ? '没有匹配的推荐，请刷新或检查推荐流设置'
                            : '这里暂时没有内容'),
              style: const TextStyle(color: soft, fontSize: 17),
            ),
            const SizedBox(height: 22),
            TvButton(
              locked
                  ? '登录'
                  : words && feed.error == null
                  ? '输入关键词'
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
        rowExtent = words ? 59 : (posters ? width * 1.32 : width * 9 / 16) + 83;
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
                                    : '长按确认查看更多操作',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: soft,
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
                            showAuthor:
                                !onFeature || cell >= columns || fit.author,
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

class _NavigationTab extends StatelessWidget {
  const _NavigationTab(
    this.label, {
    required this.active,
    required this.focus,
    required this.search,
    required this.compact,
    required this.onTap,
  });
  final String label;
  final bool active, focus, search, compact;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 145),
        decoration: BoxDecoration(
          color: focus ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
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
                    color: focus ? ink : soft,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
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
    required this.showAuthor,
  });
  final TvItem item;
  final bool previous;
  final bool focused, portrait;
  final int lines;
  final bool showAuthor;
  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final duration = item.duration ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedScale(
          scale: focused ? 1.045 : 1,
          duration: const Duration(milliseconds: 110),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                width: 3,
                color: focused ? accent : Colors.transparent,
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
                            color: item.room != null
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
                                : item.room != null
                                ? '● 直播'
                                : item.badge!,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    Positioned(
                      bottom: 8,
                      left: 10,
                      right: 10,
                      child: Row(
                        children: [
                          if (item.views != null) ...[
                            Icon(
                              item.room == null
                                  ? Icons.smart_display_outlined
                                  : Icons.people_outline_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              item.views!,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                          const Spacer(),
                          if (duration > 0)
                            Text(
                              DurationUtils.formatDuration(duration),
                              style: const TextStyle(fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                    if (duration > 0 && (item.progress ?? 0) > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: math.min(
                            1.0,
                            item.progress! / (duration * 1000),
                          ),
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
              color: focused && !TvLook.light ? accent : TvLook.text,
              height: 1.23,
              fontWeight: FontWeight.w600,
            ),
          ),
        const SizedBox(height: 5),
        if (showAuthor && item.by != null)
          Text(
            item.by!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: TvLook.hint),
          ),
      ],
    );
  }
}

class _SearchInput extends StatefulWidget {
  const _SearchInput(this.word);
  final String word;
  @override
  State<_SearchInput> createState() => _SearchInputState();
}

class _SearchInputState extends State<_SearchInput> {
  late final text = TextEditingController(text: widget.word);
  Timer? debounce;
  List<String> words = const [];
  int generation = 0;
  void suggest(String raw) {
    debounce?.cancel();
    final id = ++generation, word = raw.trim();
    setState(() => words = const []);
    if (word.isEmpty || !Pref.searchSuggestion) return;
    debounce = Timer(const Duration(milliseconds: 270), () async {
      try {
        final list = (await SearchHttp.searchSuggest(term: word)).data.tag;
        if (mounted && id == generation) {
          setState(
            () => words = {
              for (final v in list ?? [])
                if ((v.term ?? '').isNotEmpty) v.term! as String,
            }.take(5).toList(),
          );
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    debounce?.cancel();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    contentPadding: const EdgeInsets.all(18),
    content: SizedBox(
      width: 425,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              onChanged: suggest,
              autofocus: true,
              controller: text,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) => Navigator.pop(context, v),
              decoration: InputDecoration(
                hintText: '输入关键词或 BV 号',
                suffixIcon: IconButton(
                  onPressed: () => Navigator.pop(context, text.text),
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            for (final word in words)
              TextButton(
                onPressed: () => Navigator.pop(context, word),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(word, overflow: TextOverflow.ellipsis),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

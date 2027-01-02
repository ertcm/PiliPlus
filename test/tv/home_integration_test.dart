import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/danmaku.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/pages/tv/account.dart';
import 'package:PiliPlus/pages/tv/article.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicItemModel;
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/home.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/queue_source.dart';
import 'package:PiliPlus/pages/tv/saved_queue.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show GetMaterialApp;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Completer<void>? liveGate;
  Completer<void>? hotGate;
  Completer<void>? recommendationGate;
  final hotPages = <int>[];
  var hotUnavailable = false;
  var recommendationUnavailable = false;
  var historyHasCard = false;
  late Directory scratch;
  final calls = <String>[];
  final danmakuPosts = <Map<String, dynamic>>[];
  String title(int i) => '第 $i 项 在遥控器上查看较长的推荐标题以及作者和发布日期';
  String author(int i) => '创作者 $i 这是一个很长的名字';
  final queries = <Map<String, dynamic>>[];

  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('piliplus-tv-widgets-');
    appSupportDirPath = scratch.path;
    tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'test',
    });
    await GStorage.setting.putAll({
      // Avoid scheduling first-run Hive initialization on the fake UI clock.
      SettingBoxKey.horizontalScreen: true, SettingBoxKey.buvid: 'test',
      'tv.autoUpdate': false, 'tv.start': Channel.settings.index,
      'tv.font': 1.15, 'tv.scale': 1.1, 'tv.collapse': false, 'tv.mode': 1,
    });
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          calls.add(options.path);
          if (options.path == Api.shootDanmaku) {
            danmakuPosts.add(Map<String, dynamic>.from(options.data as Map));
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'code': 0,
                  'data': {'dmid': 42},
                },
              ),
            );
            return;
          }
          if (options.path == Api.liveFeedIndex && liveGate != null) {
            await liveGate!.future;
          }
          if (options.path == Api.recommendListWeb &&
              recommendationUnavailable) {
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {'code': -503, 'message': 'offline'},
              ),
            );
            return;
          }
          if (options.path == Api.recommendListWeb &&
              recommendationGate != null) {
            await recommendationGate!.future;
          }
          final page = options.queryParameters['pn'] ?? 1;
          if (options.path == Api.hotList) {
            hotPages.add(page as int);
            if (hotGate != null) await hotGate!.future;
            if (hotUnavailable) {
              handler.resolve(
                Response<dynamic>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'code': -503, 'message': 'service unavailable'},
                ),
              );
              return;
            }
          }
          if (options.path == Api.mediaList) {
            queries.add(options.queryParameters);
          }
          final data = switch (options.path) {
            Api.liveFeedIndex => {
              'code': 0,
              'data': {
                'has_more': 0,
                'card_list': [
                  for (int i = 1; i <= 32; i++)
                    {
                      'card_type': 'small_card_v1',
                      'card_data': {
                        'small_card_v1': {
                          'roomid': 1000 + i,
                          'uid': 2000 + i,
                          'title': 'room-$i',
                          'uname': 'host-$i',
                        },
                      },
                    },
                ],
              },
            },
            Api.hotList => {
              'code': 0,
              'data': {
                'list': [
                  for (int i = (page - 1) * 24 + 1; i <= page * 24; i++)
                    {
                      'aid': 3000 + i,
                      'bvid': IdUtils.av2bv(3000 + i),
                      'cid': 300 + i,
                      'duration': 120,
                      'title': '热门-$i',
                      'pic': '',
                      'owner': {'name': author(i), 'mid': 100 + i, 'face': ''},
                      'pubdate': 1670000000,
                      'stat': {'view': 180000, 'like': 6000, 'danmaku': 12},
                    },
                ],
              },
            },
            Api.recommendListWeb => {
              'code': 0,
              'data': {
                'item': [
                  for (int i = 1; i <= 24; i++)
                    {
                      'id': 1000 + i,
                      'bvid': IdUtils.av2bv(1000 + i),
                      'cid': 100 + i,
                      'goto': 'av',
                      'duration': 3660,
                      'title': title(i),
                      'pic': '',
                      'owner': {'name': author(i), 'mid': 100 + i, 'face': ''},
                      'pubdate': 1670000000,
                      'is_upower_exclusive': i == 1 ? 1 : 0,
                      'stat': {'view': 180000, 'like': 6000, 'danmaku': 12},
                    },
                ],
              },
            },
            Api.historyList || Api.searchHistory => {
              'code': 0,
              'data': {
                'list': [
                  if (historyHasCard &&
                      options.path == Api.historyList &&
                      page == 1)
                    {
                      'title': '上次观看的视频',
                      'kid': 1234,
                      'author_name': '测试 UP 主',
                      'history': {
                        'oid': 1234,
                        'business': 'archive',
                        'cid': 55,
                      },
                    },
                ],
              },
            },
            Api.mediaList => {
              'code': 0,
              'data': {
                'has_more': options.queryParameters['otype'] != 24,
                'media_list': [
                  {
                    'type': 2,
                    'id': 11,
                    'bv_id': 'BV1uPCvzzEGC',
                    'title': '视频',
                    'pages': [
                      {'id': 100},
                    ],
                  },
                  {'type': 24, 'id': 12, 'title': '剧集'},
                ],
              },
            },
            Api.getTVCode => {
              'code': 0,
              'data': {
                'auth_code': 'dummy',
                'url': 'https://example.invalid/qr',
              },
            },
            Api.qrcodePoll => {'code': 86090},
            _ => {'code': -1, 'message': '模拟网络失败'},
          };
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              data: data,
              statusCode: 200,
            ),
          );
        },
      ),
    );
  });

  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await scratch.delete(recursive: true);
  });

  test(
    'non-member keeps local options and gradient posts use the colorful field',
    () async {
      final role = AccountType.main.index;
      final old = Accounts.accountMode[role];
      addTearDown(() => Accounts.accountMode[role] = old);
      Accounts.accountMode[role] = LoginAccount(
        BiliCookieJar.fromJson({
          'DedeUserID': '1000000000000001',
          'buvid3': 'test',
        }),
        null,
        null,
        null,
        'test',
      );
      expect(Accounts.main.isLogin, isTrue);
      expect(Accounts.isRealMainVip, isFalse);
      expect(Accounts.isMainVip, isTrue);
      expect(MysteryUnlock.forceVipDanmaku, isTrue);
      danmakuPosts.clear();
      for (final gradient in [true, false]) {
        final result = await DanmakuHttp.shootDanmaku(
          oid: 123,
          bvid: IdUtils.av2bv(123),
          msg: 'test',
          color: gradient ? null : 0xff7299,
          colorful: gradient,
        );
        expect(result.isSuccess, isTrue);
      }
      expect(danmakuPosts, hasLength(2));
      expect(danmakuPosts.first['colorful'], 60001);
      expect(danmakuPosts.first['color'], 0xffffff);
      expect(danmakuPosts.last, isNot(contains('colorful')));
      expect(danmakuPosts.last['color'], 0xff7299);
    },
  );

  test('a migrated speed can be selected and deleting it resets only the invalid default', () async {
    const speeds = VideoBoxKey.speedsList,
        defaultSpeed = VideoBoxKey.playSpeedDefault;
    addTearDown(() => GStorage.video.deleteAll([speeds, defaultSpeed]));
    await GStorage.video.putAll({
      speeds: [1.5, .75, 1.5],
      defaultSpeed: 1.3,
    });
    expect(tvSpeedOptions, [.75, 1, 1.3, 1.5]);
    await saveTvSpeeds([.75, 1.3]);
    expect(Pref.playSpeedDefault, 1.3);
    await saveTvSpeeds([.75, double.nan, 9]);
    expect(tvSpeedOptions, [.75, 1.0]);
    expect(Pref.playSpeedDefault, 1);
    await GStorage.video.put(defaultSpeed, 1.5);
    await saveTvSpeeds(Pref.defaultSpeeds);
    expect(tvSpeedOptions, Pref.defaultSpeeds);
    expect(Pref.playSpeedDefault, 1.5);
  });

  test('short albums include pictures and dates without duplicating inline content', () {
    final doc = DynamicItemModel.fromOpusJson({
      'item': {
        'id_str': '1',
        'modules': [
          {
            'module_type': 'MODULE_TYPE_AUTHOR',
            'module_author': {'name': '测试UP', 'mid': 9, 'pub_ts': 1670000000},
          },
          {
            'module_type': 'MODULE_TYPE_TOP',
            'module_top': {
              'display': {
                'album': {
                  'pics': [
                    {
                      'url': 'https://i0.hdslb.com/bfs/one.jpg',
                      'width': 1200,
                      'height': 600,
                    },
                    {
                      'src': '//i0.hdslb.com/bfs/two.jpg',
                      'width': 100,
                      'height': 200,
                      'live_url': '//i0.hdslb.com/bfs/two.mp4',
                    },
                  ],
                },
              },
            },
          },
          {
            'module_type': 'MODULE_TYPE_CONTENT',
            'module_content': {
              'paragraphs': [
                {
                  'text': {
                    'nodes': [
                      {
                        'word': {'words': '一篇图文'},
                      },
                    ],
                  },
                },
                {
                  'pic': {
                    'url': '//i1.hdslb.com/bfs/one.jpg@1024w.webp',
                    'comment': '说明',
                  },
                },
                {
                  'link_card': {
                    'card': {
                      'ugc': {'title': '详情', 'id_str': '1024'},
                    },
                  },
                },
              ],
            },
          },
        ],
      },
    });
    final rows = tvOpusBlocks(doc);
    expect(rows.first.byline, isTrue);
    expect(rows.first.text, contains('2022-12'));
    expect(rows[1].text, '一篇图文');
    expect(rows.where((v) => v.image != null), hasLength(2));
    expect(rows[2].text, '说明');
    expect(rows[3].link?.bvid, startsWith('BV'));
    expect(rows.last.aspect, .5);
    expect(rows.last.live, 'https://i0.hdslb.com/bfs/two.mp4');
  });
  test('restricted articles show the provided reason without expanding the top album', () {
    final doc = DynamicItemModel.fromOpusJson({
      'item': {
        'modules': [
          {
            'module_type': 'MODULE_TYPE_TOP',
            'module_top': {
              'display': {
                'album': {
                  'pics': [
                    {'url': '//i0.hdslb.com/bfs/one.jpg'},
                  ],
                },
              },
            },
          },
          {
            'module_type': 'MODULE_TYPE_BLOCKED',
            'module_blocked': {'title': '暂不可见'},
          },
        ],
      },
    });
    final rows = tvOpusBlocks(doc);
    expect(rows.single.image, isNull);
    expect(rows.single.text, '暂不可见');
  });
  test(
    'follow and fan lists use the requested size instead of the blocklist size',
    () {
      expect(
        tvPeopleMore(page: 1, pageSize: 20, received: 20, total: 21),
        isTrue,
      );
      expect(
        tvPeopleMore(page: 1, pageSize: 20, received: 20, total: 20),
        isFalse,
      );
      expect(
        tvPeopleMore(page: 2, pageSize: 20, received: 20, total: 41),
        isTrue,
      );
      expect(
        tvPeopleMore(page: 1, pageSize: 50, received: 41, total: 41),
        isFalse,
      );
      expect(
        tvPeopleMore(page: 2, pageSize: 20, received: 0, total: 41),
        isFalse,
      );
      expect(tvPeopleMore(page: 2, pageSize: 20, received: 20), isTrue);
    },
  );
  test('UP and mixed library queue loaders preserve sort fields, cursor type and has_more', () async {
    final uploads = tvQueueLoader(
      const TvQueueSource(TvQueueKind.uploads, 123, hot: true),
    )!;
    final first = await uploads(null, true);
    expect(queries.last, containsPair('type', 1));
    expect(queries.last, containsPair('sort_field', 2));
    expect(queries.last, containsPair('desc', false));
    expect(first.entries.single.cid, 100);
    final list = tvQueueLoader(
      const TvQueueSource(TvQueueKind.collection, 321),
    )!;
    final mixture = await list(11, false);
    expect(queries.last, containsPair('desc', true));
    expect(queries.last, containsPair('otype', 2));
    expect(mixture.next, -12);
    final last = await list(mixture.next, false);
    expect(queries.last, containsPair('oid', 12));
    expect(queries.last, containsPair('otype', 24));
    expect(last.next, isNull);
    expect(last.entries.single.bvid, 'BV1uPCvzzEGC');
  });

  test('deleting history also clears the matching queue cursor without deleting pins or video progress', () async {
    final settings = GStorage.setting;
    final queue = TvPlaylist(
      'UP · 空间搜索',
      const [TvQueueEntry('BV1uPCvzzEGC', '视频')],
      source: const TvQueueSource(TvQueueKind.search, 11, word: '词A', pages: 3),
      next: 2,
    );
    final stored = TvQueueSnapshot(queue, 0, 12, 3000);
    final checkpoint = TvQueueCheckpoints('tv.queue.11');
    await checkpoint.save(
      stored,
      rememberSearch: true,
      previous: null,
      write: settings.putAll,
    );
    await checkpoint.save(
      TvQueueSnapshot(queue, 0, 12, 5500),
      rememberSearch: true,
      previous: settings.get('tv.queue.11'),
      write: settings.putAll,
    );
    final other = {
      ...stored.record,
      'source': const TvQueueSource(
        TvQueueKind.search,
        22,
        word: '词B',
        pages: 5,
      ).record,
    };
    final normal = {
      ...stored.record,
      'source': const TvQueueSource(TvQueueKind.uploads, 22).record,
    };
    await settings.putAll({
      'tv.pinnedSearches': ['0:词A'],
      'tvSearchHistory': ['词A', '词B'],
      'tv.queue.22': other,
      'tv.queue.33': normal,
    });
    await TvFeed.forgetSearch('词A');
    expect(TvFeed.searchHistory, ['词B']);
    expect(settings.get('tv.queue.22'), other);
    final saved = settings.get('tv.queue.11');
    expect(saved.toString(), isNot(contains('词A')));
    expect((saved as Map).containsKey('next'), isFalse);
    final restored = TvQueueSnapshot.restore(
      saved,
      position: settings.get(checkpoint.positionKey),
    )!;
    expect(restored.progress, 5500);
    expect(restored.queue.entries.single.title, '视频');
    await TvFeed.forgetSearch();
    expect(TvFeed.searchHistory, isEmpty);
    expect(settings.get('tv.queue.22').toString(), isNot(contains('词B')));
    expect(settings.get('tv.pinnedSearches'), ['0:词A']);
    expect(settings.get('tv.queue.33'), normal);
    await settings.deleteAll([
      'tv.queue.11',
      checkpoint.positionKey,
      'tv.queue.22',
      'tv.queue.33',
      'tv.pinnedSearches',
      'tvSearchHistory',
    ]);
  });

  test(
    'paused history is cached per UID and migrates the legacy flag',
    () async {
      await GStorage.localCache.put(LocalCacheKey.historyPause, true);
      expect(Pref.historyPausedFor(11), isTrue);
      await Pref.cacheHistoryPause(11, true);
      expect(
        GStorage.localCache.containsKey(LocalCacheKey.historyPause),
        isFalse,
      );
      expect(Pref.historyPausedFor(22), isFalse);
      await Pref.cacheHistoryPause(22, false);
      expect(Pref.historyPausedFor(11), isTrue);
      expect(Pref.historyPausedFor(22), isFalse);
      await Pref.cacheHistoryPause(11, false);
      expect(Pref.historyPausedFor(11), isFalse);
    },
  );

  test('nested playback updates history, retains deep pages and follows a changed part', () {
    final old = TvFeed(Channel.mine, 0)
      ..page = 3
      ..items.addAll(const [
        TvItem('A', historyKey: 'ugc_1', cid: 10, progress: 3000),
        TvItem('B', historyKey: 'ugc_2', cid: 20),
        TvItem('C', historyKey: 'ugc_3', cid: 30),
      ]);
    final head = TvFeed(Channel.mine, 0)
      ..page = 2
      ..items.addAll(const [
        TvItem('D', historyKey: 'ugc_4'),
        TvItem('A', historyKey: 'ugc_1', cid: 11, progress: 5000),
      ]);
    expect(old.applyRecentHistory(head, 0), 1);
    expect(old.items.map((e) => e.title), ['D', 'A', 'B', 'C']);
    expect(old.items[1].progress, 5000);
    expect(old.page, 3);
    final fail = TvFeed(Channel.mine, 0)..error = 'offline';
    expect(old.applyRecentHistory(fail, 1), isNull);
    expect(old.items, hasLength(4));
    final filtered = TvFeed(Channel.mine, 0, librarySearch: 'filter')
      ..items.add(const TvItem('E', historyKey: 'ugc_5'));
    expect(old.applyRecentHistory(filtered, 1), isNull);
    head.more = false;
    expect(old.applyRecentHistory(head, 3), 1);
    expect(old.items, hasLength(2));
    expect(old.more, isFalse);
  });
  test('folder visibility and deletion overlap use real attributes and unique resources', () {
    final unknown = TvItem.favoriteFolder(FavFolderInfo.fromJson({'id': 3}));
    expect(unknown.defaultFolder, isFalse);
    expect(unknown.badge, '收藏夹');
    final fixed = TvItem.favoriteFolder(
      FavFolderInfo.fromJson({'id': 4, 'attr': 0}),
    );
    expect(fixed.defaultFolder, isTrue);
    expect(fixed.badge, contains('公开'));
    final private = TvItem.favoriteFolder(
      FavFolderInfo.fromJson({'id': 5, 'attr': 3}),
    );
    expect(private.defaultFolder, isFalse);
    expect(private.badge, contains('私密'));
    final feed = TvFeed(Channel.mine, 2, folder: private)
      ..page = 5
      ..accountForRemoval(['1:2'])
      ..accountForRemoval(['1:2', '2:2']);
    expect(feed.nextPage, 4);
    feed.accountForRemoval(List.generate(24, (i) => '$i:2'));
    expect(feed.nextPage, 4);
    feed.accountForRemoval(['100:2']);
    expect(feed.nextPage, 3);
  });

  test(
    'cache folder survives restart, a disconnected drive is not recreated',
    () async {
      final custom = await scratch.createTemp('external-');
      final preferred = path.join(scratch.path, 'default');
      Future<String> resolve() => resolveDownloadRoot(
        saved: custom.path,
        preferred: preferred,
        fallback: defDownloadPath,
      );
      expect(await resolve(), custom.path);
      expect(await custom.list().isEmpty, isTrue);
      await custom.delete();
      expect(await resolve(), preferred);
      expect(custom.existsSync(), isFalse);
      await custom.create();
      expect(await resolve(), custom.path);
      expect(await canUseDownloadRoot('relative'), isFalse);
    },
  );

  test(
    'local reply history toggles immediately and retains previous records',
    () async {
      await GStorage.recordReplies(true);
      await GStorage.reply!.put('1', Uint8List.fromList([1]));
      await GStorage.recordReplies(false);
      expect(Pref.saveReply, isFalse);
      expect(GStorage.reply, isNull);
      await GStorage.recordReplies(true);
      expect(GStorage.reply!.get('1'), [1]);
    },
  );

  Future<void> mount(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1920, 810);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('piliplus.tv/device'),
      (call) async =>
          call.method == 'consumeUpdateTap' ? false : <String, dynamic>{},
    );
    await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: page)));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  for (final columns in [3, 4, 5]) {
    testWidgets(
      'featured and first row keep bylines with $columns columns on a wide TV',
      (tester) async {
        await tester.runAsync(() async {
          await GStorage.setting.putAll({
            'tv.start': Channel.home.index,
            'tvColumns': columns,
            'tv.collapse': columns != 5,
          });
        });
        await mount(tester, const TvHome());
        expect(find.text('今日精选'), findsOneWidget);
        expect(find.text('充电专属'), findsOneWidget);
        const firstRow = 6;
        final boundary = tester.getRect(find.byType(CustomScrollView).first);
        final badge = tester.getRect(find.text('今日精选'));
        final label = tester.getRect(find.text('立即播放'));
        expect(badge.top, greaterThan(boundary.top + 1));
        expect(label.top, greaterThan(boundary.top + 1));
        expect(label.bottom, lessThan(tester.getRect(find.text('为你推荐')).top));
        for (int i = firstRow; i < firstRow + columns; ++i) {
          expect(
            tester.getRect(find.text(author(i))).bottom,
            lessThanOrEqualTo(boundary.bottom + .5),
          );
        }
        expect(tester.takeException(), isNull);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(tester.widget<Text>(find.text(title(firstRow))).maxLines, 2);
        expect(
          tester.getRect(find.text(author(firstRow))).bottom,
          lessThanOrEqualTo(boundary.bottom),
        );
        await press(tester, LogicalKeyboardKey.arrowUp);
        await press(tester, LogicalKeyboardKey.arrowRight);
        expect(find.text(title(2)), findsOneWidget);
        expect(find.text('充电专属'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(
          () => GStorage.setting.putAll({
            'tv.start': Channel.settings.index,
            'tvColumns': 4,
            'tv.collapse': false,
          }),
        );
      },
    );
  }

  testWidgets('a remapped long OK advertises menu hold for more actions', (
    tester,
  ) async {
    await tester.runAsync(
      () => GStorage.setting.putAll({
        'tv.start': Channel.home.index,
        'tv.holdCard': 3,
        'tv.collapse': true,
      }),
    );
    addTearDown(
      () => GStorage.setting.putAll({
        'tv.start': Channel.settings.index,
        'tv.holdCard': 0,
        'tv.collapse': false,
      }),
    );
    await mount(tester, const TvHome());
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('长按菜单查看更多操作'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('当前视频操作'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'all TV settings sections support the largest font and UI scale',
    (tester) async {
      await mount(tester, const TvHome());
      expect(tvUsesExo, isTrue);
      expect(find.text('启动页面'), findsWidgets);
      final option = tester.widget<Text>(find.text('启动页面').first);
      await tester.pump(const Duration(seconds: 31));
      expect(
        tester.widget<Text>(find.text('启动页面').first),
        same(option),
        reason: 'A clock tick must not rebuild the active page',
      );
      await press(tester, LogicalKeyboardKey.arrowUp);
      for (final section in TvSettingSection.values) {
        if (section.index != 0) {
          await press(tester, LogicalKeyboardKey.arrowRight);
        }
        expect(
          find.text(section.description),
          findsOneWidget,
          reason: section.title,
        );
        final label = find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.text(section.title),
            )
            .first;
        final viewport = tester.getRect(
          find
              .ancestor(of: label, matching: find.byType(SingleChildScrollView))
              .first,
        );
        final rect = tester.getRect(label);
        expect(
          rect.left,
          greaterThanOrEqualTo(viewport.left - .5),
          reason: section.title,
        );
        expect(
          rect.right,
          lessThanOrEqualTo(viewport.right + .5),
          reason: section.title,
        );
        if (section == TvSettingSection.general) {
          expect(find.text('首页封面点击行为'), findsWidgets);
        }
        expect(tester.takeException(), isNull, reason: section.title);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  final focusedSetting = find.byKey(const ValueKey('tv-setting-focused'));

  void expectVisibleSetting(WidgetTester tester, {String? label}) {
    expect(focusedSetting, findsOneWidget);
    final row = tester.getRect(focusedSetting);
    final list = tester.getRect(
      find.ancestor(of: focusedSetting, matching: find.byType(ListView)),
    );
    expect(row.top, greaterThanOrEqualTo(list.top - .5), reason: label);
    expect(row.bottom, lessThanOrEqualTo(list.bottom + .5), reason: label);
    if (label != null) {
      expect(
        find.descendant(of: focusedSetting, matching: find.text(label)),
        findsOneWidget,
      );
    }
  }

  testWidgets('returning from the settings rail focuses the active tab first', (
    tester,
  ) async {
    await mount(tester, const TvHome());
    expect(focusedSetting, findsNothing);
    expect(find.byType(TvBrand), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleSetting(tester, label: '首页栏目排序');
    for (final enter in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
    ]) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, enter);
      expect(focusedSetting, findsNothing);
      expect(find.text(TvSettingSection.layout.description), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text(TvSettingSection.style.description), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.enter);
      expectVisibleSetting(tester, label: '首页栏目排序');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('held up and down keep the whole selected row in every frame', (
    tester,
  ) async {
    await mount(tester, const TvHome());
    const down = LogicalKeyboardKey.arrowDown;
    const up = LogicalKeyboardKey.arrowUp;
    for (int i = 0; i < TvSettingSection.danmaku.index; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    await press(tester, down);
    expectVisibleSetting(tester, label: '弹幕开关');
    final list = tester.widget<ListView>(
      find.ancestor(of: focusedSetting, matching: find.byType(ListView)),
    );
    final rows = list.childrenDelegate.estimatedChildCount!;
    expect(rows, greaterThan(15));
    Future<void> hold(
      LogicalKeyboardKey key,
      int steps, {
      int burst = 1,
    }) async {
      for (int i = 0; i < steps; i++) {
        if (i == 0) {
          await tester.sendKeyDownEvent(key);
        } else {
          await tester.sendKeyRepeatEvent(key);
        }
        // Some TV remotes deliver several repeats between frames.
        if ((i + 1) % burst == 0 || i == steps - 1) {
          await tester.pump(const Duration(milliseconds: 16));
          expectVisibleSetting(tester);
        }
      }
      await tester.sendKeyUpEvent(key);
    }

    await hold(down, rows + 4);
    expectVisibleSetting(tester, label: '屏蔽高级弹幕');
    await hold(up, 10, burst: 3);
    await hold(down, 10, burst: 2);
    expectVisibleSetting(tester, label: '屏蔽高级弹幕');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedSetting, findsNothing);
    await press(tester, down);
    expectVisibleSetting(tester, label: '屏蔽高级弹幕');
    await hold(up, rows - 1);
    expectVisibleSetting(tester, label: '弹幕开关');
    await press(tester, up);
    expect(focusedSetting, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'settings retain category focus when automatic switching is off',
    (
      tester,
    ) async {
      await tester.runAsync(
        () => GStorage.setting.put('tv.followFocus', false),
      );
      addTearDown(() => GStorage.setting.put('tv.followFocus', true));
      await mount(tester, const TvHome());
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowRight);
      for (int i = 0; i < TvSettingSection.controls.index; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(find.text(TvSettingSection.general.description), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expectVisibleSetting(tester, label: '控制栏按钮');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('each moved setting is reachable in exactly one category', (
    tester,
  ) async {
    await mount(tester, const TvHome());
    final locations = <String, List<TvSettingSection>>{};
    for (final section in TvSettingSection.values) {
      if (section.index > 0) await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowDown);
      final list = tester.widget<ListView>(
        find.ancestor(of: focusedSetting, matching: find.byType(ListView)),
      );
      final count = list.childrenDelegate.estimatedChildCount!;
      for (int i = 0; i < count; i++) {
        if (i > 0) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump(const Duration(milliseconds: 16));
        }
        expectVisibleSetting(tester);
        final label = tester
            .widget<Text>(
              find
                  .descendant(of: focusedSetting, matching: find.byType(Text))
                  .first,
            )
            .data!;
        locations.putIfAbsent(label, () => []).add(section);
      }
      await press(tester, LogicalKeyboardKey.escape);
    }
    const expected = <TvSettingSection, List<String>>{
      .general: ['首页封面点击行为', '清空搜索历史'],
      .layout: ['首页精选大图', '视频网格'],
      .style: ['全屏显示', '避开屏幕缺口'],
      .remote: ['快进/快退时长', '返回键焦点'],
      .player: ['自动续播', '番剧片头/片尾跳过类型'],
      .controls: ['控制栏按钮', '底部进度条展示', '在线人数常驻'],
      .video: ['超分辨率', '音量均衡'],
      .live: ['直播弹幕', 'SuperChat (醒目留言) 显示类型'],
      .interaction: ['发评反诈', 'Live Photo', '关注列表排序'],
      .system: ['检查更新', '缓存管理'],
    };
    for (final section in expected.entries) {
      for (final label in section.value) {
        expect(locations[label], [section.key], reason: label);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resizing the UI keeps the active setting and value in view', (
    tester,
  ) async {
    await tester.runAsync(() => GStorage.setting.put('tv.scale', .85));
    await mount(tester, const TvHome());
    await press(tester, LogicalKeyboardKey.arrowUp);
    for (int i = 0; i < TvSettingSection.style.index; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    for (int i = 0; i <= 4; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expectVisibleSetting(tester, label: '界面缩放');
    // The option writes Hive after the dialog resolves. Start the callback
    // in real async time so its file write can finish before teardown.
    await tester.runAsync(() => tester.sendKeyEvent(LogicalKeyboardKey.enter));
    await tester.pumpAndSettle();
    for (int i = 0; i < 5; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    await tester.runAsync(() => tester.sendKeyEvent(LogicalKeyboardKey.enter));
    await tester.pumpAndSettle();
    expect(TvLook.scale, 1.1);
    final label = find
        .ancestor(of: find.text('界面缩放'), matching: find.byType(ListView))
        .first;
    final rect = tester.getRect(
      find.descendant(of: label, matching: find.text('界面缩放')),
    );
    final viewport = tester.getRect(label);
    expect(rect.top, greaterThanOrEqualTo(viewport.top));
    expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Future<void> mountHistory(
    WidgetTester tester, {
    bool card = false,
    bool live = false,
  }) async {
    final role = AccountType.heartbeat.index;
    final old = Accounts.accountMode[role];
    await tester.runAsync(() async {
      historyHasCard = card;
      await GStorage.setting.putAll({
        'tv.start': Channel.mine.index,
        'tv.tabs.mine': live ? [8, 0] : [0, 8],
        'tv.holdCard': card ? 3 : 0,
        'tv.followFocus': false,
      });
      Accounts.accountMode[role] = LoginAccount(
        BiliCookieJar.fromJson({
          'DedeUserID': '1000100000000001',
          'buvid3': 'test',
        }),
        null,
        null,
        null,
        'test',
      );
    });
    addTearDown(() async {
      Accounts.accountMode[role] = old;
      historyHasCard = false;
      await GStorage.setting.delete('tv.tabs.mine');
      await GStorage.setting.putAll({
        'tv.start': Channel.settings.index,
        'tv.holdCard': 0,
        'tv.followFocus': true,
      });
    });
    calls.clear();
    await mount(tester, const TvHome());
    expect(calls, contains(Api.historyList));
  }

  Future<void> holdHistoryKey(
    WidgetTester tester,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(key);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.sendKeyRepeatEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'history menu hold searches once, tap refreshes, tab OK retains tools',
    (tester) async {
      await mountHistory(tester, card: true);
      const menu = LogicalKeyboardKey.contextMenu;
      expect(find.text('上次观看的视频'), findsOneWidget);
      expect(find.text('长按菜单搜索 · 页签长按确认管理'), findsOneWidget);
      await holdHistoryKey(tester, menu);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('快捷操作'), findsNothing);
      expect(calls.where((s) => s == Api.historyList), hasLength(1));
      await tester.enterText(find.byType(TextField), '测试 UP 主');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(calls.where((s) => s == Api.searchHistory), hasLength(1));
      await holdHistoryKey(tester, menu);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '测试 UP 主',
      );
      Navigator.of(tester.element(find.byType(TextField))).pop();
      await tester.pumpAndSettle();
      expect(find.text('返回清除'), findsOneWidget);
      expect(calls.where((s) => s == Api.searchHistory), hasLength(1));
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, menu);
      expect(calls.where((s) => s == Api.historyList), hasLength(3));
      expect(find.byType(TextField), findsNothing);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await holdHistoryKey(tester, LogicalKeyboardKey.enter);
      expect(find.text('批量删除'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      await holdHistoryKey(tester, menu);
      expect(find.byType(TextField), findsOneWidget);
      Navigator.of(tester.element(find.byType(TextField))).pop();
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await holdHistoryKey(tester, menu);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('快捷操作'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'empty live history opens all-history search and returns to the live list',
    (tester) async {
      await mountHistory(tester, live: true);
      await holdHistoryKey(tester, LogicalKeyboardKey.contextMenu);
      expect(find.text('搜索全部观看记录'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '直播');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('返回清除'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('返回清除'), findsNothing);
      expect(calls.where((s) => s == Api.historyList), hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'empty history supports long OK, edit and back to unfiltered results',
    (tester) async {
      await mountHistory(tester);
      expect(find.text('这里暂时没有内容'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('搜索观看记录'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.enter);
      const word = '完整的观看记录检索关键字，用于最长的窄屏标签不越界';
      await tester.enterText(find.byType(TextField), word);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(calls, contains(Api.searchHistory));
      expect(find.text(word), findsOneWidget);
      expect(find.text('返回清除'), findsOneWidget);
      expect(find.text('重新搜索'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        word,
      );
      Navigator.of(tester.element(find.byType(TextField))).pop();
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('返回清除'), findsNothing);
      expect(calls.where((v) => v == Api.historyList), hasLength(2));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'personal center updates the saved count immediately on clearing a queue',
    (tester) async {
      final key = tvQueueKey;
      final position = TvQueueCheckpoints(key).positionKey;
      final queue = TvPlaylist('测试列表', const [
        TvQueueEntry('BV1uPCvzzEGC', '第一个'),
        TvQueueEntry('BV1xx411c7mD', '第二个'),
      ]);
      await tester.runAsync(
        () => GStorage.setting.putAll({
          'tv.start': Channel.mine.index,
          key: TvQueueSnapshot(queue, 0, 123, 3000).record,
          position: {'index': 0},
          'tv.queue.another': {
            'items': [1],
          },
        }),
      );
      addTearDown(() async {
        await GStorage.setting.deleteAll([key, position, 'tv.queue.another']);
        await GStorage.setting.put('tv.start', Channel.settings.index);
      });
      await mount(tester, const TvHome());
      await press(tester, LogicalKeyboardKey.arrowUp);
      for (int i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(find.text('已保存 2 项'), findsOneWidget);
      expect(find.textContaining('清除本机队列。'), findsOneWidget);

      // The first key opens a route whose async completion writes to the
      // real temporary Hive box. Keep that whole chain on the IO clock.
      Future<void> confirm() async {
        await tester.runAsync(
          () => tester.sendKeyEvent(LogicalKeyboardKey.enter),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
      }

      Future<void> openClear() async {
        await confirm();
        expect(find.text('清除本机队列'), findsOneWidget);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await confirm();
        expect(find.text('清除播放队列'), findsOneWidget);
      }

      await openClear();
      await confirm(); // Default focus is Cancel.
      expect(GStorage.setting.containsKey(key), isTrue);
      expect(find.text('已保存 2 项'), findsOneWidget);
      await openClear();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await confirm();
      await tester.runAsync(GStorage.setting.flush);
      await tester.pumpAndSettle();
      expect(find.text('暂无队列'), findsOneWidget);
      expect(find.textContaining('无痕模式不保存队列'), findsOneWidget);
      expect(GStorage.setting.containsKey(key), isFalse);
      expect(GStorage.setting.containsKey(position), isFalse);
      expect(GStorage.setting.containsKey('tv.queue.another'), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('top tabs', () {
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    const down = LogicalKeyboardKey.arrowDown;
    const up = LogicalKeyboardKey.arrowUp;
    const ok = LogicalKeyboardKey.enter;
    const menu = LogicalKeyboardKey.contextMenu;
    const back = LogicalKeyboardKey.escape;

    Future<void> start(
      WidgetTester tester, [
      Map<String, dynamic>? prefs,
    ]) async {
      final settings = {'tv.start': Channel.home.index, ...?prefs};
      final box = GStorage.setting;
      final original = {
        for (final k in settings.keys)
          if (box.containsKey(k)) k: box.get(k),
      };
      addTearDown(() async {
        for (final gate in [hotGate, recommendationGate]) {
          if (gate != null && !gate.isCompleted) gate.complete();
        }
        hotGate = recommendationGate = null;
        hotUnavailable = false;
        await box.deleteAll(
          settings.keys.where((k) => !original.containsKey(k)),
        );
        await box.putAll(original);
      });
      await tester.runAsync(() => box.putAll(settings));
      calls.clear();
      hotPages.clear();
      await mount(tester, const TvHome());
    }

    Future<void> keys(
      WidgetTester tester,
      List<LogicalKeyboardKey> events,
    ) async {
      for (final key in events) {
        await press(tester, key);
      }
    }

    int recommendations() =>
        calls.where((v) => v == Api.recommendListWeb).length;
    double offset(WidgetTester tester) => tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!
        .offset;

    testWidgets(
      'first recommendation failure offers retry and retains recovered content',
      (tester) async {
        recommendationUnavailable = true;
        addTearDown(() => recommendationUnavailable = false);
        await start(tester, {SettingBoxKey.enableSaveLastData: true});
        expect(find.text('重新加载'), findsOneWidget);
        recommendationUnavailable = false;
        await press(tester, ok);
        expect(recommendations(), 2);
        expect(find.text('重新加载'), findsNothing);
        recommendationUnavailable = true;
        await press(tester, menu);
        expect(recommendations(), 3);
        expect(find.text('重新加载'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('opening settings from home handles repeats before layout', (
      tester,
    ) async {
      await start(tester, {'tv.collapse': true});
      await keys(tester, [left, for (int i = 0; i < 6; i++) down, ok]);
      expect(find.text(TvSettingSection.general.description), findsOneWidget);
      expect(focusedSetting, findsNothing);
      // Move onto the longest list and hold down before it is attached.
      for (int i = 0; i < TvSettingSection.danmaku.index; i++) {
        await tester.sendKeyEvent(right);
      }
      await tester.sendKeyDownEvent(down);
      for (int i = 0; i < 12; i++) {
        await tester.sendKeyRepeatEvent(down);
      }
      await tester.sendKeyUpEvent(down);
      await tester.pump(const Duration(milliseconds: 16));
      expectVisibleSetting(tester, label: '显示高赞弹幕图标');
      await keys(tester, [back, right, left, down]);
      expectVisibleSetting(tester, label: '显示高赞弹幕图标');
      for (final size in [const Size(1440, 1080), const Size(1920, 810)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expectVisibleSetting(tester, label: '显示高赞弹幕图标');
      }
      expect(recommendations(), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'round trips keep the featured slide and only explicit actions refresh',
      (tester) async {
        await start(tester);
        await keys(tester, [right, up, right]);
        expect(find.text('热门-1'), findsOneWidget);
        await keys(tester, [left, right, left, down]);
        expect(find.text(title(2)), findsOneWidget);
        expect(recommendations(), 1);
        expect(hotPages, [1]);

        await keys(tester, [up, right, ok]);
        expect(hotPages, [1, 1]);
        await keys(tester, [up, left, menu]);
        expect(recommendations(), 2);
        expect(find.text(title(1)), findsOneWidget);
        await keys(tester, [right, left]);
        expect(hotPages, [1, 1]);
        expect(recommendations(), 2);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'page two and scroll position survive both tab and rail changes',
      (tester) async {
        await start(tester);
        await keys(tester, [
          up,
          right,
          down,
          down,
          down,
          down,
          down,
          down,
          down,
        ]);
        expect(hotPages, [1, 2]);
        final at = offset(tester);
        expect(at, greaterThan(0));
        await keys(tester, [back, left, right]);
        expect(offset(tester), at);
        await keys(tester, [back, down, down, down, ok, left, up, up, up, ok]);
        expect(offset(tester), at);
        await press(tester, down);
        expect(offset(tester), greaterThan(at));
        expect(hotPages, [1, 2]);
        expect(recommendations(), 1);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a failed refresh preserves the visible page until a retry succeeds',
      (tester) async {
        await start(tester, {SettingBoxKey.enableSaveLastData: false});
        await keys(tester, [up, right, for (int i = 0; i < 7; i++) down]);
        expect(hotPages, [1, 2]);
        final at = offset(tester);
        expect(at, greaterThan(0));
        hotUnavailable = true;
        await press(tester, menu);
        expect(hotPages, [1, 2, 1]);
        expect(offset(tester), at);
        await keys(tester, [back, left, right]);
        expect(offset(tester), at);
        hotUnavailable = false;
        await press(tester, menu);
        expect(hotPages, [1, 2, 1, 1]);
        expect(offset(tester), 0);
        expect(find.text('热门-1'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a slow first page becomes retryable without accepting a stale response',
      (tester) async {
        await start(tester);
        final gate = hotGate = Completer<void>();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });
        await press(tester, up);
        await tester.sendKeyEvent(right);
        await tester.pump();
        await tester.pump(const Duration(seconds: 4));
        expect(find.text('重新加载'), findsNothing);
        await tester.sendKeyEvent(menu);
        await tester.pump();
        expect(hotPages, [1]);
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('重新加载'), findsOneWidget);

        hotGate = null;
        await press(tester, menu);
        expect(hotPages, [1, 1]);
        expect(find.text('热门-1'), findsOneWidget);
        expect(find.text('重新加载'), findsNothing);
        hotUnavailable = true;
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('热门-1'), findsOneWidget);
        expect(hotPages, [1, 1]);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a pending first load is shared and cannot overwrite another tab',
      (tester) async {
        await start(tester);
        final gate = hotGate = Completer<void>();
        await press(tester, up);
        for (final key in [right, left, right, menu, left]) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pump();
        }
        expect(hotPages, [1]);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text(title(1)), findsOneWidget);
        await press(tester, right);
        expect(find.text('热门-1'), findsOneWidget);
        expect(hotPages, [1]);
        expect(recommendations(), 1);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a refresh that finishes in the background only replaces its own tab',
      (tester) async {
        await start(tester, {SettingBoxKey.enableSaveLastData: true});
        await keys(tester, [right, up]);
        expect(find.text(title(2)), findsOneWidget);
        final gate = recommendationGate = Completer<void>();
        for (final key in [menu, menu, right]) {
          await tester.sendKeyEvent(key);
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump();
        }
        expect(recommendations(), 2);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('热门-1'), findsOneWidget);
        await press(tester, left);
        expect(find.text(title(1)), findsOneWidget);
        expect(recommendations(), 2);
        expect(hotPages, [1]);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'custom tabs with focus switching off load on entry, not highlight',
      (tester) async {
        await start(tester, {
          'tv.start': Channel.custom.index,
          'tv.custom': true,
          'tv.pages': [0, 1],
          'tv.followFocus': false,
        });
        await keys(tester, [up, right]);
        expect(hotPages, isEmpty);
        await keys(tester, [ok, up, left, down, up, right, ok]);
        expect(find.text('热门-1'), findsOneWidget);
        expect(recommendations(), 1);
        expect(hotPages, [1]);
        await keys(tester, [up, left, menu]);
        expect(recommendations(), 2);
        expect(hotPages, [1]);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'tapping a different tab resumes, tapping the active one refreshes',
      (tester) async {
        await start(tester);
        Future<void> tap(String label) async {
          await tester.tap(find.text(label).first);
          await tester.pumpAndSettle();
        }

        await tap('热门');
        await tap('推荐');
        expect(find.text(title(1)), findsOneWidget);
        await tap('热门');
        expect(hotPages, [1]);
        await tap('热门');
        expect(hotPages, [1, 1]);
        expect(recommendations(), 1);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  testWidgets(
    'returning to live restores the grid until OK on live or menu refreshes it',
    (tester) async {
      await tester.runAsync(
        () => GStorage.setting.put('tv.start', Channel.home.index),
      );
      addTearDown(
        () => GStorage.setting.put('tv.start', Channel.settings.index),
      );
      const left = LogicalKeyboardKey.arrowLeft;
      const down = LogicalKeyboardKey.arrowDown;
      const up = LogicalKeyboardKey.arrowUp;
      const ok = LogicalKeyboardKey.enter;
      const menu = LogicalKeyboardKey.contextMenu;
      Future<void> keys(List<LogicalKeyboardKey> events) async {
        for (final key in events) {
          await press(tester, key);
        }
      }

      int count(String path) => calls.where((v) => v == path).length;
      double offset() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels;

      calls.clear();
      await mount(tester, const TvHome());
      expect(count(Api.recommendListWeb), 1);
      await keys([left, down, down, down]);
      expect(count(Api.liveFeedIndex), 0);
      await keys([ok]);
      expect(count(Api.liveFeedIndex), 1);
      expect(find.text('room-1'), findsWidgets);
      await keys([down, down, down]);
      final saved = offset();
      expect(saved, greaterThan(0));
      await keys([left, up, up, up, ok]);
      expect(count(Api.recommendListWeb), 1);
      expect(offset(), 0);
      await keys([left, down, down, down, ok]);
      expect(count(Api.liveFeedIndex), 1);
      expect(offset(), saved);
      await keys([left]);
      final grid = tester.element(find.byType(CustomScrollView));
      final refresh = liveGate = Completer<void>();
      addTearDown(() {
        if (!refresh.isCompleted) refresh.complete();
        liveGate = null;
      });
      for (final key in [ok, menu]) {
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(offset(), saved);
        expect(tester.element(find.byType(CustomScrollView)), same(grid));
      }
      expect(count(Api.liveFeedIndex), 2);
      refresh.complete();
      liveGate = null;
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(CustomScrollView)), same(grid));
      expect(offset(), 0);
      await keys([left, up, up, up, ok, left, down, down, down, menu]);
      expect(count(Api.liveFeedIndex), 3);
      expect(count(Api.recommendListWeb), 1);
      final background = liveGate = Completer<void>();
      await tester.sendKeyEvent(menu);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(count(Api.liveFeedIndex), 4);
      for (final key in [up, up, up, ok]) {
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(milliseconds: 250));
      }
      background.complete();
      liveGate = null;
      await tester.pumpAndSettle();
      expect(count(Api.recommendListWeb), 1);
      await keys([left, down, down, down, ok]);
      expect(find.text('room-1'), findsWidgets);
      expect(count(Api.liveFeedIndex), 4);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a pending live request survives switching away and back',
    (tester) async {
      await tester.runAsync(
        () => GStorage.setting.put('tv.start', Channel.home.index),
      );
      final gate = liveGate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
        liveGate = null;
        return GStorage.setting.put('tv.start', Channel.settings.index);
      });
      const left = LogicalKeyboardKey.arrowLeft;
      const down = LogicalKeyboardKey.arrowDown;
      const up = LogicalKeyboardKey.arrowUp;
      const ok = LogicalKeyboardKey.enter;
      const menu = LogicalKeyboardKey.contextMenu;
      calls.clear();
      await mount(tester, const TvHome());
      for (final key in [
        left,
        down,
        down,
        down,
        menu,
        up,
        up,
        up,
        ok,
        left,
        down,
        down,
        down,
        ok,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
      }
      expect(calls.where((v) => v == Api.liveFeedIndex), hasLength(1));
      expect(calls.where((v) => v == Api.recommendListWeb), hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('room-1'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'browsing the side rail preserves the selected settings without making feed calls',
    (tester) async {
      await mount(tester, const TvHome());
      await press(tester, LogicalKeyboardKey.arrowLeft);
      calls.clear();
      for (int n = 0; n < 7; n++) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(calls, isEmpty);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('启动页面'), findsWidgets);
      expect(focusedSetting, findsNothing);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text(TvSettingSection.layout.description), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'long pinned searches stay in the tab viewport without triggering requests on focus',
    (tester) async {
      const keyword = '这是一个很长的自定义搜索标签，用于检查窄屏电视的大号字体以及搜索筛选条件';
      final base =
          4 +
          [
            Channel.home,
            Channel.cinema,
            Channel.live,
            Channel.dynamicFeed,
            Channel.mine,
            Channel.zone,
          ].fold<int>(
            0,
            (n, ch) =>
                n +
                switch (ch) {
                  Channel.mine => 7,
                  Channel.dynamicFeed => 2,
                  _ => ch.tabs('').length,
                },
          );
      // Start on Personal center so moving the highlight cannot be confused
      // with a request from an already selected search.
      final personal =
          Channel.home.tabs('').length +
          Channel.cinema.tabs('').length +
          Channel.live.tabs('').length +
          2 +
          5;
      await tester.runAsync(
        () => GStorage.setting.putAll({
          'tv.start': Channel.custom.index,
          'tv.custom': true,
          'tv.pages': [personal, base, 1, 2, 3, 4, 0],
          'tv.followFocus': false,
          'tv.pinnedSearches': ['1:$keyword'],
        }),
      );
      await mount(tester, const TvHome());
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowRight);
      final label = find.textContaining('$keyword ·');
      expect(label, findsOneWidget);
      expect(tester.widget<Text>(label).overflow, TextOverflow.ellipsis);
      calls.clear();
      for (int i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
      }
      for (int i = 0; i < 5; i++) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(calls, isEmpty);
      final viewport = tester.getRect(
        find
            .ancestor(of: label, matching: find.byType(SingleChildScrollView))
            .first,
      );
      expect(
        tester.getRect(label).right,
        lessThanOrEqualTo(viewport.right + .5),
      );
      expect(
        tester.getRect(label).left,
        greaterThanOrEqualTo(viewport.left - .5),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => GStorage.setting.putAll({
          'tv.start': Channel.settings.index,
          'tv.custom': false,
          'tv.followFocus': true,
        }),
      );
    },
  );

  testWidgets(
    'TV QR, password, SMS and Cookie tabs remain reachable on a small display',
    (tester) async {
      TvLook.mode = 1;
      TvLook.font = 1.15;
      TvLook.scale = 1.1;
      await mount(tester, const TvLogin());
      for (final method in ['扫码登录', '密码登录', '短信登录', 'Cookie登录']) {
        if (method != '扫码登录') {
          await press(tester, LogicalKeyboardKey.arrowRight);
        }
        expect(find.text(method), findsOneWidget);
        expect(tester.takeException(), isNull, reason: method);
      }
      await tester.pump(const Duration(seconds: 4));
      expect(calls.where((v) => v == Api.qrcodePoll), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

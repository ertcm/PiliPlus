import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/models/dynamics/result.dart'
    show DynamicItemModel, DynamicsDataModel;
import 'package:PiliPlus/pages/tv/dynamic_content.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/models/member/tags.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Map<String, dynamic> payload;
  final requests = <RequestOptions>[];
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('tv-dynamics-');
    appSupportDirPath = tmpDirPath = root.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'fixture',
    });
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          handler.resolve(
            Response<dynamic>(
              requestOptions: request,
              statusCode: 200,
              data: requests.length > 6
                  ? {'code': -1, 'message': 'too many requests'}
                  : payload,
            ),
          );
        },
      ),
    );
  });
  setUp(requests.clear);
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await root.delete(recursive: true);
  });
  Map<String, dynamic> post(
    Map<String, dynamic> major, {
    Object? id = '151',
    String? text,
    Map<String, dynamic>? original,
  }) => {
    'id_str': id,
    'orig': ?original,
    'modules': {
      'module_dynamic': {
        if (text != null) 'desc': {'text': text},
        'major': major,
      },
    },
  };
  final album = post({
    'opus': {
      'title': '这是原文',
      'summary': {
        'text': '图片和[笑]',
        'rich_text_nodes': [
          {
            'text': '[笑]',
            'emoji': {'size': 2, 'icon_url': '//i0.hdslb.com/emoji.png'},
          },
        ],
      },
      'pics': [
        {
          'url': '',
          'src': '//i0.hdslb.com/post.jpg',
          'live_url': '//cn.example/clip.mp4',
        },
        {'url': 'https://i0.hdslb.com/post.jpg'},
        {'url': 'file:///test'},
      ],
    },
  }, id: 2233);
  TvDynamicContent parse(Map<String, dynamic> map) =>
      TvDynamicContent(DynamicItemModel.fromJson(map));

  test('space rows distinguish posts by title or first line and respect blocked cards', () {
    expect(parse(album).headline, '这是原文');
    expect(parse(post({}, text: '一行文字\n还有一行')).headline, '一行文字');
    expect(
      parse(
        post({
          'archive': {'title': '新视频'},
        }, text: '欢迎观看'),
      ).headline,
      '新视频',
    );
    expect(
      parse(
        post({
          'archive': {'title': '新视频'},
          'blocked': {'title': '不可见'},
        }),
      ).headline,
      '不可见',
    );
  });
  test('reposts preserve the original album, native emotes, attribution and distinct opus ID', () {
    final content = parse(post({}, text: '转发附言', original: album));
    expect(content.text, contains('这是原文'));
    expect(content.title, startsWith('转发附言'));
    expect(content.images, ['https://i0.hdslb.com/post.jpg']);
    expect(content.cover, content.images.single);
    expect(content.photos, ['https://cn.example/clip.mp4']);
    expect(content.emotes['[笑]']?.large, true);
    expect(content.opusId, isNull);
    expect(TvDynamicContent(content.original!).opusId, '2233');
    expect(parse(post({'opus': <String, dynamic>{}}, id: '0')).opusId, isNull);
    expect(
      parse(post({'opus': <String, dynamic>{}}, id: '7?id=2')).opusId,
      isNull,
    );
  });
  test('blocked reposts and sources never expose restricted content as image or media actions', () {
    for (final post in [
      parse(
        post({
          'blocked': {'title': '不可见'},
        }, original: album),
      ),
      parse(
        post(
          {},
          original: post({
            'blocked': {'title': '不可见'},
            'opus': {
              'pics': [
                {'url': 'https://i0.hdslb.com/p.png'},
              ],
            },
            'archive': {'aid': 170001},
          }),
        ),
      ),
    ]) {
      expect(post.text, contains('不可见'));
      expect(post.images, isEmpty);
      expect(post.photos, isEmpty);
      expect(post.video, isNull);
      expect(post.cover, isNull);
    }
  });
  test('dynamic cards separate seasons, archived videos, missing metadata and live rooms', () {
    expect(parse(post({'archive': <String, dynamic>{}})).video, isNull);
    expect(
      parse(
        post({
          'ugc_season': {'aid': 170001},
        }),
      ).video?.bvid,
      'BV17x411w7KC',
    );
    expect(
      parse(
        post({
          'pgc': {'epid': '52'},
        }),
      ).series?.ep,
      52,
    );
    expect(
      parse(
        post({
          'courses': {'id': 35},
        }),
      ).series?.season,
      35,
    );
    expect(
      parse(
        post({
          'live': {'id': 23},
        }),
      ).room,
      23,
    );
    expect(
      parse(
        post({
          'live_rcmd': {'content': '{"live_play_info":{"room_id":18}}'},
        }),
      ).room,
      18,
    );
  });

  test(
    'mixed-type space opus records never break neighbours or lose large IDs',
    () async {
      payload = {
        'code': 0,
        'data': {
          'has_more': 1,
          'offset': 987,
          'items': [
            null,
            {},
            {'opus_id': 0},
            {
              'opus_id': 8855,
              'content': '  缩略图  ',
              'cover': {'src': 'image', 'width': '80', 'height': 40},
              'stat': {'like': 3},
            },
            {
              'opus_id': '9223372036854775834',
              'content': 52,
              'cover': false,
              'stat': [],
            },
          ],
        },
      };
      final data = (await MemberHttp.spaceOpus(hostMid: 18, page: 1)).data;
      expect(data.items?.length, 2);
      expect(data.items?.first.cover?.ratio, 0.68);
      expect(data.items?.first.content, '缩略图');
      expect(data.items?.first.stat?.like, '3');
      expect(data.items?.last.opusId, '9223372036854775834');
      expect(data.hasMore, isTrue);
      expect(data.offset, '987');
      final request = requests.single;
      expect(request.headers['referer'], 'https://space.bilibili.com/18/opus');
      expect(request.queryParameters['host_mid'], 18);
      payload = {'code': -400, 'message': 'token=hidden'};
      expect(
        (await MemberHttp.spaceOpus(hostMid: 18, page: 1)).toString(),
        '图文加载失败（-400）',
      );
    },
  );
  test('one invalid live card does not swallow later posts', () {
    final feed = DynamicsDataModel.fromJson({
      'offset': 17,
      'has_more': 1,
      'items': [
        null,
        {},
        post({
          'archive': {'cover': true},
        }),
        post({
          'live_rcmd': {'content': 'not json'},
        }, text: '有效的文字'),
        post({
          'live_rcmd': {
            'content': {
              'live_play_info': {'room_id': 18},
            },
          },
        }),
        album,
      ],
    });
    expect(feed.items?.length, 3);
    expect(TvDynamicContent(feed.items!.first).text, '有效的文字');
    expect(TvDynamicContent(feed.items![1]).room, 18);
    expect(TvDynamicContent(feed.items!.last).opusId, '2233');
    expect(feed.offset, '17');
    expect(feed.hasMore, isTrue);
  });

  test(
    'filtered dynamic pages advance at most once, and reject a repeated cursor',
    () async {
      final previous = DynamicsDataModel.banWordForDyn;
      final enabled = DynamicsDataModel.enableFilter;
      addTearDown(() {
        DynamicsDataModel.banWordForDyn = previous;
        DynamicsDataModel.enableFilter = enabled;
      });
      DynamicsDataModel.banWordForDyn = RegExp('过滤测试');
      DynamicsDataModel.enableFilter = true;
      payload = {
        'code': 0,
        'data': {
          'has_more': true,
          'offset': '10',
          'items': [post({}, text: '过滤测试')],
        },
      };
      final first = (await DynamicsHttp.followDynamic()).data;
      expect(first.items, isEmpty);
      expect(first.hasMore, isTrue);
      expect(requests.length, 1);
      final second = (await DynamicsHttp.followDynamic(offset: first.offset))
          .data;
      expect(second.hasMore, isFalse);
      final other = (await MemberHttp.memberDynamic(
        mid: 42,
        offset: '10',
      )).data;
      expect(other.hasMore, isFalse);
      expect(requests.length, 3);
    },
  );

  LoginAccount memberAccount() => LoginAccount(
    BiliCookieJar.fromJson({'DedeUserID': '9131', 'buvid3': 'test'}),
    null,
    null,
    null,
    'test',
  );
  void signIn() {
    final role = AccountType.main.index;
    final previous = Accounts.accountMode[role];
    addTearDown(() {
      Accounts.accountMode[role] = previous;
    });
    Accounts.accountMode[role] = memberAccount();
  }

  test('an old follow group will not load using a renewed session for the same UID', () async {
    signIn();
    final page = tvGroupMembers(
      MemberTagItemModel(name: '旧分组', tagid: 7, count: 22),
    );
    Accounts.accountMode[AccountType.main.index] = memberAccount();
    await expectLater(page.load(1), throwsStateError);
    expect(requests, isEmpty);
  });

  testWidgets(
    'follow groups request page two after 20 members even without a total',
    (tester) async {
      signIn();
      final group = MemberTagItemModel(name: '测试分组', tagid: 7, count: 22);
      Map<String, dynamic> members(int start, int stop) => {
        'code': 0,
        'data': [
          for (int i = start; i <= stop; i++) {'mid': i, 'uname': '用户 $i'},
        ],
      };
      payload = members(1, 20);
      await tester.pumpWidget(MaterialApp(home: tvGroupMembers(group)));
      await tester.pumpAndSettle();
      expect(find.text('1 / 20 +'), findsOneWidget);
      payload = members(21, 22);
      for (int i = 0; i < 9; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
      }
      expect(find.text('22 / 22'), findsOneWidget);
      final pages = requests.where((r) => r.path == Api.followUpGroup);
      expect(pages.map((r) => r.queryParameters['pn']), [1, 2]);
      expect(pages.last.queryParameters['tagid'], 7);
      expect(pages.last.queryParameters['ps'], 20);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'read full post requests the correct opus without publishing or marking up a repost',
    (tester) async {
      payload = {
        'code': 0,
        'data': {
          'item': {
            'modules': [
              {
                'module_type': 'MODULE_TYPE_CONTENT',
                'module_content': {
                  'paragraphs': [
                    {
                      'text': {
                        'nodes': [
                          {
                            'word': {'words': '详情接口中的完整正文'},
                          },
                        ],
                      },
                    },
                  ],
                },
              },
            ],
          },
        },
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('入口'))),
      );
      final host = tester.element(find.text('入口'));
      showTvDynamic(host, DynamicItemModel.fromJson(album));
      await tester.pumpAndSettle();
      expect(find.text('阅读全文'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(requests.map((r) => r.method), everyElement('GET'));
      final article = requests.singleWhere((r) => r.path == Api.opusDetail);
      expect(article.queryParameters['id'].toString(), '2233');
      expect(
        find.textContaining('详情接口中的完整正文', findRichText: true),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

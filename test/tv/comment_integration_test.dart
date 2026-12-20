import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/tv/comment_card.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show GetMaterialApp;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Discussion extends TvDiscussion {
  _Discussion() : super(oid: 234, type: 1, upMid: 4);
  final offsets = <String>[];
  bool fail = false;
  static const floor = TvComment(
    id: 11,
    root: 0,
    author: 4,
    name: '测试作者',
    text: '楼主的发言',
    children: 2,
  );

  @override
  Future<
    ({TvComment? parent, List<TvComment> items, bool disabled, String next})
  >
  replies({
    required int root,
    required int? dialog,
    required int? focus,
    required bool latest,
    required String offset,
  }) async {
    offsets.add(offset);
    if (fail) throw StateError('gRPC unavailable');
    return (
      parent: floor,
      disabled: false,
      next: switch (offset) {
        '' => 'dup',
        'dup' => 'after',
        _ => '',
      },
      items: [
        TvComment(
          id: offset == 'after' ? 13 : 12,
          root: 11,
          author: 6,
          name: '回帖者',
          text: offset == 'after' ? '下一页内容' : '第一条回复',
        ),
      ],
    );
  }
}

Map<String, dynamic> _comment(int id, {int root = 0, String? text}) => {
  'rpid_str': '$id',
  'mid': 4,
  'parent': root,
  'root': '$root',
  'ctime': 1770000000,
  'rcount': id == 11 ? 2 : 0,
  'like': '3',
  'member': {'mid': 4, 'uname': id == 11 ? '测试作者' : '用户$id'},
  'content': {'message': text ?? '第 $id 条内容', 'jump_url': [], 'members': {}},
};

LoginAccount _login([int mid = 123]) => LoginAccount(
  BiliCookieJar.fromJson({'DedeUserID': '$mid', 'bili_jct': 'fixture'}),
  null,
  null,
  null,
  'fixture',
);
void _as(Account account) {
  Accounts.accountMode[AccountType.main.index] = account;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  FutureOr<Map<String, dynamic>> Function(RequestOptions) response = (_) => {
    'code': -1,
    'message': 'mock initialization',
  };
  final calls = <RequestOptions>[];
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-discussion-');
    appSupportDirPath = scratch.path;
    tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          calls.add(options);
          final result = await response(options);
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: result,
            ),
          );
        },
      ),
    );
  });
  setUp(() async {
    _as(AnonymousAccount());
    calls.clear();
    await GStorage.recordReplies(true);
    await GStorage.reply!.clear();
    response = (_) => {'code': -1, 'message': 'simulated failure'};
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await scratch.delete(recursive: true);
  });

  test(
    'partial metadata does not invalidate the reply or mutate a response',
    () {
      final content = <String, dynamic>{
        'message': '[微笑]',
        'members': [],
        'emote': {
          '[微笑]': {'id': 2, 'webp_url': '//i0.hdslb.com/emoji.webp'},
          '[坏]': null,
        },
        'pictures': [
          {
            'img_src': '//i0.hdslb.com/a.jpg',
            'img_width': 300,
            'img_height': '240',
          },
        ],
      };
      final json = {
        'rpid_str': '123456789000000001',
        'oid': '234',
        'mid': '123',
        'member': {'uname': '作者'},
        'content': content,
      };
      final copy = jsonEncode(json);
      final info = RequestUtils.replyCast(json, type: 1);
      final item = TvDiscussion.saved(info);
      expect(item.id, 123456789000000001);
      expect(item.name, '作者');
      expect(item.pictures, ['https://i0.hdslb.com/a.jpg']);
      expect(item.emotes.keys, ['[微笑]']);
      expect(info.content.pictures.single.imgHeight, 240);
      expect(jsonEncode(json), copy);
    },
  );

  test('success with only an ID preserves thread, mentions and newest-first local history', () async {
    _as(_login());
    var n = 50;
    response = (options) => {
      'code': 0,
      'data': {'rpid_str': '${++n}'},
    };
    for (var i = 0; i < 2; i++) {
      final result = (await VideoHttp.replyAdd(
        type: 1,
        oid: 234,
        message: '@测试 "$i"',
        root: 11,
        parent: 12,
        atNameToMid: {'测试': 45},
      )).data!;
      expect(result.content.atNameToMid['测试']?.toInt(), 45);
      expect(result.mid.toInt(), 123);
      expect(result.parent.toInt(), 12);
    }
    final discussion = _Discussion();
    expect(discussion.mine().map((it) => it.id), [52, 51]);
    expect(discussion.mine().first.text, '@测试 "1"');
    expect(discussion.mine().first.thread, 11);
    _as(_login(456));
    expect(discussion.mine(), isEmpty);
    _as(_login());
    await GStorage.recordReplies(false);
    expect(
      (await VideoHttp.replyDel(type: 1, oid: 234, rpid: 52)).isSuccess,
      isTrue,
    );
    await GStorage.recordReplies(true);
    expect(discussion.mine().single.id, 51);
    expect(calls.map((r) => r.path), [
      Api.replyAdd,
      Api.replyAdd,
      Api.replyDel,
    ]);
  });

  test('an account change during post never files the reply under a different account', () async {
    _as(_login());
    response = (options) {
      _as(_login(456));
      return {
        'code': 0,
        'data': {
          'reply': {'rpid': 123},
        },
      };
    };
    final result = await VideoHttp.replyAdd(type: 1, oid: 234, message: '测试');
    expect(result.isSuccess, isTrue);
    expect(result.data, isNull);
    expect(GStorage.reply!.isEmpty, isTrue);
    expect(calls, hasLength(1));
  });

  test('guest cursor is JSON encoded, checks separate guest, owner and network errors', () async {
    _as(_login());
    const offset = '{"next":"abc\\def"}';
    response = (_) => {
      'code': 0,
      'data': {'replies': []},
    };
    await ReplyHttp.replyList(
      isLogin: false,
      oid: 234,
      nextOffset: offset,
      type: 1,
      page: 1,
    );
    expect(jsonDecode(calls.single.queryParameters['pagination_str']), {
      'offset': offset,
    });
    expect(calls.single.extra['account'], isA<NoAccount>());
    const reply = TvComment(
      id: 12,
      root: 11,
      author: 123,
      name: '本人',
      text: '回复',
    );
    final discussion = _Discussion();
    response = (options) => {
      'code': 0,
      'data': {
        'replies': [
          if (options.extra['account'] is LoginAccount) _comment(12, root: 11),
        ],
        'page': {'size': 20, 'count': 1},
      },
    };
    expect(await discussion.check(reply), VisibilityResult.accountOnly);
    expect(calls[1].extra['account'], isA<NoAccount>());
    expect(calls[1].queryParameters.containsKey('csrf'), isFalse);
    expect(calls[2].extra['account'], same(Accounts.main));
    response = (_) => {'code': -1, 'message': '网络故障'};
    expect(await discussion.check(reply), VisibilityResult.unknown);
  });

  Future<void> mount(
    WidgetTester tester,
    _Discussion discussion, {
    TvComment? thread,
  }) async {
    tester.view.physicalSize = const Size(1920, 810);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TvLook.font = 1.15;
    addTearDown(() => TvLook.font = 1);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: TvComments(discussion: discussion, thread: thread),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  const ok = LogicalKeyboardKey.select,
      down = LogicalKeyboardKey.arrowDown,
      up = LogicalKeyboardKey.arrowUp;

  testWidgets(
    'open thread first, explicitly select a reply to compose, skip duplicate pages',
    (tester) async {
      response = (_) => {
        'code': 0,
        'data': {
          'replies': [
            _comment(11, text: '楼主的&#34;发言&#34;'),
            _comment(22),
            _comment(23, text: '换行\n加长评论内容' * 12),
          ],
        },
      };
      final discussion = _Discussion();
      await mount(tester, discussion);
      expect(find.text('楼主的"发言"', findRichText: true), findsWidgets);
      await key(tester, ok);
      expect(find.text('楼中楼 · 测试作者'), findsOneWidget);
      expect(find.byType(TvDraft), findsNothing);
      expect(find.text('第一条回复', findRichText: true), findsWidgets);
      await key(tester, down);
      expect(discussion.offsets, ['', 'dup', 'after']);
      await key(tester, down);
      final focus = tester
          .widgetList<TvCommentCard>(find.byType(TvCommentCard))
          .where((v) => v.focused)
          .last;
      expect(focus.item.id, 13);
      await key(tester, ok);
      expect(find.byType(TvDraft), findsOneWidget);
      expect(tester.widget<TvDraft>(find.byType(TvDraft)).title, '回复 @回帖者');
      expect(calls.where((it) => it.method == 'POST'), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'HTTP fallback restores the floor and opens the editor only on explicit selection',
    (tester) async {
      response = (_) => {
        'code': 0,
        'data': {
          'root': _comment(11, text: 'HTTP &amp; 详情'),
          'replies': [_comment(22, root: 11)],
          'page': {'num': 1, 'size': 20, 'count': 1},
        },
      };
      final discussion = _Discussion()..fail = true;
      await mount(tester, discussion, thread: _Discussion.floor);
      expect(calls.single.path, Api.replyReplyList);
      expect(find.byType(TvDraft), findsNothing);
      expect(find.text('HTTP & 详情', findRichText: true), findsWidgets);
      await key(tester, up);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, ok);
      expect(tester.widget<TvDraft>(find.byType(TvDraft)).title, '回复 @测试作者');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

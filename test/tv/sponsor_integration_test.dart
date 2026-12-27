import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/loading_state.dart' as state;
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/pages/tv/segment_logic.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  const bv = 'BVtest123456', cid = 205, yt = 'abc_de-12F3';
  late Directory scratch;
  late HttpServer server;
  late int status;
  late Object reply;
  var dropFirst = false;
  final calls = <({String method, Uri uri, Object? body, String? cookie})>[];

  setUpAll(() async {
    SponsorBlock.tvNetwork = (ipv4Only: false, proxy: null);
    scratch = await Directory.systemTemp.createTemp('tv-community-');
    appSupportDirPath = tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final origin = 'http://127.0.0.1:${server.port}';
    await GStorage.setting.putAll({
      SettingBoxKey.blockServer: '$origin/',
      SettingBoxKey.blockUserID: 'local-test',
    });
    expect(SponsorBlock.blockServer, origin);
    server.listen((r) async {
      final raw = await utf8.decoder.bind(r).join();
      calls.add((
        method: r.method,
        uri: r.uri,
        body: raw.isEmpty ? null : jsonDecode(raw),
        cookie: r.headers.value('cookie'),
      ));
      if (dropFirst && calls.length == 1) {
        (await r.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      r.response.statusCode = status;
      if (status == 307) {
        r.response.headers.set('location', '$origin/unexpected');
      }
      r.response.write(reply is String ? reply : jsonEncode(reply));
      await r.response.close();
    });
  });
  setUp(() {
    calls.clear();
    dropFirst = false;
    status = 200;
    reply = [];
  });
  tearDownAll(() async {
    SponsorBlock.tvNetwork = null;
    await server.close(force: true);
    await Hive.close();
    await scratch.delete(recursive: true);
  });

  const row = {
    'cid': cid,
    'category': 'sponsor',
    'actionType': 'mute',
    'UUID': 'alpha',
    'segment': [1.234, 5.642],
    'videoDuration': 20.003,
  };
  test(
    'valid community marks survive malformed data, other parts and duplicates',
    () async {
      reply = [
        false,
        row,
        {},
        {
          ...row,
          'UUID': 'beta',
          'segment': [5, 2],
        },
        {...row, 'cid': '999'},
        {
          ...row,
          'UUID': 'negative',
          'segment': [-1, 0],
        },
        {
          ...row,
          'UUID': 'bad',
          'segment': [1, '2'],
        },
        row,
        {
          ...row,
          'UUID': 'point',
          'category': 'poi_highlight',
          'actionType': 'poi',
          'segment': [5, 5],
        },
      ];
      final result = await SponsorBlock.getSkipSegments(bvid: bv, cid: cid);
      expect(calls.single.uri.path, '/api/skipSegments');
      expect(calls.single.uri.queryParameters, {'videoID': bv, 'cid': '205'});
      expect(calls.single.cookie, isNull);
      expect(result.data.map((v) => v.uuid), ['alpha', 'point']);
      expect(result.data.first.segment, [1234, 5642]);
      expect(result.data.first.actionType, 'mute');
      expect(result.data.first.videoDuration, closeTo(20003, .001));
    },
  );

  test(
    'explicit empty list is different from unreadable or unrelated marks',
    () async {
      expect(
        (await SponsorBlock.getSkipSegments(bvid: bv, cid: cid)).data,
        isEmpty,
      );
      for (final bad in [
        [null, {}],
        [
          {...row, 'cid': 999},
        ],
      ]) {
        reply = bad;
        expect(
          await SponsorBlock.getSkipSegments(bvid: bv, cid: cid),
          isA<state.Error>(),
        );
      }
    },
  );

  test(
    'damaged offline row never removes neighbours or changes their units',
    () {
      final item = SegmentItemModel.fromJson(row);
      final rows = SegmentItemModel.fromCache([
        null,
        {},
        item.toJson(),
        'broken',
        {
          ...item.toJson(),
          'segment': [4],
        },
        {
          ...item.toJson(),
          'UUID': 'b',
          'segment': [0, 0],
        },
      ])!;
      expect(rows.map((v) => v.uuid), ['alpha', 'b']);
      expect(rows.first.segment, [1234, 5642]);
      expect(rows.first.actionType, 'mute');
      expect(SegmentItemModel.fromCache(null), isNull);
      expect(SegmentItemModel.fromCache({}), isNull);
    },
  );

  Future<state.LoadingState<List<SegmentItemModel>>> submit() =>
      SponsorBlock.postSkipSegments(
        bvid: bv,
        cid: cid,
        videoDuration: 20.003,
        segments: [
          (SegmentDraft(1234)
                ..end = 5642
                ..action = ActionType.mute)
              .toPost(),
          (SegmentDraft(8100)..end = 9100).toPost(),
        ],
      );
  test(
    'a single anonymous submission uses seconds on the wire and restores ms',
    () async {
      reply = [
        {'UUID': 'one'},
        'two',
      ];
      final result = await submit();
      expect(calls.single.method, 'POST');
      expect(calls.single.uri.path, '/api/skipSegments');
      expect(calls.single.cookie, isNull);
      final data = calls.single.body! as Map;
      expect(data['videoID'], bv);
      expect(data['cid'], '205');
      expect(data['userID'], 'local-test');
      expect(data['videoDuration'], 20.003);
      expect(data['segments'], [
        {
          'segment': [1.234, 5.642],
          'actionType': 'mute',
          'category': 'sponsor',
        },
        {
          'segment': [8.1, 9.1],
          'actionType': 'skip',
          'category': 'sponsor',
        },
      ]);
      expect(result.data.map((e) => e.uuid), ['one', 'two']);
      expect(result.data.first.segment, [1234, 5642]);
      expect(result.data.first.actionType, 'mute');
    },
  );

  for (final bad in [
    ['one', 'one'],
    ['ok', '  '],
    ['ok'],
    ['ok', {}],
    '<html>error</html>',
  ]) {
    test('ambiguous acknowledgement keeps the draft ($bad)', () async {
      reply = bad;
      final result = await submit();
      expect(result.isSuccess, isFalse);
      expect(calls, hasLength(1));
    });
  }
  for (final code in [307, 403, 404, 409, 429, 500]) {
    test('no redirected or repeated write on $code', () async {
      status = code;
      reply = '<html>error</html>';
      final e = await submit();
      expect(e, isA<state.Error>().having((e) => e.code, 'status', code));
      expect(calls, hasLength(1));
    });
  }
  test('port lookup distinguishes missing and invalid bindings', () async {
    status = 404;
    expect(
      await SponsorBlock.getPortVideo(bvid: bv, cid: cid),
      isA<state.Error>().having((e) => e.code, 'status', 404),
    );
    status = 200;
    reply = {'ytbID': ' '};
    expect(
      (await SponsorBlock.getPortVideo(bvid: bv, cid: cid)).isSuccess,
      isFalse,
    );
    reply = {'ytbID': yt};
    expect((await SponsorBlock.getPortVideo(bvid: bv, cid: cid)).data, yt);
    expect(calls.last.uri.queryParameters, {'videoID': bv, 'cid': '205'});
    expect(calls.last.uri.path, '/api/portVideo');
  });
  test(
    'port writes include duration and need a nonblank result once',
    () async {
      Future<state.LoadingState<String>> send() => SponsorBlock.postPortVideo(
        bvid: bv,
        cid: cid,
        ytbId: yt,
        videoDuration: 20,
      );
      reply = {'UUID': '  '};
      expect((await send()).isSuccess, isFalse);
      reply = {'UUID': 'ok'};
      expect((await send()).data, 'ok');
      expect(calls, hasLength(2));
      expect(calls.last.method, 'POST');
      expect(calls.last.body, {
        'bvID': bv,
        'cid': '205',
        'ytbID': yt,
        'userID': 'local-test',
        'biliDuration': 20,
      });
    },
  );
  test('lost response retries a segment read on a new connection', () async {
    dropFirst = true;
    reply = [row];
    final result = await SponsorBlock.getSkipSegments(bvid: bv, cid: cid);
    expect(result.data.single.uuid, 'alpha');
    expect(calls.map((c) => c.method), ['GET', 'GET']);
    expect(calls.first.uri, calls.last.uri);
  });

  test('lost acknowledgement never resends a vote', () async {
    dropFirst = true;
    final result = await SponsorBlock.voteOnSponsorTime(uuid: 'v1', type: 1);
    expect(result.isSuccess, isFalse);
    expect(calls.single.method, 'POST');
  });

  test('a vote uses only the separate community id', () async {
    reply = 'OK';
    expect(
      (await SponsorBlock.voteOnSponsorTime(uuid: 'v1', type: 1)).isSuccess,
      isTrue,
    );
    expect(calls.single.uri.queryParameters, {
      'UUID': 'v1',
      'type': '1',
      'userID': 'local-test',
    });
    expect(calls.single.cookie, isNull);
    expect(calls.single.method, 'POST');
  });

  test(
    'diagnosis reports recent results without replay or identifiers',
    () async {
      reply = [row];
      await SponsorBlock.getSkipSegments(bvid: bv, cid: cid);
      await SponsorBlock.voteOnSponsorTime(uuid: 'private-vote', type: 1);
      final text = await SponsorBlock.diagnose();
      expect(text, contains('获取片段 · HTTP 200'));
      expect(text, contains('投票 · HTTP 200'));
      expect(text, contains('IPv4   HTTP 200'));
      expect(text, isNot(contains('private-vote')));
      expect(text, isNot(contains('local-test')));
      expect(text, isNot(contains(bv)));
      expect(calls.map((e) => e.method), ['GET', 'POST', 'GET']);
      expect(calls.last.uri.path, '/api/status/uptime');
      expect(calls.last.uri.query, isEmpty);
    },
  );
}

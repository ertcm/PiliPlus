import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus.tv/community');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Directory scratch;
  late Map<String, Object> result;
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-community-native-');
    appSupportDirPath = tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    await GStorage.setting.putAll({
      SettingBoxKey.blockServer: 'https://bsb.prts.cc',
      SettingBoxKey.blockUserID: 'test-only',
    });
    SponsorBlock.tvNetwork = (ipv4Only: true, proxy: null);
  });
  setUp(() {
    SponsorBlock.setPreferV6(false);
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return result;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  tearDownAll(() async {
    SponsorBlock.tvNetwork = null;
    await Hive.close();
    await scratch.delete(recursive: true);
  });

  test('IPv4 direct route returns decoded native segments', () async {
    result = {
      'status': 200,
      'trace': 'TLS 11220ms',
      'body': jsonEncode([
        {
          'cid': 205,
          'category': 'sponsor',
          'actionType': 'skip',
          'UUID': 'alpha',
          'segment': [1, 3],
          'videoDuration': 20,
        },
      ]),
    };
    final r = await SponsorBlock.getSkipSegments(
      bvid: 'BVtest123456',
      cid: 205,
    );
    expect(r.data.single.uuid, 'alpha');
    final args = calls.single.arguments as Map;
    expect(args['post'], false);
    expect(
      args['url'],
      'https://bsb.prts.cc/api/skipSegments?videoID=BVtest123456&cid=205',
    );
  });
  test('native vote preserves parameters and sends no app account', () async {
    result = {'status': 200, 'trace': 'HTTP 30ms', 'body': 'OK'};
    final r = await SponsorBlock.voteOnSponsorTime(uuid: 'test+v/1', type: 1);
    expect(r.isSuccess, isTrue);
    final args = calls.single.arguments as Map;
    expect(args['post'], true);
    expect(Uri.parse(args['url'] as String).queryParameters, {
      'UUID': 'test+v/1',
      'type': '1',
      'userID': 'test-only',
    });
    expect(args['body'], isNull);
  });
  test('lost native acknowledgement never replays a write', () async {
    result = {'unsent': false, 'trace': 'HTTP 超时'};
    final r = await SponsorBlock.voteOnSponsorTime(uuid: 'dummy', type: 0);
    expect(r.toString(), contains('避免重复提交'));
    expect(calls, hasLength(1));
  });
  test('native rate limit is final', () async {
    result = {'status': 429, 'body': '', 'trace': 'HTTP 32ms'};
    final r = await SponsorBlock.voteOnSponsorTime(uuid: 'dummy', type: 0);
    expect(r.toString(), contains('提交太快'));
    expect(calls, hasLength(1));
  });
  test('IPv6 preference is scoped to the community service and changes immediately', () async {
    result = {'status': 200, 'body': '[]', 'trace': 'IPv6 h2'};
    for (final value in [false, true, false]) {
      SponsorBlock.setPreferV6(value);
      await SponsorBlock.getSkipSegments(bvid: 'BVtest', cid: 8);
      expect(calls.last.arguments['preferV6'], value);
      expect(SponsorBlock.tvNetwork?.ipv4Only, isTrue);
    }
    expect(calls, hasLength(3));
  });
  test(
    'same-part reads merge in flight only and route switches invalidate them',
    () async {
      result = {'status': 200, 'body': '[]', 'trace': 'HTTP 80ms'};
      final first = SponsorBlock.getSkipSegments(bvid: 'BVtest', cid: 8);
      final duplicate = SponsorBlock.getSkipSegments(bvid: 'BVtest', cid: 8);
      final other = SponsorBlock.getSkipSegments(bvid: 'BVtest', cid: 9);
      expect(identical(first, duplicate), isTrue);
      expect(identical(first, other), isFalse);
      await Future.wait([first, duplicate, other]);
      expect(calls, hasLength(2));
      await SponsorBlock.getSkipSegments(bvid: 'BVtest', cid: 8);
      expect(calls, hasLength(3));
    },
  );
  test('selecting dual-stack sends one voting operation', () async {
    SponsorBlock.setPreferV6(true);
    result = {'unsent': false, 'trace': 'IPv6 h2 HTTP 超时'};
    final value = await SponsorBlock.voteOnSponsorTime(uuid: 'dummy', type: 1);
    expect(value.toString(), contains('避免重复提交'));
    expect(calls.single.arguments['preferV6'], true);
  });
}

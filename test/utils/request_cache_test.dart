import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/wbi_sign.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('request metadata coalesces, expires by full date and retries after an outage', () async {
    final root = await Directory.systemTemp.createTemp('tv-request-cache-');
    appSupportDirPath = tmpDirPath = root.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    Request();
    addTearDown(() async {
      Request.dio.close(force: true);
      await Hive.close();
      await root.delete(recursive: true);
    });
    var calls = 0, online = false;
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, Api.userInfo);
          calls++;
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: online
                  ? {
                      'data': {
                        'wbi_img': {
                          'img_url': 'https://example.invalid/0123456789abcdef0123456789abcdef.png',
                          'sub_url': 'https://example.invalid/fedcba9876543210fedcba9876543210.png',
                        },
                      },
                    }
                  : {'message': '暂时离线'},
            ),
          );
        },
      ),
    );
    const stamp = LocalCacheKey.timeStamp;
    const value = LocalCacheKey.mixinKey;
    final box = GStorage.localCache;
    final now = DateTime.now();
    final previous = DateTime(
      now.year - 4,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    await box.putAll({stamp: previous, value: 'old'});
    final first = WbiSign.getWbiKeys();
    expect(identical(first, WbiSign.getWbiKeys()), isTrue);
    expect(await first, isEmpty);
    expect(calls, 1);
    expect(box.get(stamp), previous);
    online = true;
    final loaded = await WbiSign.getWbiKeys();
    expect(loaded, isNotEmpty);
    expect(loaded, isNot('old'));
    expect(calls, 2);
    expect(await WbiSign.getWbiKeys(), loaded);
    expect(calls, 2);
    await box.put(stamp, 'invalid');
    expect(await WbiSign.getWbiKeys(), loaded);
    expect(calls, 3);
    await box.put(
      stamp,
      DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch,
    );
    expect(await WbiSign.getWbiKeys(), loaded);
    expect(calls, 4);
    await box.put(value, '');
    expect(await WbiSign.getWbiKeys(), loaded);
    expect(calls, 5);
  });
}

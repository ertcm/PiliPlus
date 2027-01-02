import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  final paths = <String>[];
  var valid = true, confirm = true, ttl = 10;
  Completer<void>? gate;
  LoginAccount make() => LoginAccount(
    BiliCookieJar.fromJson({
      'DedeUserID': '123',
      'bili_jct': 'before',
      'SESSDATA': 'old',
    }),
    'old-access',
    'old-refresh',
    null,
    'test-device',
  );
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-renewal-');
    tmpDirPath = appSupportDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (o, h) async {
          paths.add(o.path);
          final result = switch (o.path) {
            Api.oauthInfo => {'expires_in': ttl, 'mid': 123},
            Api.refreshToken => {
              'status': 0,
              'token_info': {
                'access_token': 'new-access',
                'refresh_token': 'new-refresh',
                'expires_in': 900000,
              },
              'cookie_info': {
                'cookies': [
                  {'name': 'DedeUserID', 'value': valid ? '123' : '987'},
                  {'name': 'bili_jct', 'value': 'updated'},
                  {'name': 'SESSDATA', 'value': 'updated'},
                ],
              },
            },
            _ => null,
          };
          if (o.path == Api.refreshToken) await gate?.future;
          h.resolve(
            Response<dynamic>(
              requestOptions: o,
              statusCode: 200,
              data: {
                'code': o.path == Api.confirmRefresh && !confirm ? -1 : 0,
                'message': 'test',
                'data': result,
              },
            ),
          );
        },
      ),
    );
  });
  setUp(() {
    paths.clear();
    valid = confirm = true;
    ttl = 10;
    gate = null;
  });
  tearDownAll(() async {
    await Hive.close();
    await scratch.delete(recursive: true);
  });
  test('No OAuth call for cookie-only login or long TTL', () async {
    final a = make();
    await LoginAccount(a.cookieJar, null, null).refreshTokenIfNeeded();
    expect(paths, isEmpty);
    ttl = 4320000;
    await a.saveLogin();
    await a.refreshTokenIfNeeded();
    await a.refreshTokenIfNeeded();
    expect(paths, [Api.oauthInfo]);
  });
  test(
    'single flight and confirmed renewal, old credentials on refusal',
    () async {
      final a = make();
      await a.saveLogin();
      valid = false;
      await a.refreshTokenIfNeeded();
      expect(paths, [Api.oauthInfo, Api.refreshToken]);
      expect(a.csrf, 'before');
      valid = true;
      confirm = false;
      await a.refreshTokenIfNeeded();
      expect(a.accessKey, 'old-access');
      expect(a.csrf, 'before');
      confirm = true;
      paths.clear();
      await Future.wait([a.refreshTokenIfNeeded(), a.refreshTokenIfNeeded()]);
      expect(paths, [Api.refreshToken, Api.confirmRefresh]);
      expect(a.accessKey, 'new-access');
      expect(a.csrf, 'updated');
      expect(a.revision, 1);
      expect(LoginAccount.fromJson(a.toJson()!).expiresAt, a.expiresAt);
    },
  );
  test(
    'replacement during request prevents confirmation and stale writes',
    () async {
      final a = make();
      await a.saveLogin();
      gate = Completer<void>();
      final future = a.refreshTokenIfNeeded();
      for (var i = 0; i < 100 && !paths.contains(Api.refreshToken); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final replacement = make();
      await replacement.saveLogin();
      gate!.complete();
      await future;
      expect(paths, [Api.oauthInfo, Api.refreshToken]);
      expect(a.retired, isTrue);
      expect(Accounts.account.get('123'), same(replacement));
    },
  );
}

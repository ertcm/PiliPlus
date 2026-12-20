import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/http/retry_interceptor.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.respond);
  final ResponseBody Function(RequestOptions, int) respond;
  final seen = <Uri>[];
  final cookies = <String?>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options.uri);
    cookies.add(options.headers['cookie'] as String?);
    return respond(options, seen.length);
  }
}

Dio _client(_ScriptedAdapter adapter, {int delay = 1}) {
  final client = Dio(
    BaseOptions(
      baseUrl: 'https://api.bilibili.com',
      responseType: ResponseType.plain,
    ),
  )..httpClientAdapter = adapter;
  client.interceptors.add(RetryInterceptor(client, 2, delay));
  addTearDown(() => client.close(force: true));
  return client;
}

Never _disconnect(RequestOptions request) => throw DioException(
  requestOptions: request,
  type: DioExceptionType.connectionError,
);

void main() {
  test(
    'a transient read retries without growing or duplicating cookies',
    () async {
      final account = LoginAccount(
        BiliCookieJar.fromJson({
          'DedeUserID': '123',
          'bili_jct': 'test',
          'local': 'fromJar',
        }),
        null,
        null,
        null,
        'test-device-id',
      );
      AccountManager.blockServer = 'https://block.invalid';
      final fake = _ScriptedAdapter(
        (options, count) => count < 3
            ? _disconnect(options)
            : ResponseBody.fromString('ok', 200),
      );
      final client = _client(fake);
      client.interceptors.add(AccountManager());
      final result = await client.get<String>(
        '/read',
        options: Options(
          extra: {'account': account},
          headers: {'cookie': 'local=explicit'},
        ),
      );
      expect(result.data, 'ok');
      expect(fake.seen, hasLength(3));
      expect(fake.cookies.toSet(), hasLength(1));
      final fields = fake.cookies.first!;
      expect('DedeUserID='.allMatches(fields), hasLength(1));
      expect(fields, contains('local=explicit'));
      expect(fields, isNot(contains('local=fromJar')));
    },
  );

  test(
    'posting after a broken connection never retries non-idempotent work',
    () async {
      final fake = _ScriptedAdapter((options, _) => _disconnect(options));
      final client = _client(fake);
      for (final verb in ['POST', 'PUT', 'PATCH', 'DELETE']) {
        await expectLater(
          client.request<dynamic>('/write', options: Options(method: verb)),
          throwsA(isA<DioException>()),
        );
      }
      expect(fake.seen, hasLength(4));
    },
  );

  test(
    'a cancelled read stops during backoff and skips subsequent attempts',
    () async {
      final first = Completer<void>();
      final fake = _ScriptedAdapter((options, _) {
        if (!first.isCompleted) first.complete();
        return _disconnect(options);
      });
      final token = CancelToken();
      final request = _client(
        fake,
        delay: 30000,
      ).get<String>('/read', cancelToken: token);
      final check = expectLater(
        request,
        throwsA(
          isA<DioException>().having(
            (e) => e.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      await first.future;
      await Future<void>.delayed(const Duration(milliseconds: 15));
      token.cancel();
      await check.timeout(const Duration(seconds: 2));
      expect(fake.seen, hasLength(1));
    },
  );

  test(
    'a same-origin fallback redirect uses its own query exactly once',
    () async {
      final fake = _ScriptedAdapter(
        (options, count) => count == 1
            ? ResponseBody.fromString(
                '',
                302,
                headers: {
                  'location': ['/new?page=2'],
                },
              )
            : ResponseBody.fromString('ok', 200),
      );
      final result = await _client(fake)
          .get<String>('/old', queryParameters: {'page': 1});
      expect(result.data, 'ok');
      expect(fake.seen.last.query, 'page=2');
      expect(result.redirects.single.statusCode, 302);
    },
  );

  test(
    'a different origin never receives authenticated redirect headers',
    () async {
      final fake = _ScriptedAdapter(
        (options, _) => ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['https://elsewhere.invalid/redirect'],
          },
        ),
      );
      await expectLater(
        _client(fake).get<String>('/read'),
        throwsA(isA<DioException>()),
      );
      expect(fake.seen, hasLength(1));
    },
  );

  test(
    'a malformed response is not retried or shown as a raw exception',
    () async {
      final fake = _ScriptedAdapter(
        (options, _) => throw DioException(
          requestOptions: options,
          error: const FormatException('private request details'),
        ),
      );
      await expectLater(
        _client(fake).get<String>('/read'),
        throwsA(isA<DioException>()),
      );
      expect(fake.seen, hasLength(1));
      final message = await AccountManager.dioError(
        DioException(
          requestOptions: RequestOptions(path: '/read'),
          error: const FormatException('private request details'),
        ),
      );
      expect(message, isNot(contains('private')));
    },
  );
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/tv_network_diagnostics.dart';
import 'package:PiliPlus/services/tv_network_journal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _LocalAdapter implements HttpClientAdapter {
  _LocalAdapter(this.respond);
  final ResponseBody Function(RequestOptions options) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  late List<String> lines;
  late Dio dio;
  late bool enabled;
  setUp(() {
    enabled = true;
    lines = [];
    dio = Dio(
      BaseOptions(
        baseUrl: HttpString.apiBaseUrl,
        headers: const {
          'user-agent': 'Dart/3.6 (dart:io)',
          'cookie': 'SESSDATA=never-print-me',
          'referer': 'https://example.com/never-print-me',
        },
        responseDecoder: (bytes, options, response) {
          TvNetworkInterceptor.beforeDecode(options, response);
          final text = utf8.decode(bytes, allowMalformed: true);
          TvNetworkInterceptor.decoded(options, text);
          return text;
        },
      ),
    );
    dio.interceptors.insert(
      0,
      TvNetworkInterceptor(lines.add, enabled: () => enabled),
    );
  });
  tearDown(() => dio.close());

  void respond(int status, String data, {String mime = 'application/json'}) {
    dio.httpClientAdapter = _LocalAdapter((options) {
      return ResponseBody.fromString(
        data,
        status,
        headers: {
          'content-type': [mime],
          'set-cookie': ['never-print-me'],
          'date': ['not-a-date'],
          'retry-after': ['60'],
        },
      );
    });
  }

  Future<void> reject(String path, {Map<String, dynamic>? query}) async {
    await expectLater(
      dio.get<dynamic>(path, queryParameters: query),
      throwsA(isA<DioException>()),
    );
  }

  test(
    'popular 412 preserves the Dio error and logs only public metadata',
    () async {
      respond(
        412,
        '{"code":-412,"message":"请求被拦截","data":{"token":"never-print-me"}}',
      );
      await expectLater(
        dio.get<dynamic>(
          Api.hotList,
          queryParameters: {
            'pn': 1,
            'ps': 24,
            'access_key': 'never-print-me',
            'w_rid': 'never-print-me',
            'keyword': 'private-query',
          },
        ),
        throwsA(
          isA<DioException>()
              .having((e) => e.type, 'type', DioExceptionType.badResponse)
              .having((e) => e.response?.statusCode, 'status', 412)
              .having((e) => e.response?.data['code'], 'code', -412),
        ),
      );
      expect(lines, hasLength(2));
      expect(
        lines.first,
        contains('api.bilibili.com/x/web-interface/popular pn=1 ps=24'),
      );
      expect(
        lines.last,
        contains('type=badResponse status=412 data=json code=-412'),
      );
      expect(lines.last, contains('message="请求被拦截"'));
      expect(lines.last, contains('cookie=yes'));
      expect(lines.last, contains('retryAfterSec=60'));
      expect(
        lines.join(),
        isNot(
          matches(r'never-print-me|SESSDATA|private-query|w_rid|access_key'),
        ),
      );
    },
  );

  test(
    'HTTP 200 with a business error is distinct from a transport failure',
    () async {
      respond(
        200,
        '{"code":-352,"message":"风控校验失败","data":{"v_voucher":"hidden"}}',
      );
      final response = await dio.get<dynamic>(Api.recommendListWeb);
      expect(response.data['code'], -352);
      expect(
        lines.last,
        contains('type=apiError status=200 data=json code=-352'),
      );
      expect(lines.last, contains('风控校验失败'));
      expect(lines.join(), isNot(contains('hidden')));
    },
  );

  test(
    'a normal feed shows item count without exposing titles or accounts',
    () async {
      respond(
        200,
        '{"code":0,"message":"private-message","data":{"item":[{"title":"hidden"}]}}',
      );
      await dio.get<dynamic>(
        Api.recommendListWeb,
        queryParameters: {'fresh_idx': 0},
      );
      expect(lines.first, contains('fresh_idx=0'));
      expect(
        lines.last,
        contains('type=success status=200 data=json code=0 items=1'),
      );
      expect(lines.join(), isNot(matches('hidden|private-message')));
    },
  );

  test('HTML 403 and a response mislabeled as JSON retain status without copying pages', () async {
    const html =
        '<html><title>403 Forbidden</title><body>never-print-me 192.0.2.1</body></html>';
    respond(403, html, mime: 'text/html; charset=UTF-8');
    await reject(Api.hotList);
    expect(lines.last, contains('type=badResponse status=403 data=html'));
    expect(lines.last, contains('message="Forbidden"'));
    respond(502, '<html>Bad Gateway never-print-me</html>');
    await reject(Api.recommendListWeb);
    expect(lines.last, contains('status=502 data=html'));
    expect(lines.last, contains('message="Bad Gateway"'));
    expect(lines.join(), isNot(matches(r'never-print-me|192\.0\.2\.1')));
  });

  test(
    'plain JSON, rate limits and account-bearing error strings get redacted',
    () async {
      respond(
        429,
        '{"code":-509,"msg":"Too Many Requests, token=secret & account=1234"}',
        mime: 'text/plain',
      );
      await reject(Api.hotList, query: {'ps': 'secret', 'pn': '123456789012'});
      expect(lines.last, contains('status=429 data=json code=-509'));
      expect(lines.last, contains('message="Too Many Requests"'));
      expect(lines.join(), isNot(matches('secret|account|1234')));
    },
  );

  test(
    'HTTP 200 HTML login walls are visible without echoing the page',
    () async {
      respond(200, '<html><title>安全验证</title>secret</html>', mime: 'text/html');
      final result = await dio.get<dynamic>(Api.hotList);
      expect(result.statusCode, 200);
      expect(lines.last, contains('type=unexpectedBody status=200 data=html'));
      expect(lines.last, contains('安全验证'));
      expect(lines.last, isNot(contains('secret')));
    },
  );

  test('anonymous nav may supply WBI images without exposing the URLs', () async {
    respond(
      200,
      '{"code":-101,"message":"账号未登录","data":{"wbi_img":{"img_url":"secret"}}}',
    );
    await dio.get<dynamic>(Api.userInfo);
    expect(lines.last, contains('code=-101'));
    expect(lines.last, contains('wbiImage=yes'));
    expect(lines.last, isNot(contains('secret')));
  });

  test(
    'App recommendation errors and oversized cookies do not expose keys',
    () async {
      respond(431, 'Request Header Or Cookie Too Large', mime: 'text/plain');
      dio.options.headers['cookie'] = 'private=${"x" * 8300}';
      await reject(
        Api.recommendListApp,
        query: {'sign': 'secret', 'access_key': 'secret'},
      );
      expect(lines.last, contains('status=431'));
      expect(lines.last, contains('cookieSize=8K+'));
      expect(
        lines.join(),
        isNot(matches('secret|private=|access_key|sign=|xxx')),
      );
    },
  );

  test('disabling capture during a request suppresses its result', () async {
    dio.httpClientAdapter = _LocalAdapter((options) {
      enabled = false;
      return ResponseBody.fromString('Forbidden', 403);
    });
    await reject(Api.hotList);
    expect(lines, hasLength(1));
    expect(lines.first, contains('GET'));
  });

  test(
    'no POST, login path, other host, unknown path or disabled requests',
    () async {
      respond(200, '{"code":0}');
      await dio.post<dynamic>(Api.hotList, data: {'field': 'value'});
      await dio.get<dynamic>(
        'https://passport.bilibili.com/x/web-interface/popular',
      );
      await dio.get<dynamic>(
        'https://api.bilibili.com.attacker.example/x/web-interface/popular',
      );
      await dio.get<dynamic>('/x/web-interface/popular/private');
      await dio.get<dynamic>('http://api.bilibili.com/x/web-interface/popular');
      await dio.get<dynamic>(
        'https://api.bilibili.com:8080/x/web-interface/popular',
      );
      enabled = false;
      await dio.get<dynamic>(Api.recommendListWeb);
      expect(lines, isEmpty);
    },
  );

  test('connection and timeout errors are logged without private exception strings', () async {
    dio.httpClientAdapter = _LocalAdapter(
      (options) => throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: const SocketException('never-print-me'),
      ),
    );
    await reject(Api.hotList);
    expect(lines.last, contains('type=connectionError status=- data=none'));
    expect(lines.last, contains('cause=socket'));
    dio.httpClientAdapter = _LocalAdapter(
      (options) => throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
        message: 'never-print-me',
      ),
    );
    await reject(Api.userInfo);
    expect(lines.last, contains('type=receiveTimeout status=-'));
    expect(lines.join(), isNot(contains('never-print-me')));
  });

  test(
    'a failing log sink cannot stop the request or suppress Dio errors',
    () async {
      dio.interceptors.insert(
        0,
        TvNetworkInterceptor(
          (_) => throw StateError('sink unavailable'),
          enabled: () => true,
        ),
      );
      respond(200, '{"code":0,"data":{"list":[]}}');
      expect((await dio.get<dynamic>(Api.hotList)).statusCode, 200);
      respond(503, 'Service Unavailable', mime: 'text/plain');
      await reject(Api.hotList);
    },
  );

  test('storage failure does not poison later appends', () async {
    final temp = await Directory.systemTemp.createTemp('pili-recover-');
    addTearDown(() => temp.delete(recursive: true));
    final dir = Directory('${temp.path}/delayed');
    final journal = TvNetworkJournal(File('${dir.path}/feed.log'));
    await expectLater(
      journal.append('no storage'),
      throwsA(isA<FileSystemException>()),
    );
    await dir.create();
    await journal.append('ok');
    expect(await journal.read(), ['ok']);
  });

  test('journal keeps order, survives reopen, rotates and clears', () async {
    final temp = await Directory.systemTemp.createTemp('pili-network-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/feed.log');
    final journal = TvNetworkJournal(file, maxBytes: 128);
    expect(await journal.read(), isEmpty);
    await Future.wait([journal.append('推荐'), journal.append('热门')]);
    expect(await TvNetworkJournal(file).read(), ['推荐', '热门']);
    for (var i = 0; i < 30; i++) {
      await journal.append('记录 $i');
    }
    final saved = await journal.read();
    expect(saved.last, '记录 29');
    expect(saved.every((line) => line.startsWith('记录 ')), isTrue);
    expect(await file.length(), lessThanOrEqualTo(128));
    await journal.clear();
    expect(await journal.read(), isEmpty);
  });
}

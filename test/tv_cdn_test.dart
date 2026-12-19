import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/tv_ipv4.dart';
import 'package:PiliPlus/pages/tv/cdn_probe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const agent = 'PiliPlus-TV-test';
  const ref = 'https://www.bilibili.com/';
  late HttpServer server;
  late TvCdnProbe probe;
  Uri source(String path) => Uri.http('127.0.0.1:${server.port}', path);
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    probe = TvCdnProbe(userAgent: agent, referer: ref, maxBytes: 64);
  });
  tearDown(() async {
    probe.cancel();
    await server.close(force: true);
  });

  test('IPv4 HTTPS starts with a TLS handshake for both API and CDN', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(listener.close);
    final uri = Uri.https('localhost:${listener.port}', '/sample');
    final starts = <int>[];
    listener.listen((socket) async {
      try {
        starts.add((await socket.first).first);
      } finally {
        socket.destroy();
      }
    });
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    configureTvIPv4(client);
    await expectLater(
      client.getUrl(uri).then((request) => request.close()),
      throwsA(isA<IOException>()),
    );
    probe = TvCdnProbe(userAgent: agent, referer: ref, ipv4Only: true);
    await probe.measure(uri);
    // TLS record type 22 (handshake), never the start of a cleartext GET.
    expect(starts, [0x16, 0x16]);
  });

  test('IPv4 HTTPS through a proxy uses CONNECT before TLS', () async {
    final client = HttpClient()
      ..findProxy = (_) => 'PROXY 127.0.0.1:${server.port}';
    addTearDown(() => client.close(force: true));
    configureTvIPv4(client);
    final method = Completer<String>();
    server.listen((request) async {
      method.complete(request.method);
      request.response.statusCode = 502;
      await request.response.close();
    });
    await expectLater(
      client.getUrl(Uri.https('example.invalid', '/sample')),
      throwsA(isA<IOException>()),
    );
    expect(await method.future, 'CONNECT');
  });

  test('named nodes cannot silently measure an unrelated fallback', () {
    const address = 'https://example.com/video.m4s?sign=a%2Bb';
    expect(tvCdnTarget(address, 'example.com')?.toString(), address);
    expect(tvCdnTarget(address, 'other.example.com'), isNull);
    expect(tvCdnTarget(address, null)?.host, 'example.com');
    for (final invalid in ['', '/test', 'file:///media', 'https://a@b/test']) {
      expect(tvCdnTarget(invalid, null), isNull);
    }
  });

  test(
    'partial response uses browser headers, bounded range and media bytes',
    () async {
      final received = Completer<HttpHeaders>();
      server.listen((request) async {
        received.complete(request.headers);
        request.response
          ..statusCode = 206
          ..headers.contentType = ContentType('video', 'mp4')
          ..add(List.filled(64, 42));
        await request.response.close();
      });
      expect(await probe.measure(source('/file')), contains('B/s'));
      final headers = await received.future;
      expect(headers.value('range'), 'bytes=0-63');
      expect(headers.value('user-agent'), agent);
      expect(headers.value('referer'), ref);
      expect(headers.value('accept-encoding'), 'identity');
    },
  );

  test(
    'ignored Range does not require EOF, including IPv4-only mode',
    () async {
      probe = TvCdnProbe(
        userAgent: agent,
        referer: ref,
        ipv4Only: true,
        maxBytes: 64,
        timeout: const Duration(seconds: 3),
      );
      server.listen((request) async {
        request.response
          ..bufferOutput = false
          ..headers.contentType = ContentType.binary
          ..add(List.filled(4096, 1));
        await request.response.flush();
      });
      expect(
        await probe
            .measure(source('/whole'))
            .timeout(const Duration(seconds: 2)),
        contains('B/s'),
      );
    },
  );

  test('status, empty media and HTML failures are distinct', () async {
    server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/html':
          response.headers.contentType = ContentType.html;
          response.write('<p>oops</p>');
        case '/empty':
          response.headers.contentType = ContentType.binary;
        default:
          response.statusCode = int.parse(request.uri.path.substring(1));
      }
      await response.close();
    });
    expect(await probe.measure(source('/html')), '非媒体响应');
    expect(await probe.measure(source('/empty')), '样本为空');
    for (final code in [403, 404, 416, 429, 503]) {
      expect(await probe.measure(source('/$code')), startsWith('HTTP $code'));
    }
  });

  test(
    'cancelling an in-flight download closes it and prevents retry',
    () async {
      final pending = Completer<void>();
      server.listen((_) => pending.complete());
      final future = probe.measure(source('/slow'));
      await pending.future;
      probe.cancel();
      expect(await future.timeout(const Duration(seconds: 2)), '已取消');
      expect(await probe.measure(source('/slow')), '已取消');
    },
  );

  test('a slow source times out and tries IPv4 once', () async {
    int count = 0;
    server.listen((_) => count++);
    probe = TvCdnProbe(
      userAgent: agent,
      referer: ref,
      timeout: const Duration(milliseconds: 300),
    );
    expect(await probe.measure(source('/slow')), '连接或下载超时');
    expect(count, 2);
  });

  test('DNS, TLS and bad address reports remain distinguishable', () {
    expect(
      TvCdnProbe.describe(const SocketException('Failed host lookup')),
      contains('DNS'),
    );
    expect(
      TvCdnProbe.describe(
        const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      ),
      contains('证书'),
    );
    expect(
      TvCdnProbe.describe(const HandshakeException('unexpected eof')),
      contains('TLS'),
    );
    expect(TvCdnProbe.describe(const FormatException()), '地址异常');
  });
}

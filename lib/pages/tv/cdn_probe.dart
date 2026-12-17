import 'dart:async';
import 'dart:io';

/// Only a media response counts as a speed sample. In particular a CDN can
/// return an HTML error page with status 200, or ignore Range entirely.
class TvCdnProbe {
  TvCdnProbe({
    required this.userAgent,
    required this.referer,
    this.proxy,
    this.ipv4Only = false,
    this.maxBytes = 2 * 1024 * 1024,
    this.timeout = const Duration(seconds: 8),
  });

  final String userAgent, referer;
  final String? proxy;
  final bool ipv4Only;
  final int maxBytes;
  final Duration timeout;
  HttpClient? _client;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }

  Future<String> measure(Uri uri) async {
    if (_cancelled) return '已取消';
    try {
      return await _download(uri, ipv4Only);
    } catch (e) {
      if (_cancelled) return '已取消';
      if (!ipv4Only &&
          proxy == null &&
          (e is SocketException || e is TimeoutException)) {
        try {
          return '${await _download(uri, true)} · IPv4';
        } catch (retry) {
          if (_cancelled) return '已取消';
          return describe(retry);
        }
      }
      return describe(e);
    }
  }

  static String describe(Object error) {
    if (error is TimeoutException) return '连接或下载超时';
    if (error is CertificateException) return '证书校验失败';
    if (error is HandshakeException) {
      return error.toString().contains('CERTIFICATE_VERIFY_FAILED')
          ? '证书校验失败'
          : 'TLS 握手失败';
    }
    if (error is SocketException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('lookup') || msg.contains('resolve')) return 'DNS 解析失败';
      if (msg.contains('timed out')) return '连接超时';
      return '连接失败';
    }
    if (error is HttpException) return '连接中断';
    if (error is FormatException || error is ArgumentError) return '地址异常';
    return '测速失败';
  }

  Future<String> _download(Uri uri, bool ipv4) async {
    final client = _client = HttpClient()
      ..userAgent = userAgent
      ..connectionTimeout = timeout
      ..autoUncompress = false;
    if (proxy != null) client.findProxy = (_) => 'PROXY $proxy';
    if (ipv4) {
      // Let HttpClient keep the original host for TLS and signed URLs.
      client.connectionFactory = (uri, proxyHost, proxyPort) async {
        final host = proxyHost ?? uri.host;
        final addresses = await InternetAddress.lookup(
          host,
          type: InternetAddressType.IPv4,
        );
        if (addresses.isEmpty) {
          throw const SocketException('IPv4 lookup failed');
        }
        return Socket.startConnect(addresses.first, proxyPort ?? uri.port);
      };
    }
    final timer = Stopwatch()..start();
    int received = 0;
    String speed() {
      final micros = timer.elapsedMicroseconds.clamp(1, 1 << 50);
      final mbps =
          received * Duration.microsecondsPerSecond / micros / (1024 * 1024);
      return mbps < 1
          ? '${(mbps * 1024).toStringAsFixed(1)} KB/s'
          : '${mbps.toStringAsFixed(2)} MB/s';
    }

    Future<String> read() async {
      final request = await client.getUrl(uri);
      request.headers
        ..set(HttpHeaders.refererHeader, referer)
        ..set(HttpHeaders.rangeHeader, 'bytes=0-${maxBytes - 1}')
        ..set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close();
      final code = response.statusCode;
      if (code != HttpStatus.ok && code != HttpStatus.partialContent) {
        return switch (code) {
          403 => 'HTTP 403 · 拒绝访问',
          404 => 'HTTP 404 · 无此资源',
          416 => 'HTTP 416 · 范围错误',
          429 => 'HTTP 429 · 请求频繁',
          _ => 'HTTP $code',
        };
      }
      final mime = response.headers.contentType?.mimeType.toLowerCase();
      if (mime != null &&
          !mime.startsWith('video/') &&
          !mime.startsWith('audio/') &&
          mime != 'application/octet-stream' &&
          mime != 'application/mp4' &&
          mime != 'binary/octet-stream') {
        return '非媒体响应';
      }
      await for (final bytes in response) {
        if (_cancelled) return '已取消';
        received += bytes.length;
        if (received >= maxBytes) {
          received = maxBytes;
          break;
        }
      }
      return received == 0 ? '样本为空' : speed();
    }

    try {
      return await read().timeout(
        timeout,
        onTimeout: () {
          if (received > 0) return speed();
          throw TimeoutException('CDN');
        },
      );
    } finally {
      timer.stop();
      client.close(force: true);
      if (identical(client, _client)) _client = null;
    }
  }
}

/// Never report the speed of an unrelated fallback host as a named mirror.
Uri? tvCdnTarget(String url, String? mirror) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.host.isEmpty ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    return null;
  }
  if (mirror != null && uri.host != mirror) return null;
  return uri;
}

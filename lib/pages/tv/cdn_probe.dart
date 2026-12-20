import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/tv_ipv4.dart';

/// Numeric throughput is kept separately so KB/s and MB/s can be compared
/// without parsing a rounded, localized label.
class TvCdnSample {
  const TvCdnSample.error(this.label) : bytesPerSecond = 0;
  const TvCdnSample._(this.label, this.bytesPerSecond);
  factory TvCdnSample.speed(int bytes, int micros, {bool ipv4 = false}) {
    if (bytes <= 0) return const TvCdnSample.error('样本为空');
    final rate =
        bytes * Duration.microsecondsPerSecond / micros.clamp(1, 1 << 50);
    final text = rate < 1024 * 1024
        ? '${(rate / 1024).toStringAsFixed(1)} KB/s'
        : '${(rate / 1048576).toStringAsFixed(2)} MB/s';
    return TvCdnSample._(ipv4 ? '$text · IPv4' : text, rate);
  }
  final String label;
  final double bytesPerSecond;
  bool get usable => bytesPerSecond > 0;

  static T? fastest<T>(Map<T, TvCdnSample> samples) {
    T? best;
    double speed = 0;
    for (final e in samples.entries) {
      if (e.value.bytesPerSecond > speed) {
        best = e.key;
        speed = e.value.bytesPerSecond;
      }
    }
    return best;
  }
}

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

  Future<String> measure(Uri uri) async => (await sample(uri)).label;

  Future<TvCdnSample> sample(Uri uri) async {
    const cancelled = TvCdnSample.error('已取消');
    if (_cancelled) return cancelled;
    try {
      return await _download(uri, ipv4Only);
    } catch (e) {
      if (_cancelled) return cancelled;
      if (!ipv4Only &&
          proxy == null &&
          (e is SocketException || e is TimeoutException)) {
        try {
          return await _download(uri, true, reportIPv4: true);
        } catch (retry) {
          return _cancelled ? cancelled : TvCdnSample.error(describe(retry));
        }
      }
      return TvCdnSample.error(describe(e));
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

  Future<TvCdnSample> _download(
    Uri uri,
    bool ipv4, {
    bool reportIPv4 = false,
  }) async {
    final client = _client = HttpClient()
      ..userAgent = userAgent
      ..connectionTimeout = timeout
      ..autoUncompress = false;
    if (proxy != null) client.findProxy = (_) => 'PROXY $proxy';
    if (ipv4) configureTvIPv4(client);
    final timer = Stopwatch()..start();
    int received = 0;
    TvCdnSample speed() => TvCdnSample.speed(
      received,
      timer.elapsedMicroseconds,
      ipv4: reportIPv4,
    );
    Future<TvCdnSample> read() async {
      final request = await client.getUrl(uri);
      request.headers
        ..set(HttpHeaders.refererHeader, referer)
        ..set(HttpHeaders.rangeHeader, 'bytes=0-${maxBytes - 1}')
        ..set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close();
      final code = response.statusCode;
      if (code != HttpStatus.ok && code != HttpStatus.partialContent) {
        return TvCdnSample.error(switch (code) {
          403 => 'HTTP 403 · 拒绝访问',
          404 => 'HTTP 404 · 无此资源',
          416 => 'HTTP 416 · 范围错误',
          429 => 'HTTP 429 · 请求频繁',
          _ => 'HTTP $code',
        });
      }
      if (code == HttpStatus.partialContent) {
        final range = response.headers.value(HttpHeaders.contentRangeHeader);
        if (range != null &&
            !RegExp(
              r'^bytes\s+0-\d+/(?:\d+|\*)$',
              caseSensitive: false,
            ).hasMatch(range.trim())) {
          return const TvCdnSample.error('响应范围错误');
        }
      }
      final mime = response.headers.contentType?.mimeType.toLowerCase();
      if (mime != null &&
          !mime.startsWith('video/') &&
          !mime.startsWith('audio/') &&
          mime != 'application/octet-stream' &&
          mime != 'application/mp4' &&
          mime != 'binary/octet-stream') {
        return const TvCdnSample.error('非媒体响应');
      }
      await for (final bytes in response) {
        if (_cancelled) return const TvCdnSample.error('已取消');
        // Some gateways mark a rejection page as generic binary or omit
        // Content-Type. Do not reward such a response as a fast media node.
        if (received == 0 &&
            bytes.isNotEmpty &&
            (mime == null || mime.endsWith('octet-stream'))) {
          final first = String.fromCharCodes(bytes.take(128))
              .trimLeft()
              .toLowerCase();
          if (first.startsWith('<') || first.startsWith('{"')) {
            return const TvCdnSample.error('非媒体响应');
          }
        }
        received += bytes.length;
        if (received >= maxBytes) {
          received = maxBytes;
          break;
        }
      }
      return speed();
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

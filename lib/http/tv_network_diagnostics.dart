import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:dio/dio.dart';

/// Opt in for a local release build only. Do not enable Dio's general debug
/// logger: the full URL, headers and response can contain private account data.
const tvNetworkDiagnosticBuild = bool.fromEnvironment(
  'pili.tvNetworkDiagnostics',
);

const _pages = <String, String>{
  HttpString.apiBaseUrl + Api.hotList: '热门',
  HttpString.apiBaseUrl + Api.recommendListWeb: '推荐',
  Api.recommendListApp: '推荐App',
  HttpString.apiBaseUrl + Api.userInfo: '导航',
  HttpString.apiBaseUrl + Api.getRankApi: '排行榜',
  HttpString.apiBaseUrl + Api.popularSeriesList: '每周必看',
  HttpString.apiBaseUrl + Api.popularSeriesOne: '每周必看',
  HttpString.apiBaseUrl + Api.popularPrecious: '入站必刷',
};

String? tvFeedPage(RequestOptions options) {
  if (options.method != 'GET') return null;
  final uri = options.uri;
  if (uri.userInfo.isNotEmpty || uri.scheme != 'https' || uri.port != 443) {
    return null;
  }
  return _pages['https://${uri.host}${uri.path}'];
}

final _smallNumber = RegExp(r'^-?\d{1,6}$');

String? _number(Object? value) {
  if (value is! int && value is! String) return null;
  final text = value.toString();
  return _smallNumber.hasMatch(text) ? text : null;
}

// Do not print arbitrary prose, login challenges, markup, IDs or URLs. Keep
// short Chinese API errors and recognise common messages from HTML gateways.
final _chineseError = RegExp(r'^[\u4e00-\u9fff，。！？、；：…（）,!? .\-]{1,80}$');
final _sensitive = RegExp(r'姓名|手机号码|身份证|验证码为|昵称|密码|地址为|密钥|凭据|令牌|邮箱');
final _knownError = RegExp(
  r'precondition failed|too many requests|access denied|request blocked|'
  r'not found|bad gateway|service unavailable|forbidden|not acceptable|'
  r'gateway time[ -]?out|internal server error|unauthorized|bad request|'
  r'request header or cookie too large|request header fields too large|'
  r'请求被拦截|访问被拒绝|访问异常|请求过于频繁|风控校验失败|账号未登录|'
  r'访问频繁|请稍后再试|安全验证|请求错误|账号未登陆|服务器错误|'
  r'访问出错|访问受限|请求被拒绝|请求不合法|请完成安全验证|网关超时|'
  r'blocked by|temporarily unavailable|error 1\d{3}|rate limit exceeded',
  caseSensitive: false,
);

String? _message(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final text = value.substring(0, value.length.clamp(0, 4096)).trim();
  if (_chineseError.hasMatch(text) && !_sensitive.hasMatch(text)) {
    return text;
  }
  return _knownError.firstMatch(text)?.group(0);
}

String _describeData(Object? data, {required bool httpError}) {
  if (data is String) {
    final text = data.trimLeft();
    if (text.isEmpty) return 'data=empty';
    if (text.startsWith('{') && text.length <= 16384) {
      try {
        final object = jsonDecode(text);
        if (object is Map) return _describeData(object, httpError: httpError);
      } on FormatException {
        // Some gateways label a non-JSON error as plain text.
      }
    }
    final message = _message(text);
    return [
      text.startsWith('<') ? 'data=html' : 'data=text',
      'chars=${data.length}',
      if (message != null) 'message="$message"',
    ].join(' ');
  }
  if (data is! Map) {
    return data == null ? 'data=empty' : 'data=other';
  }
  final code = _number(data['code']);
  final payload = data['data'];
  final message = httpError || code != '0'
      ? _message(data['message']) ?? _message(data['msg'])
      : null;
  return [
    'data=json',
    'code=${code ?? "-"}',
    if (message != null) 'message="$message"',
    if (payload is Map) ...[
      if ((payload['item'] ?? payload['items'] ?? payload['list'])
          case final List items)
        'items=${items.length}',
      if (payload['wbi_img'] is Map) 'wbiImage=yes',
    ],
  ].join(' ');
}

String _transportFailure(Object? cause) {
  if (cause is HandshakeException) return 'tls';
  if (cause is SocketException) {
    return 'socket errno=${cause.osError?.errorCode ?? "-"}';
  }
  if (cause is FormatException) return 'format';
  if (cause is HttpException) return 'http';
  if (cause is IOException) return 'io';
  return 'other';
}

String _responseMeta(Headers headers) {
  final type = headers[HttpHeaders.contentTypeHeader]?.firstOrNull
      ?.split(';')
      .first
      .trim()
      .toLowerCase();
  final encoding = headers[HttpHeaders.contentEncodingHeader]?.firstOrNull;
  final retry = _number(headers[HttpHeaders.retryAfterHeader]?.firstOrNull);
  final date = headers[HttpHeaders.dateHeader]?.firstOrNull;
  int? skew;
  if (date != null) {
    try {
      skew = DateTime.now().difference(HttpDate.parse(date)).inSeconds;
    } catch (_) {
      // A malformed Date header must not break the diagnostic itself.
    }
  }
  return [
    'mime=${switch (type) {
      'text/html' || 'text/plain' || 'application/json' || 'application/octet-stream' => type,
      null => '-',
      _ => 'other',
    }}',
    if (encoding == 'br' || encoding == 'gzip') 'encoding=$encoding',
    if (retry != null) 'retryAfterSec=$retry',
    if (skew != null) 'clockSkewSec=$skew',
  ].join(' ');
}

String _requestMeta(RequestOptions options) {
  final headers = options.headers;
  final ua = headers[HttpHeaders.userAgentHeader];
  final agent = ua is! String
      ? '-'
      : ua.startsWith('Dart/')
      ? 'Dart'
      : ua.contains('BiliDroid')
      ? 'BiliDroid'
      : 'other';
  final cookie = headers[HttpHeaders.cookieHeader];
  return [
    'ua=$agent',
    'cookie=${cookie is String && cookie.isNotEmpty ? "yes" : "no"}',
    if (cookie is String && cookie.isNotEmpty)
      'cookieSize=${switch (cookie.length) {
        < 1024 => "<1K",
        < 4096 => "1-4K",
        < 8192 => "4-8K",
        _ => "8K+",
      }}',
    'referer=${headers.containsKey(HttpHeaders.refererHeader) ? "yes" : "no"}',
    if (options.queryParameters.containsKey('w_rid')) 'wbi=yes',
  ].join(' ');
}

class _Attempt {
  _Attempt(this.number, this.page);
  final int number;
  final String page;
  final timer = Stopwatch()..start();
  int? status;
  String? meta;
  String? failedBody;
}

/// Runs before RetryInterceptor and AccountManager. An attempt that failed
/// decoding can lack DioException.response even though HTTP headers arrived.
class TvNetworkInterceptor extends Interceptor {
  TvNetworkInterceptor(this.write, {required this.enabled});
  final void Function(String line) write;
  final bool Function() enabled;
  int _serial = 0;
  static final _attempts = Expando<_Attempt>();

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    try {
      if (enabled()) {
        final page = tvFeedPage(options);
        if (page != null) {
          final attempt = _Attempt(++_serial, page);
          _attempts[options] = attempt;
          final uri = options.uri;
          write(
            [
              '#${attempt.number} $page GET ${uri.host}${uri.path}',
              for (final key in const ['pn', 'ps', 'fresh_idx'])
                if (_number(options.queryParameters[key]) case final value?)
                  '$key=$value',
              if (_number(options.extra['_rt']) case final retry?)
                'retry=$retry',
            ].join(' '),
          );
        }
      }
    } catch (_) {
      // Diagnostics must never interrupt a real request.
    }
    handler.next(options);
  }

  static void beforeDecode(RequestOptions options, ResponseBody body) {
    final attempt = _attempts[options];
    if (attempt == null) return;
    attempt.status = body.statusCode;
    try {
      attempt.meta = _responseMeta(Headers.fromMap(body.headers));
    } catch (_) {}
  }

  static void decoded(RequestOptions options, String text) {
    final attempt = _attempts[options];
    if (attempt == null) return;
    if ((attempt.status ?? 0) < 300 && !text.trimLeft().startsWith('<')) {
      return;
    }
    // Only keep a short, safe classification if Dio's next JSON step fails.
    final hint = _knownError
        .firstMatch(text.substring(0, text.length.clamp(0, 4096)))
        ?.group(0);
    attempt.failedBody = [
      text.trimLeft().startsWith('<') ? 'data=html' : 'data=undecodable',
      if (hint != null) 'message="$hint"',
    ].join(' ');
  }

  void _finish(
    RequestOptions options,
    Response? response,
    DioException? error,
  ) {
    try {
      final attempt = _attempts[options];
      if (attempt == null) return;
      _attempts[options] = null;
      if (!enabled()) return;
      final status = response?.statusCode ?? attempt.status;
      final httpError = status == null || status < 200 || status >= 300;
      final data = response?.data;
      final type =
          error?.type.name ??
          (httpError
              ? 'httpError'
              : data is! Map
              ? 'unexpectedBody'
              : data['code'] == 0
              ? 'success'
              : 'apiError');
      write(
        [
          '#${attempt.number} ${attempt.page}',
          'type=$type status=${status ?? "-"}',
          if (response != null)
            _describeData(data, httpError: httpError)
          else
            attempt.failedBody ?? 'data=none',
          'ms=${attempt.timer.elapsedMilliseconds}',
          if (error?.error != null) 'cause=${_transportFailure(error?.error)}',
          if (response != null)
            attempt.meta ?? _responseMeta(response.headers)
          else if (attempt.meta != null)
            attempt.meta!,
          if (response != null && response.redirects.isNotEmpty)
            'redirects=${response.redirects.length}',
          _requestMeta(options),
        ].join(' '),
      );
    } catch (_) {
      // A bad header or a failed log sink must not mask the original error.
    }
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _finish(response.requestOptions, response, null);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _finish(err.requestOptions, err.response, err);
    handler.next(err);
  }
}

import 'dart:async';

import 'package:dio/dio.dart';

/// Only replay bodyless reads. A timeout while posting a reply, sending a
/// message or spending coins doesn't imply that the server rejected it.
class RetryInterceptor extends Interceptor {
  final Dio _client;
  final int _count;
  final int _delay;

  RetryInterceptor(this._client, this._count, this._delay);

  static bool _read(RequestOptions options) =>
      (options.method == 'GET' || options.method == 'HEAD') &&
      options.data == null &&
      options.responseType != ResponseType.stream;

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    if (!_read(options) || options.cancelToken?.isCancelled == true) {
      return handler.next(err);
    }
    try {
      final response = err.response;
      if (response != null) {
        final status = response.statusCode;
        final locations = response.headers['location'];
        if (!options.followRedirects ||
            options.maxRedirects <= 0 ||
            status == null ||
            !const {301, 302, 303, 307, 308}.contains(status) ||
            locations == null ||
            locations.length != 1 ||
            locations.single.trim().isEmpty) {
          return handler.next(err);
        }
        final destination = options.uri.resolve(locations.single);
        // The fallback adapter may return an unhandled redirect. Never forward
        // account headers or append the previous query to a different target.
        if (destination.origin != options.uri.origin ||
            destination.userInfo.isNotEmpty) {
          return handler.next(err);
        }
        final follow = options.copyWith(
          path: destination.toString(),
          queryParameters: <String, dynamic>{},
          maxRedirects: options.maxRedirects - 1,
        );
        final resolved = await _client.fetch<dynamic>(follow);
        resolved
          ..redirects = [
            RedirectRecord(status, options.method, destination),
            ...resolved.redirects,
          ]
          ..isRedirect = true;
        return handler.resolve(resolved);
      }

      final attempt = (options.extra['_rt'] as int? ?? 0) + 1;
      if (attempt > _count ||
          !const {
            DioExceptionType.connectionError,
            DioExceptionType.connectionTimeout,
            DioExceptionType.sendTimeout,
            DioExceptionType.receiveTimeout,
          }.contains(err.type)) {
        return handler.next(err);
      }
      options.extra['_rt'] = attempt;
      final token = options.cancelToken;
      final ready = Completer<void>();
      final timer = Timer(
        Duration(milliseconds: attempt * _delay),
        ready.complete,
      );
      try {
        await Future.any<void>([
          ready.future,
          if (token != null) token.whenCancel.then<void>((_) {}),
        ]);
      } finally {
        timer.cancel();
      }
      if (token != null && token.isCancelled) {
        return handler.reject(token.cancelError!);
      }
      handler.resolve(await _client.fetch<dynamic>(options));
    } on DioException catch (e) {
      // The inner request already went through all response/error handlers.
      handler.reject(e);
    } catch (_) {
      handler.next(err);
    }
  }

  RetryInterceptor copyWith({Dio? client, int? count, int? delay}) =>
      .new(client ?? _client, count ?? _count, delay ?? _delay);
}

// edit from package:dio_cookie_manager
import 'dart:io';

import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/tv_network_diagnostics.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/accounts/api_type.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

final _setCookieReg = RegExp('(?<=)(,)(?=[^;]+?=)');

class AccountManager extends Interceptor {
  AccountManager();

  // Multi-source reads report the final error in their owning view.
  static const handlesReadError = 'piliplus.handlesReadError';

  static String blockServer = Pref.blockServer;

  static String getCookies(List<Cookie> cookies) {
    // Sort cookies by path (longer path first).
    cookies.sort((a, b) {
      if (a.path == null && b.path == null) {
        return 0;
      } else if (a.path == null) {
        return -1;
      } else if (b.path == null) {
        return 1;
      } else {
        return b.path!.length.compareTo(a.path!.length);
      }
    });
    return cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; ');
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final path = options.path;

    if (!_trusted(options.uri) || _skipCookie(path)) {
      return handler.next(options);
    }
    final account = _bindRequestAccount(options);
    if (account is NoAccount) return handler.next(options);
    if (account is LoginAccount && account.retired) {
      return handler.reject(
        DioException.requestCancelled(
          requestOptions: options,
          reason: '登录状态已变更',
        ),
      );
    }

    if (account is LoginAccount) options.extra['sessionRev'] = account.revision;
    if (!account.isLogin && path == Api.heartBeat) {
      return handler.reject(
        DioException.requestCancelled(requestOptions: options, reason: null),
        false,
      );
    }

    final isApp = options.uri.host == Uri.parse(HttpString.appBaseUrl).host;

    if (isApp && options.responseType == ResponseType.bytes) {
      options.headers.addAll(account.grpcHeaders);
      return handler.next(options);
    }

    options.headers
      ..addAll(account.headers)
      ..['referer'] ??= HttpString.baseUrl;

    // app端不需要管理cookie
    if (isApp) {
      // if (kDebugMode) debugPrint('is app: ${options.path}');
      final dataPtr = (options.method == 'POST' && options.data is Map
          ? (options.data as Map).cast<String, dynamic>()
          : options.queryParameters);
      if (dataPtr.isNotEmpty) {
        if (!account.accessKey.isNullOrEmpty) {
          dataPtr['access_key'] = account.accessKey!;
        }
        AppSign.appSign(dataPtr..remove('sign'));
        // if (kDebugMode) debugPrint(dataPtr.toString());
      }
      return handler.next(options);
    } else {
      account.cookieJar
          .loadForRequest(options.uri)
          .then((cookies) {
            // A Dio retry reuses RequestOptions. Preserve only caller-supplied
            // cookies, then read the jar again instead of appending to itself.
            final original = options.extra.putIfAbsent(
              '_callerCookie',
              () => options.headers[HttpHeaders.cookieHeader],
            );
            final explicit = <Cookie>[
              if (original is String)
                for (final field in original.split(';'))
                  if (field.trim().isNotEmpty)
                    Cookie.fromSetCookieValue(field.trim()),
            ];
            final names = explicit.map((cookie) => cookie.name).toSet();
            final merged = getCookies([
              ...explicit,
              for (final cookie in cookies)
                if (!names.contains(cookie.name)) cookie,
            ]);
            if (merged.isEmpty) {
              options.headers.remove(HttpHeaders.cookieHeader);
            } else {
              options.headers[HttpHeaders.cookieHeader] = merged;
            }
            handler.next(options);
          })
          .catchError((Object e, StackTrace s) {
            final err = DioException(
              requestOptions: options,
              error: e,
              stackTrace: s,
            );
            handler.reject(err, true);
          });
    }
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (_boundRequestAccount(response.requestOptions) case final account?) {
      _saveCookies(account, response).then(
        (_) => handler.next(response),
        onError: (Object e, StackTrace _) {
          // A cookie persistence problem does not turn a successful write into
          // a failure, and must not leave an unhandled future in release mode.
          if (kDebugMode) debugPrint('Cookie save failed: ${e.runtimeType}');
          handler.next(response);
        },
      );
    } else {
      return handler.next(response);
    }
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final options = err.requestOptions;
    if (options.responseType == ResponseType.stream) {
      return handler.next(err);
    }

    if (options.method != 'POST' && options.extra[handlesReadError] != true) {
      toast(err);
    }

    if (err.response case final res?) {
      if (_boundRequestAccount(options) case final account?) {
        _saveCookies(account, res).then(
          (_) => handler.next(err),
          onError: (Object e, StackTrace s) => handler.next(
            DioException(
              requestOptions: options,
              error: e,
              stackTrace: s,
            ),
          ),
        );
        return;
      }
    }
    return handler.next(err);
  }

  static void toast(DioException err) {
    const skipShow = [
      'heartbeat',
      'history/report',
      'roomEntryAction',
      'seg.so',
      'online/total',
      'github',
      'hdslb.com',
      'biliimg.com',
      'site/getCoin',
    ];
    if (err.type == DioExceptionType.cancel) return;
    final uri = err.requestOptions.uri;
    final url = uri.host + uri.path;
    if (kDebugMode && !tvNetworkDiagnosticBuild) {
      debugPrint(
        'HTTP ${err.requestOptions.method} ${uri.host} ${err.type.name} ${err.response?.statusCode}',
      );
    }
    if (skipShow.any(url.contains) ||
        (url.contains('skipSegments') && err.requestOptions.method == 'GET')) {
      // skip
    } else {
      dioError(err).then(SmartDialog.showToast);
    }
  }

  static Future<void> _saveCookies(Account account, Response response) async {
    final extra = response.requestOptions.extra;
    if (extra['renewal'] == true ||
        account is LoginAccount &&
            (account.retired || account.revision != extra['sessionRev'])) {
      return;
    }
    final setCookies = response.headers[HttpHeaders.setCookieHeader];
    if (setCookies == null || setCookies.isEmpty) {
      return;
    }
    final cookies = <Cookie>[];
    for (final header in setCookies) {
      for (final value in header.split(_setCookieReg)) {
        if (value.trim().isEmpty) continue;
        try {
          cookies.add(Cookie.fromSetCookieValue(value.trim()));
        } on FormatException {
          // A malformed optional cookie should not discard valid siblings.
        }
      }
    }
    if (cookies.isEmpty) return;
    final statusCode = response.statusCode ?? 0;
    final locations = response.headers[HttpHeaders.locationHeader] ?? const [];
    final isRedirectRequest = statusCode >= 300 && statusCode < 400;
    final originalUri = response.requestOptions.uri;
    final realUri = originalUri.resolveUri(response.realUri);
    if (!_trusted(realUri)) return;
    await account.cookieJar.saveFromResponse(realUri, cookies);
    if (isRedirectRequest && locations.isNotEmpty) {
      final originalUri = response.realUri;
      for (final location in locations) {
        final destination = originalUri.resolve(location);
        if (_trusted(destination) && destination.host == realUri.host) {
          await account.cookieJar.saveFromResponse(destination, cookies);
        }
      }
    }
    await account.onChange();
  }

  static bool _trusted(Uri uri) =>
      uri.scheme == 'https' &&
      (uri.host == 'bilibili.com' || uri.host.endsWith('.bilibili.com'));

  static bool _skipCookie(String path) {
    return path.startsWith(blockServer) ||
        path.contains('hdslb.com') ||
        path.contains('biliimg.com');
  }

  static const _searchPaths = {
    Api.searchByType,
    Api.searchAll,
    Api.searchTrending,
    Api.searchSuggest,
    Api.searchDefault,
    Api.hotSearchList,
    Api.searchRecommend,
    Api.searchArchive,
    Api.dynSearch,
    Api.liveSearch,
  };

  static Account _findAccount(String path) {
    final accountPath =
        PlatformUtils.isTV &&
            (path == HttpString.appBaseUrl + GrpcUrl.searchArchive ||
                path == Api.spaceChargingArchive)
        ? Api.searchArchive
        : path;
    return ApiType.loginApi.contains(accountPath) ||
            (TvPrivacy.current.anonymousSearch &&
                _searchPaths.contains(accountPath))
        ? AnonymousAccount()
        : Accounts.get(
            AccountType.values.firstWhere(
              (i) => ApiType.apiTypeSet[i]?.contains(accountPath) == true,
              orElse: () => AccountType.main,
            ),
          );
  }

  static Account _bindRequestAccount(RequestOptions options) {
    assert(options.extra['account'] is Account?);
    return options.extra['account'] ??= _findAccount(options.path);
  }

  static Account? _boundRequestAccount(RequestOptions options) {
    final path = options.path;
    final account = options.extra['account'];
    if (account is! Account ||
        account is NoAccount ||
        !_trusted(options.uri) ||
        options.uri.host == Uri.parse(HttpString.appBaseUrl).host ||
        _skipCookie(path)) {
      return null;
    }
    return account;
  }

  static Future<String> dioError(DioException error) async {
    switch (error.type) {
      case .badCertificate:
        return '证书有误！';
      case .badResponse:
        if (tvNetworkDiagnosticBuild) {
          final page = tvFeedPage(error.requestOptions);
          if (page != null) {
            return '$page 请求失败（HTTP ${error.response?.statusCode ?? "-"}），请查看网络诊断';
          }
        }
        final status = error.response?.statusCode;
        return status == null ? '服务器异常，请稍后重试' : '请求失败（HTTP $status），请稍后重试';
      case .cancel:
        return '请求已被取消，请重新请求';
      case .connectionError:
        return '连接错误，请检查网络设置';
      case .connectionTimeout:
        return '网络连接超时，请检查网络设置';
      case .receiveTimeout:
        return '响应超时，请稍后重试！';
      case .sendTimeout:
        return '发送请求超时，请检查网络设置';
      case .transformTimeout:
        return '转换响应数据超时！';
      case .unknown:
        String desc;
        try {
          desc = PlatformUtils.isMobile
              ? (await Connectivity().checkConnectivity()).first.desc
              : '';
        } catch (_) {
          desc = '';
        }
        return '$desc网络异常，请检查网络后重试';
    }
  }
}

extension _ConnectivityResultExt on ConnectivityResult {
  String get desc => const ['蓝牙', 'Wi-Fi', '局域', '流量', '无', '代理', '其他'][index];
}

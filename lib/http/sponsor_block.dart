import 'dart:convert';
import 'dart:io'
    show HandshakeException, HttpException, SecurityContext, SocketException;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/http/tv_community_transport.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, rootBundle;
import 'package:flutter/foundation.dart' show kDebugMode;

/// https://github.com/hanydd/BilibiliSponsorBlock/wiki/API
abstract final class SponsorBlock {
  static String get blockServer => Pref.blockServer;
  // Keep community requests separate from Bilibili's account and retry interceptors.
  static final _client = Dio(
    BaseOptions(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      sendTimeout: const Duration(seconds: 12),
      responseType: ResponseType.plain,
      // https://github.com/hanydd/BilibiliSponsorBlock/wiki/API#1-%E5%85%AC%E7%94%A8%E5%8F%82%E6%95%B0
      headers: kDebugMode
          ? null
          : {
              'origin': Constants.appName,
              'x-ext-version': BuildConfig.versionName,
            },
      validateStatus: (status) => true,
    ),
  );

  // Android 7.0 can lack the ISRG roots used by bsb.prts.cc. Keep
  // supplementary trust local to this one HTTPS origin on affected TVs.
  // Neither the global context nor a user-defined server is changed.
  static int tvAndroidApi = 0;
  static ({bool ipv4Only, ({String host, int port})? proxy})? tvNetwork;
  static Future<SecurityContext?>? _communityRoots;
  static Future<Dio>? _communityClient;
  static Future<Dio>? _customClient;
  // No URL, query, credentials or response body is retained.
  static final _recent = <String, String>{};
  static String get recentResults => _recent.values.join('\n\n');
  static const preferV6Key = 'tv.communityPreferV6';
  static bool preferV6 = false;
  static bool get supportsRouteChoice =>
      tvNetwork != null &&
      tvNetwork?.proxy == null &&
      blockServer == HttpString.sponsorBlockBaseUrl;
  static void setPreferV6(bool value) {
    if (preferV6 == value) return;
    preferV6 = value;
    _recent.clear();
    _pending.clear();
  }

  static const _native = MethodChannel('piliplus.tv/community');
  static bool _nativeRoute(String path) =>
      tvNetwork != null &&
      (tvNetwork?.ipv4Only == true || preferV6) &&
      tvNetwork?.proxy == null &&
      path.startsWith('${HttpString.sponsorBlockBaseUrl}/api/');

  static Future<Map<String, dynamic>> _androidRequest(
    String path, {
    Map<String, dynamic>? query,
    bool post = false,
    Object? data,
    bool probe = false,
    bool ipv6 = false,
  }) async {
    final uri = Uri.parse(path).replace(
      queryParameters: query?.map((k, v) => MapEntry(k, v.toString())),
    );
    try {
      final result = await _native
          .invokeMapMethod<String, dynamic>('request', {
            'url': uri.toString(),
            'post': post,
            'body': data == null ? null : jsonEncode(data),
            'probe': probe,
            'preferV6': ipv6,
          })
          .timeout(const Duration(seconds: 38));
      if (result != null) return result;
    } on MissingPluginException {
      return {'unsent': true, 'trace': '原生通道不可用'};
    } catch (_) {
      // A lost platform reply is never proof that a write was not sent.
    }
    return {'trace': '未收到原生请求结果'};
  }

  static Future<String> _androidProbe(String path, bool ipv6) async {
    final result = await _androidRequest(path, probe: true, ipv6: ipv6);
    final code = result['status'];
    return 'Android IPv${ipv6 ? 6 : 4}${code == null ? '' : ' · HTTP $code'}\n${result['trace']}';
  }

  static bool useCommunityRoots(String path, int sdk) {
    if (sdk != 24 && sdk != 25) return false;
    final uri = Uri.tryParse(path);
    return uri != null &&
        uri.isScheme('https') &&
        uri.hasAuthority &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        uri.origin == HttpString.sponsorBlockBaseUrl &&
        uri.path.startsWith('/api/');
  }

  static Future<SecurityContext?> _loadRoots() async {
    final tls = SecurityContext(withTrustedRoots: true);
    var loaded = false;
    for (final name in ['isrg-x1', 'isrg-x2']) {
      try {
        final file = await rootBundle.load('assets/tv/trust/$name.pem');
        tls.setTrustedCertificatesBytes(
          file.buffer.asUint8List(file.offsetInBytes, file.lengthInBytes),
        );
        loaded = true;
      } catch (_) {
        // A vendor may already supply this certificate. Retain system trust.
      }
    }
    return loaded ? tls : null;
  }

  static Future<TvCommunityTransport> _transport(String path) async {
    final network = tvNetwork;
    return TvCommunityTransport(
      ipv4Only: network?.ipv4Only ?? false,
      proxy: path.startsWith('${HttpString.sponsorBlockBaseUrl}/api/')
          ? network?.proxy
          : null,
      context: useCommunityRoots(path, tvAndroidApi)
          ? await (_communityRoots ??= _loadRoots())
          : null,
    );
  }

  static Future<String> diagnose() async {
    final path = _api(SponsorBlockApi.uptimeStatus);
    final transport = await _transport(path);
    final previous = _recent.values.toList();
    final reports = await Future.wait([
      if (_nativeRoute(path) && preferV6) _androidProbe(path, true),
      if (_nativeRoute(path)) _androidProbe(path, false),
      transport.diagnose(Uri.parse(path)).then((report) => 'Flutter · $report'),
    ]);
    return [...previous, ...reports].join('\n\n');
  }

  static Future<Dio> _configureCommunityClient(String path) async {
    final transport = await _transport(path);
    return Dio(_client.options.copyWith(followRedirects: false))
      ..httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: transport.createClient,
      );
  }

  // Dio IO reports connectionTimeout from openUrl, before writing any
  // headers or body. Never replay a vote after sending may have begun.
  static Future<Response> sendWithRecovery(
    Future<Response> Function(bool retry) send, {
    required bool vote,
    CancelToken? cancelToken,
  }) async {
    try {
      return await send(false);
    } on DioException catch (e) {
      if (cancelToken?.isCancelled == true ||
          e.error is HandshakeException ||
          e.response != null) {
        rethrow;
      }
      final retryRead =
          !vote &&
          (e.type == DioExceptionType.receiveTimeout ||
              e.type == DioExceptionType.connectionError ||
              (e.type == DioExceptionType.unknown &&
                  (e.error is SocketException || e.error is HttpException)));
      if (!retryRead && e.type != DioExceptionType.connectionTimeout) rethrow;
      return send(true);
    }
  }

  static Future<Response> _request(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? data,
    bool post = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final community = path.startsWith(
        '${HttpString.sponsorBlockBaseUrl}/api/',
      );
      final client = tvNetwork == null
          ? _client
          : community
          ? await (_communityClient ??= _configureCommunityClient(path))
          : await (_customClient ??= _configureCommunityClient(path));
      final vote =
          post && path.endsWith('/${SponsorBlockApi.voteOnSponsorTime}');
      final segments =
          !post && path.endsWith('/${SponsorBlockApi.skipSegments}');
      final native = _nativeRoute(path) && cancelToken == null;
      final ipv6 = native && preferV6;
      final name = vote ? '投票' : '获取片段';
      Future<Response> request(bool retry) => client.request<dynamic>(
        path,
        queryParameters: queryParameters,
        data: data,
        options: Options(
          method: post ? 'POST' : 'GET',
          persistentConnection: !community && (vote || segments) ? false : null,
          connectTimeout: retry ? const Duration(seconds: 20) : null,
          receiveTimeout: vote || retry ? const Duration(seconds: 24) : null,
        ),
        cancelToken: cancelToken,
      );
      Future<Response> send(bool retry) async {
        if (tvNetwork == null || !(segments || vote)) return request(retry);
        final timer = Stopwatch()..start();
        var phase = '建立连接';
        void record(String state) {
          if ((native && preferV6 != ipv6) ||
              path !=
                  _api(
                    vote
                        ? SponsorBlockApi.voteOnSponsorTime
                        : SponsorBlockApi.skipSegments,
                  )) {
            return;
          }
          final line = 'Flutter · $state · ${timer.elapsedMilliseconds}ms';
          _recent[name] = retry && _recent.containsKey(name)
              ? '${_recent[name]}\n$line'
              : '$name · $state · ${timer.elapsedMilliseconds}ms';
        }

        try {
          final result = await TvCommunityTransport.observe(
            () => request(retry),
            (stage) => phase = stage,
          );
          record('HTTP ${result.statusCode}');
          return result;
        } on DioException catch (e) {
          record(switch (e.type) {
            DioExceptionType.connectionTimeout => '$phase 超时',
            DioExceptionType.sendTimeout => '发送超时',
            DioExceptionType.receiveTimeout => '响应超时',
            DioExceptionType.cancel => '已取消',
            _ => e.error is HandshakeException ? 'TLS 握手失败' : '请求失败',
          });
          rethrow;
        }
      }

      final Response res;
      if (native) {
        final reply = await _androidRequest(
          path,
          query: queryParameters,
          post: post,
          data: data,
          ipv6: ipv6,
        );
        final code = reply['status'] as int?;
        if ((vote || segments) &&
            ipv6 == preferV6 &&
            path.startsWith('$blockServer/api/')) {
          _recent[name] =
              '$name · Android${code == null ? '' : ' HTTP $code'}\n${reply['trace']}';
        }
        if (code != null) {
          res = Response<dynamic>(
            requestOptions: RequestOptions(path: path),
            statusCode: code,
            data: reply['body'],
          );
        } else if (reply['unsent'] == true || !post) {
          // One fallback only. Never replay a possibly delivered POST.
          res = await send(true);
        } else {
          res = Response<dynamic>(
            requestOptions: RequestOptions(path: path),
            statusCode: -1,
            data: {'message': '未收到服务器确认，请先核对结果，避免重复提交'},
          );
        }
      } else {
        res = vote || segments
            ? await sendWithRecovery(send, vote: vote, cancelToken: cancelToken)
            : await send(false);
      }
      if (post &&
          res.statusCode == 200 &&
          !path.endsWith('/${SponsorBlockApi.viewedVideoSponsorTime}')) {
        _pending.clear();
      }
      if (res.data case final String text) {
        final trimmed = text.trim();
        if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
          try {
            res.data = jsonDecode(trimmed);
          } on FormatException {
            // Non-JSON responses are handled by the operation below.
          }
        }
      }
      return res;
    } on DioException catch (e) {
      return Response(
        statusCode: -1,
        requestOptions: e.requestOptions,
        data: {
          'message':
              e.type == DioExceptionType.badCertificate ||
                  e.error is HandshakeException
              ? '安全连接失败，请检查系统时间和服务器证书'
              : e.type == DioExceptionType.connectionTimeout
              ? '空降助手连接超时，请打开「连接诊断」'
              : post
              ? '未收到服务器确认，请先核对结果，避免重复提交'
              : e.type == DioExceptionType.receiveTimeout
              ? '空降助手响应超时，请稍后重试'
              : '无法连接空降助手服务器',
        },
      );
    }
  }

  static Error getErrMsg(Response res) {
    final statusMessage = switch (res.statusCode) {
      200 => '意料之外的响应',
      400 => '参数错误',
      403 => '被自动审核机制拒绝',
      404 => '未找到数据',
      405 => '该投票已提交或服务不支持此操作',
      409 => '重复提交',
      429 => '提交太快（触发速率控制）',
      500 => '服务器无法获取信息',
      -1 => res.data['message'].toString(), // DioException
      _ => res.statusMessage ?? res.statusCode.toString(),
    };
    return Error(statusMessage, code: res.statusCode);
  }

  static String _api(String url) => '$blockServer/api/$url';

  // Only coalesce concurrent, uncancellable reads of the same part.
  // A later manual refresh must always reach the server.
  static final _pending =
      <
        (String, String, int, bool),
        Future<LoadingState<List<SegmentItemModel>>>
      >{};
  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
    CancelToken? cancelToken,
  }) {
    if (cancelToken != null || tvNetwork == null) {
      return _fetchSegments(bvid, cid, cancelToken);
    }
    final key = (blockServer, bvid, cid, preferV6);
    return _pending.putIfAbsent(key, () {
      late final Future<LoadingState<List<SegmentItemModel>>> request;
      request = _fetchSegments(bvid, cid, null).whenComplete(() {
        if (identical(_pending[key], request)) _pending.remove(key);
      });
      return request;
    });
  }

  static Future<LoadingState<List<SegmentItemModel>>> _fetchSegments(
    String bvid,
    int cid,
    CancelToken? cancelToken,
  ) async {
    final res = await _request(
      _api(SponsorBlockApi.skipSegments),
      cancelToken: cancelToken,
      queryParameters: {
        'videoID': bvid,
        'cid': cid,
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        final items = SegmentItemModel.decodeList(list, cid: cid);
        if (list.isNotEmpty && items.isEmpty) return const Error('未收到本分集的有效片段');
        return Success(items);
      }
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<void>> voteOnSponsorTime({
    required String uuid,
    int? type,
    SegmentType? category,
  }) async {
    assert((type == null) != (category == null));
    final res = await _request(
      _api(SponsorBlockApi.voteOnSponsorTime),
      post: true,
      queryParameters: {
        'UUID': uuid,
        'type': ?type,
        'category': ?category?.name,
        'userID': Pref.blockUserID,
      },
    );
    return res.statusCode == 200 ? const Success(null) : getErrMsg(res);
  }

  static Future<LoadingState<void>> viewedVideoSponsorTime(String uuid) async {
    final res = await _request(
      _api(SponsorBlockApi.viewedVideoSponsorTime),
      post: true,
      data: {'UUID': uuid},
    );
    return res.statusCode == 200 ? const Success(null) : getErrMsg(res);
  }

  static Future<LoadingState<void>> uptimeStatus() async {
    final res = await _request(
      _api(SponsorBlockApi.uptimeStatus),
    );
    if (res.statusCode == 200 &&
        (num.tryParse(res.data.toString().trim())?.isFinite ?? false)) {
      return const Success(null);
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<UserInfo>> userInfo(
    List<String> query, {
    String? userId,
  }) async {
    final res = await _request(
      _api(SponsorBlockApi.userInfo),
      queryParameters: {
        'userID': userId ?? Pref.blockUserID,
        'values': jsonEncode(query),
      },
    );
    if (res.statusCode == 200 && res.data is Map<String, dynamic>) {
      try {
        return Success(UserInfo.fromJson(res.data));
      } catch (_) {
        return const Error('服务器未提供完整的贡献统计');
      }
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<List<SegmentItemModel>>> postSkipSegments({
    required String bvid,
    required int cid,
    required double videoDuration,
    required List<PostSegmentModel> segments,
  }) async {
    final res = await _request(
      _api(SponsorBlockApi.skipSegments),
      post: true,
      data: {
        'videoID': bvid,
        'cid': cid.toString(),
        'userID': Pref.blockUserID,
        'userAgent': kDebugMode
            ? Constants.userAgent
            : '${Constants.appName}/${BuildConfig.versionName}',
        'videoDuration': videoDuration,
        'segments': segments
            .map(
              (item) => {
                'segment': [item.segment.first, item.segment.second],
                'category': item.category.name,
                'actionType': item.actionType.name,
              },
            )
            .toList(),
      },
    );

    if (res.statusCode == 200 && res.data is List) {
      final list = res.data as List;
      // Some compatible servers acknowledge each submission with just its UUID.
      if (list.length != segments.length) return const Error('返回数量不符，请刷新片段后核对');
      final saved = <SegmentItemModel>[];
      final ids = <String>{};
      for (final (i, source) in segments.indexed) {
        final row = list[i];
        final uuid = row is Map ? row['UUID'] : row;
        if (uuid is! String || uuid.trim().isEmpty || !ids.add(uuid.trim())) {
          return const Error('片段编号缺失或重复，请刷新片段后核对');
        }
        saved.add(
          SegmentItemModel(
            cid: cid.toString(),
            uuid: uuid.trim(),
            category: source.category.name,
            actionType: source.actionType.name,
            segment: [
              (source.segment.first * 1000).round(),
              (source.segment.second * 1000).round(),
            ],
            videoDuration: videoDuration * 1000,
          ),
        );
      }
      return Success(saved);
    }
    return getErrMsg(res);
  }

  /// {
  ///   "bvID": string,     // B站视频BVID
  ///   "cid": string,      // 视频CID
  ///   "ytbID": string,    // YouTube视频ID
  ///   "UUID": string,     // 绑定记录的UUID（不是视频中片段的UUID，是绑定记录本身的UUID）
  ///   "votes": int,       // 绑定记录的投票数
  ///   "locked": int,      // 绑定记录是否锁定
  /// }
  /// TODO: show port video info dialog
  static Future<LoadingState<String>> getPortVideo({
    required String bvid,
    required int cid,
  }) async {
    final res = await _request(
      _api(SponsorBlockApi.portVideo),
      queryParameters: {
        'videoID': bvid,
        'cid': cid.toString(),
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['ytbID'] case String ytbId
            when RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(ytbId.trim())) {
          return Success(ytbId.trim());
        }
      }
    }
    return getErrMsg(res);
  }

  static Future<LoadingState<String>> postPortVideo({
    required String bvid,
    required int cid,
    required String ytbId,
    required int videoDuration,
  }) async {
    final res = await _request(
      _api(SponsorBlockApi.portVideo),
      post: true,
      data: {
        'bvID': bvid,
        'cid': cid.toString(),
        'ytbID': ytbId,
        'userID': Pref.blockUserID,
        'biliDuration': videoDuration,
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final Map<String, dynamic> data) {
        if (data['UUID'] case String uuid when uuid.trim().isNotEmpty) {
          return Success(uuid.trim());
        }
      }
    }
    return getErrMsg(res);
  }
}

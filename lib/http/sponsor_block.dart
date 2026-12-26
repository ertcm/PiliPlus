import 'dart:convert';
import 'dart:io' show HandshakeException, HttpClient, SecurityContext;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart' show rootBundle;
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
  static Future<Dio>? _communityClient;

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

  static Future<Dio> _configureCommunityClient() async {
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
    if (!loaded) return _client;
    return Dio(_client.options.copyWith(followRedirects: false))
      ..httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient(context: tls),
      );
  }

  static Future<Response> _request(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? data,
    bool post = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final client = useCommunityRoots(path, tvAndroidApi)
          ? await (_communityClient ??= _configureCommunityClient())
          : _client;
      final res = await client.request<dynamic>(
        path,
        queryParameters: queryParameters,
        data: data,
        options: Options(method: post ? 'POST' : 'GET'),
        cancelToken: cancelToken,
      );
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
          'message': post
              ? '连接异常，请先刷新确认操作结果'
              : e.type == DioExceptionType.badCertificate ||
                    e.error is HandshakeException
              ? '安全连接失败，请检查系统时间和服务器证书'
              : e.type == DioExceptionType.connectionTimeout ||
                    e.type == DioExceptionType.receiveTimeout
              ? '空降助手服务器连接超时，请稍后重试'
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

  static Future<LoadingState<List<SegmentItemModel>>> getSkipSegments({
    required String bvid,
    required int cid,
    CancelToken? cancelToken,
  }) async {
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

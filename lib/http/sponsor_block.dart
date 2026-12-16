import 'dart:convert';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block_api.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/models_new/sponsor_block/user_info.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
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

  static Future<Response> _request(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? data,
    bool post = false,
  }) async {
    try {
      final res = await _client.request<dynamic>(
        path,
        queryParameters: queryParameters,
        data: data,
        options: Options(method: post ? 'POST' : 'GET'),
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
        data: {'message': post ? '连接异常，请先刷新确认操作结果' : '无法连接空降助手服务器'},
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
  }) async {
    final res = await _request(
      _api(SponsorBlockApi.skipSegments),
      queryParameters: {
        'videoID': bvid,
        'cid': cid,
      },
    );

    if (res.statusCode == 200) {
      if (res.data case final List list) {
        final items = <SegmentItemModel>[];
        for (final row in list) {
          if (row is! Map<String, dynamic>) continue;
          if (row['cid'] != null && row['cid'].toString() != cid.toString()) {
            continue;
          }
          try {
            final item = SegmentItemModel.fromJson(row);
            if (item.segment.length == 2 && item.segment.first >= 0) {
              items.add(item);
            }
          } catch (_) {
            // A malformed community entry must not discard other valid marks.
          }
        }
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
        num.tryParse(res.data.toString().trim()) != null) {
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
      for (final (i, source) in segments.indexed) {
        final row = list[i];
        final uuid = row is Map ? row['UUID'] : row;
        if (uuid is! String || uuid.isEmpty) {
          return const Error('缺少片段编号，请刷新片段后核对');
        }
        saved.add(
          SegmentItemModel(
            cid: cid.toString(),
            uuid: uuid,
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
        if (data['ytbID'] case String ytbId) {
          return Success(ytbId);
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
        if (data['UUID'] case String uuid) {
          return Success(uuid);
        }
      }
    }
    return getErrMsg(res);
  }
}

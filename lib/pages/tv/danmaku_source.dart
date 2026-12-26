import 'dart:async';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/pages/tv/native_danmaku.dart';
import 'package:PiliPlus/utils/wbi_sign.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:protobuf/protobuf.dart' show InvalidProtocolBufferException;

/// Both endpoints use the same six-minute segments and DanmakuElem schema.
/// Keep the app response, including a closed or empty segment. Only switch
/// transports on a stalled request, never on a server refusal.
abstract final class TvDanmakuSource {
  static Future<DmSegMobileReply?> load({
    required int cid,
    required int? aid,
    required int part,
    required CancelToken token,
    required bool Function() current,
  }) => read(
    token: token,
    current: current,
    mobile: (child) async => (await DmGrpc.dmSegMobile(
      cid: cid,
      segmentIndex: part,
      cancelToken: child,
    )).dataOrNull,
    web: () async {
      TvNativeDanmaku.reportFallback(part);
      final params = await WbiSign.makSign({
        'type': 1,
        'oid': cid,
        if (aid != null && aid > 0) 'pid': aid,
        'segment_index': part,
      });
      if (token.isCancelled || !current()) return null;
      final response = await Request().get<Uint8List>(
        Api.webDanmaku,
        queryParameters: params,
        options: Options(responseType: ResponseType.bytes),
        cancelToken: token,
      );
      final bytes = response.data;
      if (token.isCancelled || !current()) return null;
      final mime = response.headers.value('content-type')?.toLowerCase() ?? '';
      final encoding = response.headers.value('content-encoding') ?? '';
      TvNativeDanmaku.reportWeb(
        part,
        response.statusCode ?? -1,
        bytes is Uint8List ? bytes.length : 0,
        mime.contains('json') || mime.contains('html'),
        encoding,
      );
      if (response.statusCode != 200 || bytes is! Uint8List) return null;
      if (mime.contains('json') || mime.contains('html')) return null;
      return decodeWeb(bytes, encoding);
    },
  );

  // Request disables automatic decompression. Dio skips the text decoder
  // for ResponseType.bytes, so decode HTTP compression before protobuf.
  @visibleForTesting
  static Future<DmSegMobileReply?> decodeWeb(
    Uint8List bytes,
    String encoding,
  ) async {
    final coding = encoding.trim().toLowerCase();
    if (coding == 'gzip' || coding == 'br') {
      // Even a small compressed response can expand to thousands of rows.
      return compute(_inflateAndParse, (bytes, coding));
    }
    if (coding.isNotEmpty && coding != 'identity') return null;
    return bytes.length > 64 * 1024 ? compute(parse, bytes) : parse(bytes);
  }

  static DmSegMobileReply? _inflateAndParse((Uint8List, String) input) {
    final (bytes, coding) = input;
    // Dart's streaming gzip decoder can accept an incomplete stream without
    // throwing. A single gzip member has a header, deflate data and an
    // eight-byte trailer containing the uncompressed size (ISIZE).
    if (coding == 'gzip' &&
        (bytes.length < 20 ||
            bytes[0] != 0x1f ||
            bytes[1] != 0x8b ||
            bytes[2] != 8)) {
      return null;
    }
    try {
      final decoded = Request.responseBytesDecoder(bytes, {
        'content-encoding': [coding],
      });
      if (coding == 'gzip' &&
          ByteData.sublistView(bytes)
                  .getUint32(bytes.length - 4, Endian.little) !=
              decoded.length) {
        return null;
      }
      return parse(decoded);
    } on Exception {
      // A truncated response is retryable, never an empty cached segment.
      return null;
    }
  }

  @visibleForTesting
  static DmSegMobileReply? parse(List<int> bytes) {
    try {
      final data = DmSegMobileReply.fromBuffer(bytes);
      // An unrelated but technically valid protobuf must not poison the cache.
      if (bytes.isNotEmpty && data.elems.isEmpty && !data.hasState()) {
        return null;
      }
      return data;
    } on InvalidProtocolBufferException {
      return null;
    } on FormatException {
      return null;
    }
  }

  @visibleForTesting
  static Future<DmSegMobileReply?> read({
    required CancelToken token,
    required bool Function() current,
    required Future<DmSegMobileReply?> Function(CancelToken child) mobile,
    required Future<DmSegMobileReply?> Function() web,
  }) async {
    bool active() => !token.isCancelled && current();
    if (!active()) return null;
    final child = CancelToken();
    final request = Future.any<DmSegMobileReply?>([
      Future.sync(() => mobile(child)),
      token.whenCancel.then((_) {
        if (!child.isCancelled) child.cancel();
        return null;
      }),
    ]);
    // Leave six seconds of the segment's overall deadline for the fallback.
    final reply = await request.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        if (!child.isCancelled) child.cancel();
        return active() ? web() : null;
      },
    );
    return active() ? reply : null;
  }
}

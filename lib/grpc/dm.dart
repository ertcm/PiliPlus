import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:fixnum/fixnum.dart';
import 'package:dio/dio.dart' show CancelToken;

abstract final class DmGrpc {
  static Future<LoadingState<DmSegMobileReply>> dmSegMobile({
    required int cid,
    required int segmentIndex,
    int type = 1,
    CancelToken? cancelToken,
  }) {
    return GrpcReq.request(
      GrpcUrl.dmSegMobile,
      DmSegMobileReq(
        oid: Int64(cid),
        segmentIndex: Int64(segmentIndex),
        type: type,
      ),
      DmSegMobileReply.fromBuffer,
      isolate: true,
      cancelToken: cancelToken,
    );
  }

  // A concatenation of repeated protobuf fields is one valid reply.
  // Keep the first segment's metadata and append only elems afterwards.
  // Validate every reply before it can replace a good offline file.
  static Uint8List _first(Uint8List bytes) {
    final first = DmSegMobileReply.fromBuffer(bytes);
    if (bytes.isNotEmpty) return bytes;
    first.state = 0;
    return first.writeToBuffer();
  }

  static Uint8List _rows(Uint8List bytes) {
    final part = DmSegMobileReply.fromBuffer(bytes);
    return DmSegMobileReply(elems: part.elems).writeToBuffer();
  }

  static Future<LoadingState<Uint8List>> offlineSegment({
    required int cid,
    required int segmentIndex,
    CancelToken? cancelToken,
  }) => GrpcReq.request(
    GrpcUrl.dmSegMobile,
    DmSegMobileReq(oid: Int64(cid), segmentIndex: Int64(segmentIndex), type: 1),
    segmentIndex == 1 ? _first : _rows,
    isolate: true,
    isolateSize: 32 * 1024,
    cancelToken: cancelToken,
  );

  static Future<LoadingState<DmViewReply>> dmView(
    int aid,
    int cid, {
    CancelToken? cancelToken,
  }) {
    return GrpcReq.request(
      GrpcUrl.dmView,
      DmViewReq(pid: Int64(aid), oid: Int64(cid), type: 1),
      DmViewReply.fromBuffer,
      cancelToken: cancelToken,
    );
  }

  static List<Subtitle>? dmViewToSubtitle(DmViewReply? dmView) {
    if (dmView == null) return null;

    if (dmView.hasSubtitle()) {
      final subtitles = dmView.subtitle.subtitles;
      if (subtitles.isNotEmpty) {
        return subtitles
            .map(
              (e) => Subtitle(
                id: e.id.toInt(),
                lan: e.lan,
                lanDoc: e.lanDoc,
                type: e.type.value,
                subtitleUrl: e.subtitleUrl,
                isAi: e.type == .AI,
              ),
            )
            .toList()
          ..sort();
      }
    }

    return null;
  }
}

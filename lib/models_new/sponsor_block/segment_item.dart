import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';

class SegmentItemModel {
  String? cid;
  String category;
  String? actionType;
  List<int> segment;
  String uuid;
  num? videoDuration;
  int? votes;

  SegmentItemModel({
    this.cid,
    required this.category,
    this.actionType,
    required this.segment,
    required this.uuid,
    this.videoDuration,
    this.votes,
  });

  factory SegmentItemModel.fromJson(Map<String, dynamic> json) =>
      SegmentItemModel(
        cid: json["cid"]?.toString(),
        category: json["category"],
        actionType: json["actionType"],
        segment: (json["segment"] as List)
            .map((e) => ((e as num) * 1000).round())
            .toList(),
        uuid: json["UUID"],
        videoDuration: json["videoDuration"] == null
            ? null
            : (json["videoDuration"] as num) * 1000,
        votes: int.tryParse(json['votes'].toString()),
      );

  factory SegmentItemModel.fromPgcJson(
    Map<String, dynamic> json,
    num? videoDuration,
  ) => SegmentItemModel(
    category: switch (json['clipType']) {
      'CLIP_TYPE_OP' => SegmentType.intro.name,
      'CLIP_TYPE_ED' => SegmentType.outro.name,
      _ => SegmentType.sponsor.name,
    },
    segment: [
      ((json['start'] as num) * 1000).round(),
      ((json['end'] as num) * 1000).round(),
    ],
    uuid: '',
    videoDuration: videoDuration,
  );

  Map<String, dynamic> toJson() => {
    'cid': ?cid,
    'category': category,
    'actionType': ?actionType,
    'segment': segment,
    'UUID': uuid,
    'videoDuration': ?videoDuration,
    'votes': ?votes,
  };

  factory SegmentItemModel.fromNormalizedJson(Map<String, dynamic> json) =>
      SegmentItemModel(
        cid: json["cid"]?.toString(),
        category: json["category"],
        actionType: json["actionType"],
        segment: (json["segment"] as List).fromCast<int>(),
        uuid: json["UUID"],
        videoDuration: json["videoDuration"],
        votes: int.tryParse(json['votes'].toString()),
      );

  /// Network times are seconds. Downloaded marks already use milliseconds.
  /// Decode each row in isolation so one obsolete row can't disable all skips.
  static List<SegmentItemModel> decodeList(
    List rows, {
    int? cid,
    bool cached = false,
  }) {
    final result = <SegmentItemModel>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map) continue;
      if (cid != null &&
          row['cid'] != null &&
          row['cid'].toString() != cid.toString()) {
        continue;
      }
      try {
        final map = row is Map<String, dynamic>
            ? row
            : Map<String, dynamic>.from(row);
        final item = cached
            ? SegmentItemModel.fromNormalizedJson(map)
            : SegmentItemModel.fromJson(map);
        if (item.segment.length != 2 ||
            item.segment.first < 0 ||
            item.segment.last < item.segment.first) {
          continue;
        }
        if (!SegmentType.values.any((type) => type.name == item.category)) {
          continue;
        }
        item.uuid = item.uuid.trim();
        // Built-in episode clips don't have a community identifier.
        if (item.uuid.isNotEmpty && !seen.add(item.uuid)) continue;
        result.add(item);
      } catch (_) {
        // Invalid or truncated row. Other marks can still be used.
      }
    }
    return result;
  }

  static List<SegmentItemModel>? fromCache(dynamic rows) =>
      rows is List ? decodeList(rows, cached: true) : null;
}

import 'package:PiliPlus/models_new/space/space_opus/item.dart';

class SpaceOpusData {
  bool? hasMore;
  List<SpaceOpusItemModel>? items;
  String? offset;

  SpaceOpusData({this.hasMore, this.items, this.offset});

  factory SpaceOpusData.fromJson(Map<String, dynamic> json) => SpaceOpusData(
    hasMore: switch (json['has_more']) {
      true || 1 || '1' => true,
      false || 0 || '0' => false,
      _ => null,
    },
    items: json['items'] is List
        ? (json['items'] as List)
              .whereType<Map<String, dynamic>>()
              .map(SpaceOpusItemModel.fromJson)
              .where((item) => item.opusId != null)
              .toList()
        : null,
    offset: switch (json['offset']) {
      String s => s,
      int i => i.toString(),
      _ => null,
    },
  );
}

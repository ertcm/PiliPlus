import 'package:PiliPlus/models_new/media_list/media_list.dart';

class MediaListData {
  List<MediaListItemModel> mediaList;
  final bool? hasMore;

  MediaListData({
    required this.mediaList,
    this.hasMore,
  });

  factory MediaListData.fromJson(Map<String, dynamic> json) => MediaListData(
    hasMore: switch (json['has_more']) {
      true || 1 => true,
      false || 0 => false,
      _ => null,
    },
    mediaList:
        (json['media_list'] as List<dynamic>?)
            ?.map((e) => MediaListItemModel.fromJson(e as Map<String, dynamic>))
            .toList() ??
        <MediaListItemModel>[],
  );
}

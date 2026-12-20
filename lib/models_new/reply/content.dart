import 'package:PiliPlus/utils/parse_int.dart';
import 'package:PiliPlus/models_new/reply/picture.dart';

class ReplyContent {
  Map? emotes;
  String? message;
  List<dynamic>? members;
  Map? jumpUrl;
  int? maxLine;
  List<ReplyPicture>? pictures;
  double? pictureScale;

  ReplyContent({
    this.emotes,
    this.message,
    this.members,
    this.jumpUrl,
    this.maxLine,
    this.pictures,
    this.pictureScale,
  });

  factory ReplyContent.fromJson(Map<String, dynamic> json) => ReplyContent(
    emotes: switch (json['emote'] ?? json['emotes']) {
      final Map values => values,
      _ => null,
    },
    message: json['message'] as String?,
    members: json['members'] is List ? json['members'] as List : null,
    jumpUrl: json['jump_url'] is Map ? json['jump_url'] as Map : null,
    maxLine: safeToInt(json['max_line']),
    pictures: json['pictures'] is List
        ? (json['pictures'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ReplyPicture.fromJson)
              .toList()
        : null,
    pictureScale: (json['picture_scale'] as num?)?.toDouble(),
  );
}

import 'package:PiliPlus/models_new/space/space_opus/cover.dart';
import 'package:PiliPlus/models_new/space/space_opus/stat.dart';

class SpaceOpusItemModel {
  String? content;
  String? opusId;
  Stat? stat;
  Cover? cover;

  SpaceOpusItemModel({
    this.content,
    this.opusId,
    this.stat,
    this.cover,
  });

  factory SpaceOpusItemModel.fromJson(Map<String, dynamic> json) =>
      SpaceOpusItemModel(
        content: json['content'] is String
            ? (json['content'] as String).trim()
            : null,
        opusId: _id(json['opus_id']),
        stat: json['stat'] is Map<String, dynamic>
            ? Stat.fromJson(json['stat'])
            : null,
        cover: json['cover'] is Map<String, dynamic>
            ? Cover.fromJson(json['cover'])
            : null,
      );
  static final _digits = RegExp(r'^[1-9]\d{0,23}$');
  static String? _id(Object? raw) {
    final id = raw?.toString();
    return id != null && _digits.hasMatch(id) ? id : null;
  }
}

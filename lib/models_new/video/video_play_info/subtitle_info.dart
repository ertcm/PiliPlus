import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';

class SubtitleInfo {
  List<Subtitle>? subtitles;
  bool incomplete = false;

  SubtitleInfo.fromJson(Map<String, dynamic> json) {
    incomplete = json['subtitles'] != null && json['subtitles'] is! List;
    if (json['subtitles'] case final List list when list.isNotEmpty) {
      final tracks =
          list
              .whereType<Map<String, dynamic>>()
              .map(Subtitle.fromJson)
              .where(
                (s) => s.lan.isNotEmpty && s.subtitleUrl?.isNotEmpty == true,
              )
              .toList()
            ..sort();
      incomplete = tracks.length != list.length;
      if (tracks.isNotEmpty) subtitles = tracks;
    }
  }
}

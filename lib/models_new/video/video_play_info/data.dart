import 'package:PiliPlus/models_new/video/video_play_info/interaction.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle_info.dart';
import 'package:PiliPlus/models_new/video/video_play_info/view_point.dart';

class PlayInfoData {
  int? lastPlayCid;
  SubtitleInfo? subtitle;
  List<ViewPoint>? viewPoints;
  Interaction? interaction;

  PlayInfoData({
    this.lastPlayCid,
    this.subtitle,
    this.viewPoints,
    this.interaction,
  });

  factory PlayInfoData.fromJson(Map<String, dynamic> json) => PlayInfoData(
    lastPlayCid: int.tryParse(json['last_play_cid'].toString()),
    subtitle: switch (json['subtitle']) {
      final Map<String, dynamic> data => SubtitleInfo.fromJson(data),
      _ => null,
    },
    viewPoints: ViewPoint.chapters(json['view_points']),
    interaction: switch (json['interaction']) {
      final Map<String, dynamic> data => Interaction.fromJson(data),
      _ => null,
    },
  );
}

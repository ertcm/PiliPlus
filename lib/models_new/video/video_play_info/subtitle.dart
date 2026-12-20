import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

class Subtitle implements Comparable<Subtitle> {
  int? id;
  late String lan;
  String? lanDoc;
  String? subtitleUrl;
  int? type;
  bool isAi = false;

  String toPath(String entryDirPath) => path.join(
    entryDirPath,
    PathUtils.subtitleDir,
    '$id${PathUtils.subtitleExt}',
  );

  LocalSubtitle toLocal(String entryDirPath) => LocalSubtitle(
    id: id,
    lan: lan,
    lanDoc: lanDoc,
    type: type,
    isAi: isAi,
    entryDirPath: entryDirPath,
  );

  Subtitle({
    required this.id,
    required this.lan,
    this.lanDoc,
    this.subtitleUrl,
    this.type,
    this.isAi = false,
  });

  Subtitle.fromJson(Map<String, dynamic> json) {
    id = int.tryParse((json['id'] ?? json['id_str']).toString());
    lan = json['lan'] is String ? (json['lan'] as String).trim() : '';
    type = int.tryParse(json['type'].toString());
    isAi = type == 1 || RegExp(r'^ai[-_]', caseSensitive: false).hasMatch(lan);
    final name = json['lan_doc'] is String
        ? (json['lan_doc'] as String).trim()
        : '';
    lanDoc =
        '${name.isEmpty ? lan : name}${isAi && !name.contains("（AI）") ? '（AI）' : ''}';
    if (json['subtitle_url'] case final String url) subtitleUrl = url.trim();
  }

  @override
  int compareTo(Subtitle other) {
    final thisHasZh = lan.contains('zh');
    final otherHasZh = other.lan.contains('zh');
    if (thisHasZh != otherHasZh) return thisHasZh ? -1 : 1;
    if (isAi != other.isAi) return isAi ? 1 : -1;
    return 0;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'lan': lan,
    'type': ?type,
    'lan_doc': ?lanDoc,
  };
}

class LocalSubtitle extends Subtitle {
  late final String path;

  LocalSubtitle({
    required super.id,
    required super.lan,
    required super.lanDoc,
    required super.type,
    required super.isAi,
    required String entryDirPath,
  }) {
    path = toPath(entryDirPath);
  }

  static List<LocalSubtitle>? fromCache(
    dynamic subtitles,
    String entryDirPath,
  ) {
    if (subtitles is! List) return null;
    final ids = <int>{};
    final tracks = <LocalSubtitle>[];
    for (final row in subtitles.whereType<Map<String, dynamic>>()) {
      final track = Subtitle.fromJson(row);
      final id = track.id;
      if (id == null || track.lan.isEmpty || !ids.add(id)) continue;
      tracks.add(track.toLocal(entryDirPath));
    }
    return tracks.isEmpty ? null : (tracks..sort());
  }
}

import 'dart:convert' show utf8;

import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

typedef ProgressivePart = ({String url, int durationMs});

/// mpv consumes an edit decision list. ExoPlayer receives the parts separately
/// so a seek across a boundary stays on a single timeline.
String progressivePlaylist(List<ProgressivePart> parts) {
  final buffer = StringBuffer('edl://!no_chapters;');
  for (final part in parts) {
    buffer.write('%${utf8.encode(part.url).length}%${part.url}');
    if (part.durationMs > 0) buffer.write(',length=${part.durationMs / 1000}');
    buffer.write(';');
  }
  return buffer.toString();
}

sealed class DataSource {
  final String videoSource;
  final String? audioSource;
  final List<ProgressivePart> parts;

  DataSource({
    required this.videoSource,
    required this.audioSource,
    this.parts = const [],
  });
}

class NetworkSource extends DataSource {
  final Map<String, Object>? routes;
  /// Called once after a recovered stream actually renders and advances.
  final void Function()? onVideoStable;
  final Future<NetworkSource?> Function(
    String reason,
    int attempt,
    bool Function() active,
  )?
  recover;
  final String? videoCodec;
  NetworkSource({
    this.routes,
    this.onVideoStable,
    this.recover,
    this.videoCodec,
    required super.videoSource,
    required super.audioSource,
    super.parts,
  });
}

class FileSource extends DataSource {
  final String dir;
  final bool isMp4;

  FileSource({
    required this.dir,
    required this.isMp4,
    required bool hasDashAudio,
    required String typeTag,
    List<int> durations = const [],
  }) : super(
         videoSource: path.join(
           dir,
           typeTag,
           isMp4 ? PathUtils.videoNameType1 : PathUtils.videoNameType2,
         ),
         audioSource: isMp4 || !hasDashAudio
             ? null
             : path.join(dir, typeTag, PathUtils.audioNameType2),
         parts: isMp4 && durations.length > 1
             ? [
                 for (final (i, duration) in durations.indexed)
                   (
                     url: Uri.file(path.join(dir, typeTag, '$i.mp4'))
                         .toString(),
                     durationMs: duration,
                   ),
               ]
             : const [],
       );
}

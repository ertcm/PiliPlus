import 'dart:io' show Directory, FileSystemException, Platform, Process;

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:path/path.dart' as path;

late final String tmpDirPath;

late final String appSupportDirPath;

late String downloadPath;

/// Android historically kept its default downloads on app-specific external
/// storage, distinct from the internal fallback.
String? androidDownloadRoot;
String get defaultDownloadRoot => androidDownloadRoot ?? defDownloadPath;

Future<bool> canUseDownloadRoot(String root, {bool create = false}) async {
  if (root.isEmpty || !path.isAbsolute(root) || root == path.rootPrefix(root)) {
    return false;
  }
  try {
    final directory = Directory(root);
    if (create) await directory.create(recursive: true);
    if (!directory.existsSync()) return false;
    final probe = await directory.createTemp('.pili-check-');
    await probe.delete();
    return true;
  } on FileSystemException {
    return false;
  } on ArgumentError {
    return false;
  }
}

/// A disconnected removable drive is temporary. Keep its saved location so it
/// can be picked up after reconnecting, without creating a replacement folder.
Future<String> resolveDownloadRoot({
  required String? saved,
  required String preferred,
  required String fallback,
}) async {
  if (saved != null && saved.isNotEmpty && await canUseDownloadRoot(saved)) {
    return saved;
  }
  if (preferred != fallback &&
      await canUseDownloadRoot(preferred, create: true)) {
    return preferred;
  }
  return fallback;
}

String get defDownloadPath =>
    path.join(appSupportDirPath, PathUtils.downloadDir);

abstract final class PathUtils {
  static const videoNameType1 = '0.mp4';
  static const _fileExt = '.m4s';
  static const audioNameType2 = 'audio$_fileExt';
  static const videoNameType2 = 'video$_fileExt';
  static const coverName = 'cover.jpg';
  static const danmakuName = 'danmaku.pb';
  static const downloadDir = 'download';
  static const subtitleDir = 'subtitles';
  static const subtitleExt = '.subtitle';

  static String buildShadersAbsolutePath(
    String baseDirectory,
    List<String> shaders,
  ) {
    return shaders
        .map((shader) => path.join(baseDirectory, shader))
        .join(Platform.isWindows ? ';' : ':');
  }

  static Future<void> openDir(String dirPath) async {
    try {
      final String executable;
      if (Platform.isWindows) {
        executable = 'explorer';
      } else if (Platform.isMacOS) {
        executable = 'open';
      } else if (Platform.isLinux) {
        executable = 'xdg-open';
      } else {
        throw UnimplementedError();
      }
      await Process.run(executable, [dirPath]);
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
  }
}

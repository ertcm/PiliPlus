const tvProjectUrl = 'https://github.com/ertcm/PiliPlus/tree/android-tv';
const tvGithubFeed =
    'https://raw.githubusercontent.com/ertcm/PiliPlus/android-tv/tv.json';
const tvGithubContents =
    'https://api.github.com/repos/ertcm/PiliPlus/contents/tv.json?ref=android-tv';

/// Only the built-in feed has a second endpoint. Resolve relative links
/// against the original file and validate identically on both paths.
Future<TvRelease> tvReadManifest(
  Uri source,
  String package,
  Future<Object?> Function(Uri) read,
) async {
  final Object? data;
  if (source.toString() == tvGithubFeed) {
    try {
      // Leave enough of the 15-second startup budget for the Contents API.
      data = await read(source).timeout(const Duration(seconds: 4));
    } on Exception {
      final fallback = await read(Uri.parse(tvGithubContents));
      return TvRelease.from(fallback, source, package);
    }
  } else {
    data = await read(source);
  }
  return TvRelease.from(data, source, package);
}

bool tvCheckDue(DateTime now, int timestamp) {
  if (timestamp <= 0 || timestamp > now.millisecondsSinceEpoch) return true;
  final last = DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: now.isUtc);
  return now.year != last.year ||
      now.month != last.month ||
      now.day != last.day;
}

String tvUpdateSource(
  String? saved, {
  String builtIn = const String.fromEnvironment('pili.tvFeed'),
}) {
  for (final candidate in [saved, builtIn]) {
    final value = candidate?.trim();
    if (value != null && tvSecureUpdate(Uri.tryParse(value))) return value;
  }
  return tvGithubFeed;
}

bool tvSecureUpdate(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !uri.hasFragment;

class TvRelease {
  const TvRelease(
    this.name,
    this.code,
    this.apk,
    this.sha,
    this.notes, {
    this.size,
    this.mirrors = const [],
  });
  final List<Uri> mirrors;
  final int? size;
  final String name, sha, notes;
  final int code;
  final Uri apk;

  /// Package and signer are checked on Android before these fields reach Dart.
  bool matchesPackage(Map<String, dynamic>? details) =>
      details != null && details['code'] == code && details['sha256'] == sha;

  factory TvRelease.from(Object? data, Uri source, String package) {
    if (data is! Map ||
        data['package'] != package ||
        data['versionCode'] is! int ||
        data['apk'] is! String ||
        data['versionName'] is! String ||
        data['sha256'] is! String) {
      throw const FormatException('需要对应本电视版的更新清单');
    }
    final file = (data['apk'] as String).trim();
    final version = (data['versionName'] as String).trim();
    final code = data['versionCode'] as int;
    if (file.isEmpty ||
        version.isEmpty ||
        code <= 0 ||
        (data['size'] is int && (data['size'] as int) > 512 * 1024 * 1024)) {
      throw const FormatException('请检查更新清单中的版本、文件名和大小');
    }
    final uri = source.resolve(file);
    final sha = (data['sha256'] as String).toLowerCase();
    if (!tvSecureUpdate(uri) || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const FormatException('安装包地址或校验值无效');
    }
    return TvRelease(
      version,
      code,
      uri,
      sha,
      (data['notes'] ?? '').toString(),
      mirrors: [
        if (data['mirrors'] case final List items)
          for (final value in items.whereType<String>().take(6))
            if (Uri.tryParse(value) case final url? when tvSecureUpdate(url))
              url,
      ],
      size: switch (data['size']) {
        final int n when n > 0 && n <= 512 * 1024 * 1024 => n,
        _ => null,
      },
    );
  }
}

const tvDownloadModes = ['自动切换', '清单原始地址', 'GitHub Releases', '自定义镜像'];

List<Uri> tvDownloadUrls(
  TvRelease release,
  int mode,
  String mirror, {
  required bool official,
}) {
  final file = release.apk.pathSegments.lastOrNull;
  Uri? asset;
  if (official && RegExp(r'^\d+\.\d+\.\d+$').hasMatch(release.name)) {
    // Archived manifests used a build suffix in both the tag and filename.
    for (final tag in [release.name, '${release.name}-${release.code}']) {
      if (file == 'PiliPlus-TV-$tag.apk') {
        asset = Uri.https(
          'github.com',
          '/ertcm/PiliPlus/releases/download/tv-v$tag/$file',
        );
        break;
      }
    }
  }
  final base = Uri.tryParse(mirror.trim());
  final custom =
      tvSecureUpdate(base) &&
          !base!.hasQuery &&
          file != null &&
          file.isNotEmpty &&
          !file.contains('/')
      ? base.replace(
          pathSegments: [...base.pathSegments.where((v) => v.isNotEmpty), file],
        )
      : null;
  if (mode == 2 && asset != null) return [asset];
  final path = release.apk.pathSegments;
  final contents =
      mode == 0 &&
          asset != null &&
          release.apk.host == 'raw.githubusercontent.com' &&
          path.length == 4 &&
          path[0] == 'ertcm' &&
          path[1] == 'PiliPlus' &&
          RegExp(r'^[0-9a-f]{40}$').hasMatch(path[2])
      ? Uri.https('api.github.com', '/repos/ertcm/PiliPlus/contents/$file', {
          'ref': path[2],
        })
      : null;
  final urls = <Uri>{
    if (mode == 3) ?custom,
    if (mode == 0) ?asset,
    ?contents,
    release.apk,
    if (mode == 0 || mode == 3) ...release.mirrors,
    if (mode == 3) ?asset,
  };
  return urls.toList();
}

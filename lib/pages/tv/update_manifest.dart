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
  Future<Object?> Function(Uri) read, {
  int? sdk,
  List<String> abis = const [],
}) async {
  final Object? data;
  if (source.toString() == tvGithubFeed) {
    try {
      // Leave enough of the 15-second startup budget for the Contents API.
      data = await read(source).timeout(const Duration(seconds: 4));
    } on Exception {
      final fallback = await read(Uri.parse(tvGithubContents));
      return tvSelectRelease(fallback, source, package, sdk, abis);
    }
  } else {
    data = await read(source);
  }
  return tvSelectRelease(data, source, package, sdk, abis);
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

// The root remains the universal artifact for pre-variant clients.
// Each optional variant is a complete, independently hashed release record.
TvRelease tvSelectRelease(
  Object? data,
  Uri source,
  String package,
  int? sdk,
  List<String> abis,
) {
  if (data is! Map || data['package'] != package) {
    throw const FormatException('更新产品不匹配');
  }
  final variants = data['variants'];
  if (variants != null && variants is! List) {
    throw const FormatException('分包清单格式错误');
  }
  TvRelease? best;
  // A translation layer on an Intel TV is not a supported native ARM OS.
  final osAbis = abis.firstOrNull?.startsWith('x86') == true
      ? abis.where((abi) => abi.startsWith('x86')).toList()
      : abis;
  var rank = osAbis.length + 1;
  for (final entry in [data, if (variants is List) ...variants]) {
    if (entry is! Map || entry['package'] != package) continue;
    final min = entry['minSdk'] ?? 24;
    final supported = entry['abis'];
    if (min is! int || min < 1 || min > (sdk ?? 24)) continue;
    if (supported == null && !identical(entry, data)) continue;
    if (supported != null && (supported is! List || supported.isEmpty)) {
      continue;
    }
    // Prefer the universal full APK for the same version. Never route
    // a 32-bit system to a different application or require a CPU probe.
    final osRank = supported is List
        ? osAbis.indexWhere(supported.contains)
        : 0;
    if (osRank < 0) continue;
    final universal =
        supported == null ||
        const [
          'arm64-v8a',
          'armeabi-v7a',
        ].every((id) => (supported as List).contains(id));
    final priority = universal ? 0 : osRank + 1;
    final candidate = TvRelease.from(entry, source, package);
    if (best == null ||
        candidate.code > best.code ||
        candidate.code == best.code && priority < rank) {
      best = candidate;
      rank = priority;
    }
  }
  return best ?? (throw const FormatException('当前系统或处理器无兼容的更新，请保留已安装版本'));
}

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

const tvDownloadModes = ['自动切换', '清单原始地址', 'GitHub Releases', '自定义镜像', 'Gitee'];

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
      if ([
        '',
        '-arm64-v8a',
        '-armeabi-v7a',
        '-x86_64',
      ].any((suffix) => file == 'PiliPlus-TV-$tag$suffix.apk')) {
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
  if (mode == 4) {
    if (!official || asset == null) return [];
    final expected = Uri.https(
      'gitee.com',
      asset.path.replaceFirst('/ertcm/PiliPlus/', '/ertcm/PiliPlus-TV/'),
    );
    return [
      if ([release.apk, ...release.mirrors].contains(expected)) expected,
    ];
  }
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

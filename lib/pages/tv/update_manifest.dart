const tvProjectUrl = 'https://github.com/ertcm/PiliPlus/tree/android-tv';
const tvGithubFeed =
    'https://raw.githubusercontent.com/ertcm/PiliPlus/android-tv/tv.json';

bool tvCheckDue(DateTime now, int timestamp) {
  final last = DateTime.fromMillisecondsSinceEpoch(timestamp);
  return timestamp <= 0 ||
      last.isAfter(now) ||
      now.year != last.year ||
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
  });
  final int? size;
  final String name, sha, notes;
  final int code;
  final Uri apk;
  factory TvRelease.from(Object? data, Uri source, String package) {
    if (data is! Map ||
        data['package'] != package ||
        data['versionCode'] is! int ||
        data['apk'] is! String ||
        data['versionName'] is! String ||
        data['sha256'] is! String) {
      throw const FormatException('需要对应本电视版的更新清单');
    }
    final uri = source.resolve(data['apk']);
    final sha = (data['sha256'] as String).toLowerCase();
    if (!tvSecureUpdate(uri) || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const FormatException('安装包地址或校验值无效');
    }
    return TvRelease(
      data['versionName'],
      data['versionCode'],
      uri,
      sha,
      (data['notes'] ?? '').toString(),
      size: switch (data['size']) {
        final int n when n > 0 && n <= 512 * 1024 * 1024 => n,
        _ => null,
      },
    );
  }
}

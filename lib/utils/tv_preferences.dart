import 'package:PiliPlus/models/common/video/cdn_type.dart';

typedef TvHttpProxy = ({String host, int port});

// A proxy setting is a single host:port, never a URI, user info or a list of
// directives. Keep Dio, the CDN probe and the native media client in sync.
TvHttpProxy? tvParseProxy(String raw) {
  if (raw.length > 259) return null;
  final parts = raw.split(':');
  if (parts.length != 2 || !RegExp(r'^[0-9]{1,5}$').hasMatch(parts.last)) {
    return null;
  }
  final port = int.tryParse(parts.last);
  if (port == null || port < 1 || port > 65535) return null;
  final host = parts.first.toLowerCase();
  if (host.isEmpty ||
      host.length > 253 ||
      host
          .split('.')
          .any(
            (part) =>
                part.isEmpty ||
                part.length > 63 ||
                part.startsWith('-') ||
                part.endsWith('-') ||
                !RegExp(r'^[a-z0-9_-]+$').hasMatch(part),
          )) {
    return null;
  }
  if (RegExp(r'^[0-9.]+$').hasMatch(host)) {
    final fields = host.split('.');
    if (fields.length != 4 ||
        fields.any((s) => s.length > 3 || int.parse(s) > 255)) {
      return null;
    }
  }
  return (host: host, port: port);
}

List<int> tvVisibleOrder(
  Object? value,
  int count, [
  List<int> keep = const [],
]) {
  final order = <int>{
    if (value is List)
      for (final v in value)
        if (v is int && v >= 0 && v < count) v,
  };
  if (order.isEmpty) return List.generate(count, (i) => i);
  return (order..addAll(keep)).toList();
}

// Button IDs are persisted. Keep the original More button at 10 and append
// Details as 11 without shifting existing shortcuts and custom layouts.
const tvRequiredControls = [0, 10];
List<int> tvControlOrder(Object? value) => value is List && value.isNotEmpty
    ? tvVisibleOrder(value, 14, tvRequiredControls)
    : [0, 12, 13, 1, 2, 3, 4, 5, 11, 6, 7, 8, 9, 10];

/// A portable layout intentionally contains no account, server or history data.
Map<String, Object> tvLayoutData(Map source) {
  final data = <String, Object>{};
  const values = <String, List<num>>{
    'tv.font': [.85, .9, 1.0, 1.05, 1.10, 1.15],
    'tv.scale': [.85, .9, .95, 1.0, 1.05, 1.1],
    'tv.dynCols': [3, 4, 5, 6],
    'tv.filmCols': [3, 4, 5, 6],
    'tvColumns': [3, 4, 5],
    'tv.mode': [0, 1, 2],
    'tv.engine': [0, 1, 2],
    'tv.balance': [0, 1, 2, 3],
    'superChatType': [0, 1, 2],
    'superResolutionType': [0, 1, 2],
    'pgcSkipType': [0, 1, 2, 3, 4],
    'followOrderType': [0, 1],
    'tv.render': [0, 1, 2],
    'btmProgressBehavior': [0, 1, 2, 3],
    'subtitlePreferenceV2': [0, 1, 2, 3],
    'rcmdSource': [0, 1, 2],
    'tv.interfaceMode': [0, 1, 2],
    'tv.images': [-1, 0, 1, 2],
    'tv.holdCard': [0, 1, 2, 3, 4, 5],
    'tv.back': [0, 1],
    'tv.timeout': [2, 3, 4, 5, 6, 8, 10],
    'tv.previewSize': [0, 1, 2],
    'tv.scrub': [0, 1, 2, 3],
    'tv.traverse': [10, 20, 30, 60, 90],
    'tv.holdStep': [5, 10, 15, 30, 60],
    'tv.holdMode': [0, 1, 2, 3],
  };
  for (final key in [
    'tv.author',
    'tv.highRate',
    'tv.online',
    'tv.apiApp',
    'tv.full',
    'tv.ipv4',
    'tv.communityPreferV6',
    'tv.failover',
    'tv.smartCdn',
    'tv.audioFallback',
    'tv.recover',
    'tv.autoLower',
    'tv.autoCodec',
    'tv.preload',
    'tv.cache',
    'tv.warmCdn',
    'tv.highLike',
    'tv.nativeDanmaku',
    'tv.followShield',
    'dynamicColor',
    'appRcmd',
    'enableShowDanmaku',
    'enableShowLiveDanmaku',
    'enableHA',
    'mergeDanmaku',
    'danmakuFixedV',
    'danmakuStatic2Scroll',
    'danmakuMassiveMode',
    'showDmChart',
    'showSeekPreview',
    'showVipDanmaku',
    'enableLivePhoto',
    'searchSuggestion',
    'enableSearchRcmd',
    'cdnSpeedTest',
    'disableAudioCDN',
    'enableCommAntifraud',
    'enableCreateDynAntifraud',
    'enableSaveLastData',
    'savedRcmdTip',
    'applyFilterToRelatedVideos',
    'exemptFilterForFollowed',
    'antiGoodsDyn',
    'antiGoodsReply',
    'tv.updates',
    'tv.autoUpdate',
    'reverseFromFirst',
    'enableSponsorBlock',
    'blockToast',
    'tvShowcase',
    'tv.custom',
    'tv.followFocus',
    'tv.collapse',
    'tv.detail',
    'tv.homeDetail',
    'tv.safe',
    'tv.paid',
    'tv.preview',
    'tv.clock',
    'tv.doubleBack',
    'tv.toggleOsd',
    'tv.touch',
    'tv.global',
    'tv.stats',
    'tv.resume',
    'tv.pgcReverse',
  ]) {
    if (source[key] case final bool v) data[key] = v;
  }
  for (final e in values.entries) {
    final value = source[e.key];
    if (value is num && e.value.contains(value)) {
      data[e.key] = e.value.first is double ? value.toDouble() : value.toInt();
    }
  }
  for (final key in [
    'tv.navigation',
    'tv.pages',
    'tv.buttons',
    for (final v in ['home', 'zone', 'live', 'cinema', 'mine']) 'tv.tabs.$v',
  ]) {
    if (source[key] case final List values
        when values.length <= 100 &&
            values.every((e) => e is int && e >= 0 && e < 100)) {
      data[key] = values.cast<int>().toSet().toList();
    }
  }
  for (final key in [
    'tv.down',
    'tv.start',
    for (int i = 0; i < 6; i++) 'tv.key.$i',
  ]) {
    if (source[key] case final int v
        when v >= 0 &&
            v <
                (key == 'tv.down'
                    ? 14
                    : key == 'tv.start'
                    ? 9
                    : 17)) {
      data[key] = v;
    }
  }
  for (final e in const <String, (int, int)>{
    'minDurationForRcmd': (0, 2147483647),
    'minPlayForRcmd': (0, 2147483647),
    'minLikeRatioForRecommend': (0, 100),
    'tv.cacheMb': (32, 4096),
    'tv.portraitQuality': (0, 129),
    'defaultAudioQa': (0, 40000),
    'defaultAudioQaCellular': (0, 40000),
    'defaultVideoQa': (1, 129),
    'defaultVideoQaCellular': (1, 129),
    'liveQuality': (0, 40000),
    'liveQualityCellular': (0, 40000),
    'danmakuWeight': (0, 11),
    'fontWeight': (0, 8),
    'subtitleFontWeight': (0, 8),
    'subtitlePaddingB': (0, 300),
    'retryDelay': (0, 30000),
    'retryCount': (0, 10),
    'fastForBackwardDuration': (1, 120),
    'customColor': (0, 0xffffffff),
  }.entries) {
    final v = source[e.key];
    if (v is int &&
        v >= e.value.$1 &&
        v <= e.value.$2 &&
        (e.key != 'customColor' || v < 19 || v >= 0xff000000)) {
      data[e.key] = v;
    }
  }
  for (final e in const <String, (double, double)>{
    'blockLimit': (0, double.maxFinite),
    'subtitleStrokeWidth': (0, 8),
    'bufferSize': (1, 256),
    'bufferSec': (0, 300),
    'liveBufferSize': (0, 512),
    'liveBufferSec': (0, 300),
    'danmakuShowArea': (0.01, 1),
    'danmakuOpacity': (0, 1),
    'subtitleBgOpaticy': (0, 1),
    'danmakuDuration': (1, 60),
    'danmakuStaticDuration': (1, 60),
    'danmakuLineHeight': (.5, 4),
    'strokeWidth': (0, 8),
    'danmakuFontScale': (.25, 4),
    'danmakuFontScaleFS': (.25, 4),
    'subtitleFontScale': (.25, 4),
    'subtitleFontScaleFS': (.25, 4),
  }.entries) {
    final v = source[e.key];
    if (v is num && v >= e.value.$1 && v <= e.value.$2) {
      data[e.key] = v.toDouble();
    }
  }
  for (final key in ['preferCodecs', 'preferCodecsCellular']) {
    final codecs = source[key];
    if (codecs is List &&
        codecs.isNotEmpty &&
        codecs.length <= 4 &&
        codecs.toSet().length == codecs.length &&
        const {'DVH1', 'AV1', 'HEVC', 'AVC'}.containsAll(codecs)) {
      data[key] = codecs.cast<String>().toList();
    }
  }
  final blocked = source['danmakuBlockType'];
  if (blocked is List &&
      blocked.length <= 5 &&
      blocked.every((e) => e is int && const {2, 4, 5, 6, 7}.contains(e))) {
    data['danmakuBlockType'] = blocked.cast<int>().toSet().toList();
  }
  for (final e in const {
    'hardwareDecoding': [
      'no',
      'auto',
      'auto-safe',
      'auto-copy',
      'mediacodec',
      'mediacodec-copy',
      'mediacodec,auto-safe',
    ],
    'audioNormalization': ['0', '1', '2'],
    'fallbackNormalization': ['0', '1', '2'],
  }.entries) {
    if (e.value.contains(source[e.key])) data[e.key] = source[e.key];
  }
  // Store only the ID of a built-in CDN. Never import a custom endpoint.
  final cdn = source['CDNService'];
  if (cdn is String && CDNService.values.asNameMap().containsKey(cdn)) {
    data['CDNService'] = cdn;
  }
  final lang = source['tv.subtitleLanguage'];
  if (lang is String && RegExp(r'^[a-zA-Z0-9_-]{0,24}$').hasMatch(lang)) {
    data['tv.subtitleLanguage'] = lang;
  }
  if (source['tv.pinnedSearches'] is List) {
    data['tv.pinnedSearches'] = [
      for (final (type, word) in tvPinnedSearches(source['tv.pinnedSearches']))
        '$type:$word',
    ];
  }
  return data;
}

Map<String, Object> tvVideoData(Map source) {
  final result = <String, Object>{};
  for (final e in {'playRepeat': 4, 'cacheVideoFit': 8}.entries) {
    final v = source[e.key];
    if (v is int && v >= 0 && v <= e.value) result[e.key] = v;
  }
  for (final k in ['playSpeedDefault', 'longPressSpeedDefault']) {
    final v = source[k];
    if (v is num && v >= 0.1 && v <= 8) result[k] = v.toDouble();
  }
  final speeds = source['speedsList'];
  if (speeds is List &&
      speeds.isNotEmpty &&
      (speeds.length <= 50 || speeds.length == 51 && speeds.contains(1)) &&
      speeds.every((n) => n is num && n >= .1 && n <= 8)) {
    result['speedsList'] = <double>{
      1,
      for (final n in speeds.cast<num>()) n.toDouble(),
    }.toList()..sort();
  }
  return result;
}

/// Rebuild diagnostic frames from known source locations only. Never copy raw
/// messages, request arguments, credentials, URLs or filesystem paths.
String tvLogRecord(Map data, {required bool detailed}) {
  final raw = (data['stackTrace'] ?? data['stack_trace'] ?? '').toString();
  final time = DateTime.tryParse(
    (data['dateTime'] ?? data['date_time'] ?? '').toString(),
  );
  final error = (data['error'] ?? data['exception'] ?? '').toString();
  final type =
      RegExp(r'^[a-zA-Z_][\w.]{0,60}(?:Error|Exception|Failure)\b')
          .firstMatch(error)
          ?.group(0) ??
      '应用异常';
  final lines = RegExp(r'(?:package:[\w.-]+/|dart:)[\w./-]+\.dart:\d+(?::\d+)?')
      .allMatches(raw)
      .map((m) => m.group(0)!)
      .where((v) => detailed || v.startsWith('package:PiliPlus/'));
  return [
    '${time?.toIso8601String() ?? ""}   $type',
    ...(detailed ? lines : lines.take(10)),
  ].join('\n');
}

/// An override for the current TV process. The saved history account stays
/// assigned, so turning private viewing off restores exactly that account.
enum TvPrivacy {
  off('关闭'),
  session('仅本次'),
  always('保存为永久');

  const TvPrivacy(this.label);
  final String label;
  static const key = 'tv.privateViewing';
  static TvPrivacy current = off;
  static TvPrivacy restore(bool saved) => saved ? always : off;
  static bool get active => current != off;
  bool get saved => this == always;
  bool remember(bool enabled) => enabled && this == off;
  bool get anonymousSearch => this != off;
  bool get anonymousHistory => this != off;
}

String? tvRuleError(String input) {
  if (input.isEmpty) return null;
  try {
    final pattern = RegExp(input, caseSensitive: false);
    if (pattern.hasMatch('')) return '规则会匹配空文本，请修改后再保存';
    return null;
  } on FormatException {
    return '表达式有误，请检查括号和转义符';
  }
}

/// Retain only unique items in the previous feed after a refresh. This never
/// runs across different accounts, sources or filter configurations.
List<T> tvOlderRecommendations<T>(
  List<T> old,
  List<T> fresh,
  String Function(T) key,
) {
  final seen = fresh.map(key).toSet();
  return (old.length > 200 ? old.take(50) : old)
      .where((e) => seen.add(key(e)))
      .toList();
}

List<(int, String)> tvPinnedSearches(Object? value) {
  if (value is! List) return [];
  final unique = <(int, String)>{};
  for (final item in value) {
    if (item is! String ||
        item.length < 3 ||
        item.length > 62 ||
        item[1] != ':') {
      continue;
    }
    final type = int.tryParse(item[0]);
    final word = item.substring(2).trim();
    if (type == null ||
        type < 1 ||
        type > 7 ||
        word.isEmpty ||
        word.contains(RegExp(r'[\x00-\x1F]'))) {
      continue;
    }
    unique.add((type, word));
    if (unique.length == 24) break;
  }
  return unique.toList();
}

List<int> tvRemovePage(List<int> pages, int removed) => [
  for (final id in pages)
    if (id != removed) id > removed ? id - 1 : id,
];

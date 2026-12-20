import 'dart:math' show max, min;

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';

int? _integer(Object? value) => switch (value) {
  int n => n,
  double n when n.isFinite && n.truncateToDouble() == n => n.toInt(),
  String s => int.tryParse(s),
  _ => null,
};
String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

String? _mediaUrl(Object? value) {
  final raw = _text(value);
  if (raw == null) return null;
  final url = raw.startsWith('//') ? 'https:$raw' : raw;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return url;
}

List<String>? _backups(Object? list) =>
    list is List ? list.map(_mediaUrl).nonNulls.toSet().toList() : null;
Iterable<Map<String, dynamic>> _rows(Object? raw) =>
    raw is List ? raw.whereType<Map<String, dynamic>>() : const [];

class PlayUrlModel {
  PlayUrlModel({
    this.from,
    this.result,
    this.message,
    this.quality,
    this.format,
    this.timeLength,
    this.acceptFormat,
    this.acceptDesc,
    this.acceptQuality,
    this.videoCodecid,
    this.seekParam,
    this.seekType,
    this.dash,
    this.supportFormats,
    this._lastPlayTime = 0,
    this.lastPlayCid,
  });

  String? from;
  String? result;
  String? message;
  int? quality;
  String? format;
  int? timeLength;
  String? acceptFormat;
  List<dynamic>? acceptDesc;
  List<int>? acceptQuality;
  int? videoCodecid;
  String? seekParam;
  String? seekType;
  Dash? dash;
  List<Durl>? durl;
  List<FormatItem>? supportFormats;
  Volume? volume;
  bool damagedVolume = false, damagedClips = false;

  late int _lastPlayTime;
  int get lastPlayTime => _lastPlayTime;
  set lastPlayTime(Object? raw) {
    final value = _integer(raw);
    if (value != null && value > 0) {
      _lastPlayTime = value;
    } else {
      _lastPlayTime = 0;
    }
  }

  int? lastPlayCid;
  String? curLanguage;
  Language? language;
  List<SegmentItemModel>? clipInfoList;

  int get missingVideoQualityBelowHighest {
    final available = dash?.video?.availableVideoQualities;
    if (available == null || available.isEmpty) return -1;
    final highest = available.reduce(max);
    var best = -1;
    for (final format in supportFormats ?? const <FormatItem>[]) {
      final code = format.quality;
      if (code != null &&
          code > 0 &&
          code > best &&
          code < highest &&
          !available.contains(code)) {
        best = code;
      }
    }
    return best;
  }

  PlayUrlModel.fromJson(Map<String, dynamic> json) {
    from = _text(json['from']);
    result = _text(json['result']);
    message = _text(json['message']);
    quality = _integer(json['quality']);
    format = _text(json['format']);
    timeLength = _integer(json['timelength']);
    acceptFormat = _text(json['accept_format']);
    if (json['accept_description'] case final List values) {
      acceptDesc = values.whereType<String>().toList();
    }
    if (json['accept_quality'] case final List values) {
      acceptQuality = values
          .map(_integer)
          .nonNulls
          .where((id) => id > 0)
          .toList();
    }
    videoCodecid = _integer(json['video_codecid']);
    seekParam = _text(json['seek_param']);
    seekType = _text(json['seek_type']);
    supportFormats = _rows(json['support_formats'])
        .map(FormatItem.fromJson)
        .where((f) => (f.quality ?? 0) > 0)
        .toList();
    if (json['dash'] case final Map<String, dynamic> data) {
      dash = Dash.fromJson(data, supportFormats);
    }
    if (json['durl'] case final List parts) {
      // Unlike alternative DASH tracks, progressive parts are consecutive.
      // Keep an unusable placeholder so a gap cannot truncate the timeline.
      durl = [
        for (final part in parts)
          part is Map<String, dynamic> ? Durl.fromJson(part) : Durl(),
      ];
    }
    final rawLevel = json['volume'];
    volume = Volume.fromCache(rawLevel);
    damagedVolume =
        rawLevel != null &&
        volume == null &&
        (rawLevel is! Map || rawLevel.isNotEmpty);
    lastPlayTime = _integer(json['last_play_time']);
    lastPlayCid = _integer(json['last_play_cid']);
    curLanguage = _text(json['cur_language']);
    if (json['language'] case final Map<String, dynamic> data) {
      language = Language.fromJson(data);
    }
    if (json['clip_info_list'] case final List list) {
      final clips = <SegmentItemModel>[];
      for (final row in _rows(list)) {
        final start = row['start'], end = row['end'];
        if (start is! num ||
            end is! num ||
            !start.isFinite ||
            !end.isFinite ||
            start < 0 ||
            end <= start ||
            end > 3600000000) {
          continue;
        }
        clips.add(SegmentItemModel.fromPgcJson(row, timeLength));
      }
      damagedClips = clips.length != list.length;
      if (clips.isNotEmpty || list.isEmpty) clipInfoList = clips;
    } else {
      damagedClips = json['clip_info_list'] != null;
    }
  }
}

class Language {
  Language({
    this.support,
    this.items,
  });

  bool? support;
  List<LanguageItem>? items;

  Language.fromJson(Map<String, dynamic> json) {
    support = json['support'] == true || json['support'] == 1;
    items =
        _rows(json['items'])
            .map(LanguageItem.fromJson)
            .where((item) => item.lang != null)
            .toList()
          ..sort(_sort);
  }
}

int _sort(LanguageItem a, LanguageItem b) {
  final aHasZh = a.lang?.contains('zh') ?? false;
  final bHasZh = b.lang?.contains('zh') ?? false;
  if (aHasZh != bHasZh) return aHasZh ? -1 : 1;
  if (a.isAi != b.isAi) return a.isAi ? 1 : -1;
  return 0;
}

class LanguageItem {
  LanguageItem({
    this.lang,
    this.title,
    this.subtitleLang,
  });

  String? lang;
  String? title;
  String? subtitleLang;
  bool isAi = false;

  LanguageItem.fromJson(Map<String, dynamic> json) {
    lang = _text(json['lang']);
    isAi = _integer(json['production_type']) == 2;
    final name = _text(json['title']) ?? lang ?? '';
    title = isAi && !name.contains('（AI）') ? '$name（AI）' : name;
    subtitleLang = _text(json['subtitle_lang']);
  }
}

class Dash {
  Dash({
    this.duration,
    this.minBufferTime,
    this.video,
    this.audio,
  });

  int? duration;
  double? minBufferTime;
  List<VideoItem>? video;
  List<AudioItem>? audio;

  Dash.fromJson(Map<String, dynamic> json, List<FormatItem>? supportFormats) {
    duration = _integer(json['duration']);
    final buffer = json['minBufferTime'] ?? json['min_buffer_time'];
    final seconds = buffer is num
        ? buffer.toDouble()
        : double.tryParse(buffer.toString());
    if (seconds != null && seconds.isFinite && seconds >= 0) {
      minBufferTime = seconds;
    }
    video = _rows(json['video'])
        .map((e) => VideoItem.fromJson(e, supportFormats))
        .where((e) => e.id > 0 && e.playUrls.isNotEmpty)
        .toList();
    final tracks = <AudioItem>[];
    final seen = <int>{};
    for (final source in [
      if (json['flac'] case {'audio': final audio}) audio,
      if (json['dolby'] case {'audio': final audio}) audio,
      json['audio'],
    ]) {
      for (final row
          in source is Map<String, dynamic> ? [source] : _rows(source)) {
        final track = AudioItem.fromJson(row);
        if (track.id > 0 && track.playUrls.isNotEmpty && seen.add(track.id)) {
          tracks.add(track);
        }
      }
    }
    audio = tracks.isEmpty ? null : tracks;
  }
}

class Durl {
  int? order;
  int? length;
  int? size;
  String? ahead;
  String? vhead;
  String? url;
  List<String>? backupUrl;

  Durl({
    this.order,
    this.length,
    this.size,
    this.ahead,
    this.vhead,
    this.url,
    this.backupUrl,
  });

  factory Durl.fromJson(Map<String, dynamic> json) {
    return Durl(
      order: _integer(json['order']),
      length: _integer(json['length']),
      size: _integer(json['size']),
      ahead: _text(json['ahead']),
      vhead: _text(json['vhead']),
      url: _mediaUrl(json['url']),
      backupUrl: _backups(json['backup_url'] ?? json['backupUrl']),
    );
  }

  Iterable<String> get playUrls sync* {
    if (url?.isNotEmpty == true) yield url!;
    if (backupUrl?.isNotEmpty == true) yield* backupUrl!;
  }
}

abstract class BaseItem {
  late int id;
  String? baseUrl;
  List<String>? backupUrl;
  int? bandWidth;
  String? mimeType;
  String? codecs;
  int? width;
  int? height;
  String? frameRate;
  String? sar;
  int? startWithSap;
  Map? segmentBase;
  int? codecid;

  BaseItem({
    required this.id,
    this.baseUrl,
    this.backupUrl,
    this.bandWidth,
    this.mimeType,
    this.codecs,
    this.width,
    this.height,
    this.frameRate,
    this.sar,
    this.startWithSap,
    this.segmentBase,
    this.codecid,
  });

  BaseItem.fromJson(Map<String, dynamic> json) {
    id = _integer(json['id']) ?? 0;
    baseUrl = _mediaUrl(json['baseUrl']) ?? _mediaUrl(json['base_url']);
    backupUrl = _backups(json['backupUrl'] ?? json['backup_url']);
    bandWidth = _integer(json['bandWidth'] ?? json['bandwidth']);
    mimeType = _text(json['mime_type'] ?? json['mimeType']);
    codecs = _text(json['codecs'])?.toLowerCase();
    width = _integer(json['width']);
    height = _integer(json['height']);
    final frame = json['frameRate'] ?? json['frame_rate'];
    frameRate = frame is num ? frame.toString() : _text(frame);
    sar = _text(json['sar']);
    startWithSap = _integer(json['startWithSap'] ?? json['start_with_sap']);
    final segment = json['segmentBase'] ?? json['segment_base'];
    if (segment is Map) segmentBase = segment;
    codecid = _integer(json['codecid']);
  }

  Iterable<String> get playUrls sync* {
    if (baseUrl?.isNotEmpty == true) yield baseUrl!;
    if (backupUrl?.isNotEmpty == true) yield* backupUrl!;
  }
}

class VideoItem extends BaseItem {
  late VideoQuality quality;

  VideoItem({
    required super.id,
    super.baseUrl,
    super.backupUrl,
    super.bandWidth,
    super.mimeType,
    super.codecs,
    super.width,
    super.height,
    super.frameRate,
    super.sar,
    super.startWithSap,
    super.segmentBase,
    super.codecid,
    required this.quality,
  });

  VideoItem.fromJson(super.json, List<FormatItem>? formats) : super.fromJson() {
    quality = VideoQuality.fromFormat(id, formats);
  }
}

class AudioItem extends BaseItem {
  late String quality;

  AudioItem.fromJson(super.json) : super.fromJson() {
    quality = AudioQuality.fromCode(id).desc;
  }
}

extension BaseItemExt<T extends BaseItem> on List<T> {
  void merge(List<T>? other) {
    if (other == null) return;
    final keys = {
      for (final item in this) (item.id, item.codecid ?? item.codecs),
    };
    for (final item in other) {
      if (keys.add((item.id, item.codecid ?? item.codecs))) {
        add(item);
      }
    }
    sort((a, b) => b.id.compareTo(a.id));
  }

  Set<int> get availableVideoQualities => map((i) => i.id).toSet();
}

class FormatItem {
  FormatItem({
    this.quality,
    this.format,
    this.newDesc,
    this.displayDesc,
    this.codecs,
  });

  int? quality;
  String? format;
  String? newDesc;
  String? displayDesc;
  List<String>? codecs;

  FormatItem.fromJson(Map<String, dynamic> json) {
    quality = _integer(json['quality']);
    format = _text(json['format']);
    newDesc = _text(json['new_description']);
    displayDesc = _text(json['display_desc']);
    if (json['codecs'] case final List raw) {
      codecs = raw.map(_text).nonNulls.map((c) => c.toLowerCase()).toList();
    }
  }
}

class Volume {
  Volume({
    required this.measuredI,
    required this.measuredLra,
    required this.measuredTp,
    required this.measuredThreshold,
    required this.targetOffset,
    required this.targetI,
    required this.targetTp,
    // required this.multiSceneArgs,
  });

  final num measuredI;
  final num measuredLra;
  final num measuredTp;
  final num measuredThreshold;
  final num targetOffset;
  final num targetI;
  final num targetTp;

  // final MultiSceneArgs? multiSceneArgs;

  // FFmpeg loudnorm 滤镜的标准有效范围（https://ffmpeg.org/ffmpeg-filters.html#loudnorm）
  static const double minTpValue = -9.0;
  static const double maxTpValue = 0.0;

  factory Volume.fromJson(Map<String, dynamic> json) {
    return Volume(
      measuredI: json["measured_i"] ?? 0,
      measuredLra: json["measured_lra"] ?? 0,
      measuredTp: json["measured_tp"] ?? 0,
      measuredThreshold: json["measured_threshold"] ?? 0,
      targetOffset: json["target_offset"] ?? 0,
      targetI: json["target_i"] ?? 0,
      targetTp: json["target_tp"] ?? 0,
      // multiSceneArgs: json["multi_scene_args"] == null ? null : MultiSceneArgs.fromJson(json["multi_scene_args"]),
    );
  }

  Map<String, dynamic> toJson() => {
    'measured_i': measuredI,
    'measured_lra': measuredLra,
    'measured_tp': measuredTp,
    'measured_threshold': measuredThreshold,
    'target_offset': targetOffset,
    'target_i': targetI,
    'target_tp': targetTp,
  };

  static Volume? fromCache(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    var hasMeasurement = false;
    for (final key in const [
      'measured_i',
      'measured_lra',
      'measured_tp',
      'measured_threshold',
      'target_offset',
      'target_i',
      'target_tp',
    ]) {
      final value = json[key];
      if (value == null) continue;
      if (value is! num || !value.isFinite) return null;
      hasMeasurement = true;
    }
    return hasMeasurement ? Volume.fromJson(json) : null;
  }

  String format(Map<String, num> config) {
    final lra = max(config['lra'] ?? 11, measuredLra);
    num i = config['i'] ?? targetI;
    final tp = min(
      config['tp'] ?? targetTp,
      measuredTp,
    ).clamp(minTpValue, maxTpValue);
    final offset = config['offset'] ?? targetOffset;
    num measuredI = this.measuredI;
    if (measuredI > 0) {
      i -= measuredI;
      measuredI = 0;
    }
    num measuredThreshold = this.measuredThreshold;
    if (measuredThreshold > 0) {
      measuredThreshold = 0;
    }

    return 'LRA=$lra:I=$i:TP=$tp:offset=$offset:linear=true:measured_I=$measuredI:measured_LRA=$measuredLra:measured_TP=$measuredTp:measured_thresh=$measuredThreshold';
  }

  bool get isNotEmpty =>
      measuredI != 0 ||
      measuredLra != 0 ||
      measuredTp != 0 ||
      measuredThreshold != 0;
}

import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/post_segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';

String? tvYoutubeId(String value) {
  final raw = value.trim();
  final pattern = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  if (pattern.hasMatch(raw)) return raw;
  final link = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (link == null || !['https', 'http'].contains(link.scheme)) return null;
  final path = link.pathSegments;
  final id = switch (link.host) {
    'youtu.be' => path.firstOrNull,
    'youtube.com' || 'www.youtube.com' || 'm.youtube.com' =>
      path.firstOrNull == 'watch'
          ? link.queryParameters['v']
          : path.length == 2 && ['embed', 'shorts', 'live'].contains(path.first)
          ? path.last
          : null,
    _ => null,
  };
  return id != null && pattern.hasMatch(id) ? id : null;
}

/// The editor keeps integer milliseconds. Only the wire format uses seconds.
class SegmentDraft {
  SegmentDraft(int position) : start = position, end = position;

  List<Object> get record => [start, end, category.name, action.name];
  static SegmentDraft? restore(Object? data) {
    if (data case [int start, int end, String category, String action]) {
      final kind = SegmentType.values
          .where((e) => e.name == category)
          .firstOrNull;
      final behavior = ActionType.values
          .where((e) => e.name == action)
          .firstOrNull;
      if (kind != null &&
          behavior != null &&
          kind.toActionType.contains(behavior) &&
          start >= 0 &&
          end >= 0) {
        return SegmentDraft(start)
          ..end = end
          ..category = kind
          ..action = behavior;
      }
    }
    return null;
  }

  int start, end;
  SegmentType category = SegmentType.sponsor;
  ActionType action = ActionType.skip;
  bool get point => action == ActionType.poi;
  bool get full => action == ActionType.full;
  (int, int) get range => full ? (0, 0) : (start, point ? start : end);

  void classify(SegmentType value) {
    category = value;
    if (!value.toActionType.contains(action)) action = value.toActionType.first;
  }

  void mark(bool first, int position, int duration) {
    if (first) {
      start = position.clamp(0, duration);
      if (end < start) end = start;
    } else {
      end = position.clamp(0, duration);
    }
  }

  String? invalid(int duration) {
    if (duration <= 0) return '视频时长未知';
    if (!category.toActionType.contains(action)) return '分类与行为不匹配';
    if (full) return null;
    if (start < 0 || start >= duration || !point && end > duration) {
      return '时间超出视频范围';
    }
    if (!point && end <= start) return '终点需要晚于起点';
    return null;
  }

  PostSegmentModel toPost() => PostSegmentModel(
    segment: Pair(first: range.$1 / 1000, second: range.$2 / 1000),
    category: category,
    actionType: action,
  );

  String get span => full
      ? '整个视频'
      : point
      ? markTime(start)
      : '${markTime(start)} – ${markTime(end)}';
  String get label => '${category.shortTitle} · ${action.title}    $span';
}

String? validateBatch(List<SegmentDraft> drafts, int duration) {
  if (drafts.isEmpty) return '尚未添加片段';
  final seen = <(SegmentType, ActionType, int, int)>{};
  for (final (i, d) in drafts.indexed) {
    final problem = d.invalid(duration);
    if (problem != null) return '第 ${i + 1} 段 · $problem';
    if (!seen.add((d.category, d.action, d.range.$1, d.range.$2))) {
      return '第 ${i + 1} 段与之前的标记重复';
    }
  }
  return null;
}

String markTime(int ms) {
  String pad(int n) => n.toString().padLeft(2, '0');
  final hours = ms ~/ 3600000;
  final prefix = hours > 0 ? '$hours:' : '';
  return '$prefix${pad(ms ~/ 60000 % 60)}:${pad(ms ~/ 1000 % 60)}.${(ms % 1000).toString().padLeft(3, '0')}';
}

int? parseMarkTime(String input) {
  final text = input.trim().replaceAll('：', ':');
  if (!RegExp(r'^(?:\d{1,4}:){0,2}\d{1,7}(?:\.\d{1,3})?$').hasMatch(text)) {
    return null;
  }
  final parts = text.split('.');
  final fields = parts.first.split(':').map(int.parse).toList();
  if (fields.skip(1).any((n) => n >= 60)) return null;
  final seconds = fields.fold(0, (total, n) => total * 60 + n);
  return seconds * 1000 +
      (parts.length == 2 ? int.parse(parts.last.padRight(3, '0')) : 0);
}

String? normalizeBlockServer(String raw) {
  final base = raw
      .trim()
      .replaceFirst(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'/api$'), '');
  final uri = Uri.tryParse(base);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.host.contains('%') ||
      base.contains(RegExp(r'[\s\\]')) ||
      uri.port == 0 ||
      uri.port > 65535) {
    return null;
  }
  if (uri.scheme != 'https' &&
      !(uri.scheme == 'http' &&
          const {'localhost', '127.0.0.1', '::1'}.contains(uri.host))) {
    return null;
  }
  return uri.toString();
}

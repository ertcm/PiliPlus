import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';

class ViewPoint {
  int? type;
  int? from;
  int? to;
  String? content;
  String? imgUrl;

  ViewPoint({
    this.type,
    this.from,
    this.to,
    this.content,
    this.imgUrl,
  });

  factory ViewPoint.fromJson(Map<String, dynamic> json) => ViewPoint(
    type: int.tryParse(json['type'].toString()),
    from: int.tryParse(json['from'].toString()),
    to: int.tryParse(json['to'].toString()),
    content: json['content'] is String ? json['content'] : null,
    imgUrl: json['imgUrl'] is String ? json['imgUrl'] : null,
  );

  // Mixed view_points responses may contain other kinds of markers. A single
  // malformed record must not hide unrelated chapters or subtitle metadata.
  static List<ViewPoint>? chapters(Object? raw, {bool cached = false}) {
    if (raw is! List) return null;
    final result = <int, ViewPoint>{};
    var previousEnd = 0;
    for (final row in raw.whereType<Map<String, dynamic>>()) {
      final item = ViewPoint.fromJson(row);
      if (item.type != 2 && !(cached && row['type'] == null)) continue;
      final from = row['from'] == null ? previousEnd : item.from;
      final to = item.to;
      if (from == null || from < 0 || to == null || to <= from) continue;
      item
        ..from = from
        ..type = 2;
      result.putIfAbsent(from, () => item);
      previousEnd = to;
    }
    if (result.isEmpty) return null;
    return result.values.toList()..sort((a, b) => a.from!.compareTo(b.from!));
  }

  static List<ViewPoint>? fromCache(dynamic viewPoints) =>
      chapters(viewPoints, cached: true);

  Map<String, dynamic> toJson() => {
    'type': type,
    'from': from,
    'to': to,
    'content': content,
    'imgUrl': imgUrl,
  };

  ViewPointSegment toSegment(double duration) {
    final end = (to! / duration).clamp(0.0, 1.0);
    return ViewPointSegment(
      end: end,
      title: content,
      url: imgUrl,
      from: from,
      to: to,
    );
  }
}

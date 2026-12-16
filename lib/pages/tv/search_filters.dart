import 'package:PiliPlus/models/common/search/article_search_type.dart';
import 'package:PiliPlus/models/common/search/user_search_type.dart';
import 'package:PiliPlus/models/common/search/video_search_type.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

// Mirrors the order of Channel.search when a keyword is present.
enum TvSearchTab {
  input,
  all,
  latest,
  bangumi,
  cinema,
  live,
  user,
  article;

  List<TvSearchField> fields(String keyword) {
    if (keyword.isEmpty) return const [];
    return switch (this) {
      all || latest =>
        isTvBvid(keyword)
            ? const []
            : [
                if (this == all) TvSearchField.order,
                TvSearchField.duration,
                TvSearchField.zone,
                TvSearchField.time,
              ],
      user => const [TvSearchField.userOrder, TvSearchField.userType],
      article => const [TvSearchField.articleOrder, TvSearchField.articleZone],
      _ => const [],
    };
  }
}

bool isTvBvid(String word) => RegExp(r'^BV[a-zA-Z0-9]{10}$').hasMatch(word);

enum TvSearchField {
  order('排序'),
  duration('时长'),
  zone('分区'),
  time('发布时间'),
  userOrder('排序'),
  userType('用户类型'),
  articleOrder('排序'),
  articleZone('分区');

  const TvSearchField(this.title);
  final String title;
  List<String> get labels => switch (this) {
    order => [for (final v in ArchiveFilterType.values) v.desc],
    duration => [for (final v in VideoDurationType.values) v.label],
    zone => [for (final v in VideoZoneType.values) v.label],
    time => [for (final v in VideoPubTimeType.values) v.label],
    userOrder => [for (final v in UserOrderType.values) v.label],
    userType => [for (final v in UserType.values) v.label],
    articleOrder => [for (final v in ArticleOrderType.values) v.label],
    articleZone => [for (final v in ArticleZoneType.values) v.label],
  };
}

/// Each page uses the snapshot with which its feed was created.
class TvSearchFilters {
  const TvSearchFilters() : _indices = const {};
  TvSearchFilters._(this._indices);

  final Map<TvSearchField, int> _indices;
  int value(TvSearchField field) => _indices[field] ?? 0;
  TvSearchFilters select(TvSearchField field, int index) =>
      TvSearchFilters._({..._indices, field: index});
  TvSearchFilters reset(List<TvSearchField> fields) => TvSearchFilters._(
    {..._indices}..removeWhere((k, _) => fields.contains(k)),
  );

  String? order(TvSearchTab tab) => switch (tab) {
    TvSearchTab.user => userOrder.order,
    TvSearchTab.article => ArticleOrderType.values[value(.articleOrder)].order,
    TvSearchTab.latest => ArchiveFilterType.pubdate.name,
    _ =>
      value(.order) == 0 ? null : ArchiveFilterType.values[value(.order)].name,
  };
  int get duration => value(.duration);
  int? get zone => VideoZoneType.values[value(.zone)].tids;
  UserOrderType get userOrder => UserOrderType.values[value(.userOrder)];
  int get userType => value(.userType);
  int get articleZone => ArticleZoneType.values[value(.articleZone)].categoryId;

  ({int start, int end})? timeRange(DateTime now) {
    final days = switch (VideoPubTimeType.values[value(.time)]) {
      VideoPubTimeType.all => 0,
      VideoPubTimeType.day => 1,
      VideoPubTimeType.week => 7,
      VideoPubTimeType.halfYear => 180,
    };
    if (days == 0) return null;
    return (
      start:
          DateTime(
            now.year,
            now.month,
            now.day - days + 1,
          ).millisecondsSinceEpoch ~/
          1000,
      end:
          DateTime(
            now.year,
            now.month,
            now.day,
            23,
            59,
            59,
          ).millisecondsSinceEpoch ~/
          1000,
    );
  }
}

class TvSearchBar extends StatelessWidget {
  const TvSearchBar({
    super.key,
    required this.fields,
    required this.filters,
    required this.focus,
    required this.onSelect,
  });
  final List<TvSearchField> fields;
  final TvSearchFilters filters;
  final int? focus;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    Widget chip(int i, String label, bool active) {
      final selected = focus == i;
      final color = selected
          ? ink
          : active
          ? accent
          : Colors.white;
      return GestureDetector(
        onTap: () => onSelect(i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          margin: const EdgeInsets.only(right: 10),
          decoration: BoxDecoration(
            color: selected
                ? accent
                : active
                ? accent.withValues(alpha: .13)
                : Colors.white.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                i < fields.length
                    ? Icons.expand_more_rounded
                    : Icons.restart_alt_rounded,
                color: color,
                size: 17,
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 11),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.tune_rounded, size: 18, color: soft),
              const SizedBox(width: 6),
              const Text('筛选', style: TextStyle(color: soft, fontSize: 14)),
              const SizedBox(width: 15),
              for (final (i, field) in fields.indexed)
                chip(i, switch (field) {
                  TvSearchField.zone || TvSearchField.time =>
                    '${field.title} · ${field.labels[filters.value(field)]}',
                  _ => field.labels[filters.value(field)],
                }, filters.value(field) != 0),
              chip(fields.length, '重置', false),
            ],
          ),
        ),
      ),
    );
  }
}

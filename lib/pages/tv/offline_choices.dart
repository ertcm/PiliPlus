import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_detail/section.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/id_utils.dart';

typedef TvDownloadItem = ({
  int cid,
  String title,
  Future<bool> Function(VideoQuality, AudioQuality) enqueue,
});

class TvDownloadGroup {
  TvDownloadGroup(this.title);
  final String title;
  final entries = <int, TvDownloadItem>{};
  List<TvDownloadItem> get items => entries.values.toList(growable: false);
}

/// Use the same sections as the episode picker. Preserve the original
/// collection position on disk even when a section is displayed in reverse.
List<TvDownloadGroup> tvUgcDownloads(
  DownloadService service,
  VideoDetailData detail,
) {
  final groups = <TvDownloadGroup>[];
  final current = IdUtils.videoId(detail.bvid, aid: detail.aid);
  bool listed = false;
  void add(TvDownloadGroup group, EpisodeItem? ep, int index) {
    final video = ep == null
        ? current
        : IdUtils.videoId(ep.bvid, aid: ep.aid ?? ep.arc?.aid);
    if (video == null) return;
    final selected = video == current;
    final parent = selected ? null : ep;
    final rawPages = selected ? detail.pages : null;
    final pages = <int, Part>{};
    // The web endpoint may send pages, a single page, or just a cid.
    // Prefer full details for the active video; never invent sibling pages.
    void include(Part? page) {
      final cid = page?.cid;
      if (page != null && cid != null && cid > 0) {
        pages.putIfAbsent(cid, () => page);
      }
    }

    for (final page in rawPages ?? const <Part>[]) {
      include(page);
    }
    for (final page in ep?.pages ?? const <Part>[]) {
      include(page);
    }
    include(ep?.page);
    if (pages.isEmpty) {
      include(
        Part(
          cid: selected ? detail.cid ?? ep?.cid : ep?.cid,
          page: 1,
          duration: selected ? detail.duration : ep?.arc?.duration,
        ),
      );
    }
    if (pages.isEmpty) return;
    if (selected) listed = true;
    final title =
        (parent?.title ??
                parent?.arc?.title ??
                (selected ? detail.title : null))
            ?.trim();
    final label = title == null || title.isEmpty ? video : title;
    final season = detail.seasonInfo(index);
    for (final (i, page) in pages.values.indexed) {
      final cid = page.cid!;
      final number = (page.page ?? 0) > 0
          ? page.page!
          : selected && detail.isPageReversed
          ? pages.length - i
          : i + 1;
      group.entries.putIfAbsent(
        cid,
        () => (
          cid: cid,
          title: pages.length > 1
              ? '$label  P$number  ${page.part ?? ''}'.trim()
              : label,
          enqueue: (q, a) => service.downloadVideo(
            page: page,
            videoDetail: selected ? detail : null,
            videoArc: parent,
            videoQuality: q,
            audioQuality: a,
            seasonInfo: season,
            fallbackPage: number,
          ),
        ),
      );
    }
  }

  var offset = 0;
  for (final section in detail.ugcSeason?.sections ?? const <SectionItem>[]) {
    final episodes = section.episodes;
    if (episodes == null || episodes.isEmpty) continue;
    final title = section.title?.trim();
    final group = TvDownloadGroup(
      title == null || title.isEmpty ? '合集 ${groups.length + 1}' : title,
    );
    for (final (i, ep) in episodes.indexed) {
      add(
        group,
        ep,
        offset + (section.isReversed ? episodes.length - 1 - i : i),
      );
    }
    offset += episodes.length;
    if (group.entries.isNotEmpty) groups.add(group);
  }
  if (!listed) {
    final group = TvDownloadGroup('当前投稿');
    add(group, null, offset);
    if (group.entries.isNotEmpty) groups.insert(0, group);
  }
  return groups;
}

List<TvDownloadGroup> tvPgcDownloads(
  DownloadService service,
  PgcInfoModel series,
) {
  if ((series.seasonId ?? 0) <= 0) return [];
  final groups = <TvDownloadGroup>[];
  var offset = 0;
  for (final section in series.episodeGroups) {
    final group = TvDownloadGroup(section.title);
    final reversed = series.reversed(section.index);
    for (final (i, ep) in section.items.indexed) {
      final cid = ep.cid;
      if (cid == null ||
          cid <= 0 ||
          (ep.epId ?? ep.id ?? 0) <= 0 ||
          IdUtils.videoId(ep.bvid, aid: ep.aid) == null) {
        continue;
      }
      final index = offset + (reversed ? section.items.length - 1 - i : i);
      final title = ep.showTitle?.trim();
      final label = title != null && title.isNotEmpty
          ? title
          : '${ep.title ?? ''} ${ep.longTitle ?? ''}'.trim();
      group.entries.putIfAbsent(
        cid,
        () => (
          cid: cid,
          title: label.isEmpty ? '第 ${index + 1} 集' : label,
          enqueue: (q, a) => service.downloadBangumi(
            index: index,
            pgcItem: series,
            episode: ep,
            quality: q,
            audioQuality: a,
          ),
        ),
      );
    }
    offset += section.items.length;
    if (group.entries.isNotEmpty) groups.add(group);
  }
  return groups;
}

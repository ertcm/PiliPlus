import 'package:PiliPlus/models_new/pgc/pgc_info_model/area.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/brief.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/cooperator.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/new_ep.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/publish.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/rating.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/season.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/section.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/stat.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/up_info.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/user_status.dart';

class PgcInfoModel {
  String? actors;
  List<Area>? areas;
  String? cover;
  List<EpisodeItem>? episodes;
  String? evaluate;
  int? mediaId;
  NewEp? newEp;
  Publish? publish;
  Rating? rating;
  int? seasonId;
  String? seasonTitle;
  List<Section>? sections;
  PgcStat? stat;
  String? subtitle;
  String? title;
  int? type;
  UpInfo? upInfo;
  UserStatus? userStatus;
  List<Cooperator>? cooperators;
  Brief? brief;
  List<Season>? seasons;

  bool get hasSeasons => seasons != null && seasons!.length > 1;

  bool get hasEpisodes => episodes?.isNotEmpty ?? false;

  bool get hasEpisodesOrSeasons => hasEpisodes || hasSeasons;

  bool get hasSections => sections?.isNotEmpty ?? false;

  /// A null index represents the main series. Keep the service's section
  /// index even when there are empty groups between two playable groups.
  Iterable<({int? index, String title, List<EpisodeItem> items})>
  get episodeGroups sync* {
    if (episodes case final items? when items.isNotEmpty) {
      yield (index: null, title: hasSections ? '正片' : '选集', items: items);
    }
    for (final (index, section) in (sections ?? const <Section>[]).indexed) {
      if (section.episodes case final items? when items.isNotEmpty) {
        final name = section.title?.trim();
        yield (
          index: index,
          title: name == null || name.isEmpty ? '其他分集 ${index + 1}' : name,
          items: items,
        );
      }
    }
  }

  final _reversed = <int?>{};
  bool reversed(int? group) => _reversed.contains(group);

  List<EpisodeItem> episodesIn(int? group) =>
      (group == null
          ? episodes
          : group < 0
          ? null
          : sections?.elementAtOrNull(group)?.episodes) ??
      const [];

  void setEpisodeOrder(int? group, {required bool reverse}) {
    final items = episodesIn(group);
    if (items.length < 2 || reversed(group) == reverse) return;
    final result = items.reversed.toList();
    if (group == null) {
      episodes = result;
    } else {
      sections![group].episodes = result;
    }
    if (reverse) {
      _reversed.add(group);
    } else {
      _reversed.remove(group);
    }
  }

  (EpisodeItem? episode, int? sectionIndex) findEpisode([int? epId]) {
    epId ??= userStatus?.progress?.lastEpId;
    (EpisodeItem?, int?)? first;
    for (final group in episodeGroups) {
      first ??= (group.items.first, group.index);
      if (epId == null) break;
      for (final e in group.items) {
        if ((e.epId ?? e.id) == epId) return (e, group.index);
      }
    }
    return first ?? const (null, null);
  }

  PgcInfoModel({
    this.actors,
    this.areas,
    this.cover,
    this.episodes,
    this.evaluate,
    this.mediaId,
    this.newEp,
    this.publish,
    this.rating,
    this.seasonId,
    this.seasonTitle,
    this.sections,
    this.stat,
    this.subtitle,
    this.title,
    this.type,
    this.upInfo,
    this.userStatus,
    this.cooperators,
    this.brief,
    this.seasons,
  });

  factory PgcInfoModel.fromJson(Map<String, dynamic> json) => PgcInfoModel(
    actors: json['actors'] as String?,
    areas: (json['areas'] as List<dynamic>?)
        ?.map((e) => Area.fromJson(e as Map<String, dynamic>))
        .toList(),
    cover: json['cover'] as String?,
    episodes: (json['episodes'] as List<dynamic>?)
        ?.map((e) => EpisodeItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    evaluate: json['evaluate'] as String?,
    mediaId: json['media_id'] as int?,
    newEp: json['new_ep'] == null
        ? null
        : NewEp.fromJson(json['new_ep'] as Map<String, dynamic>),
    publish: json['publish'] == null
        ? null
        : Publish.fromJson(json['publish'] as Map<String, dynamic>),
    rating: json['rating'] == null
        ? null
        : Rating.fromJson(json['rating'] as Map<String, dynamic>),
    seasonId: json['season_id'] as int?,
    seasonTitle: json['season_title'] as String?,
    sections: (json['section'] as List<dynamic>?)
        ?.map((e) => Section.fromJson(e as Map<String, dynamic>))
        .toList(),
    stat: json['stat'] == null
        ? null
        : PgcStat.fromJson(json['stat'] as Map<String, dynamic>),
    subtitle: json['subtitle'] as String?,
    title: json['title'] as String?,
    type: json['type'] as int?,
    upInfo: json['up_info'] == null
        ? null
        : UpInfo.fromJson(json['up_info'] as Map<String, dynamic>),
    userStatus: json['user_status'] == null
        ? null
        : UserStatus.fromJson(json['user_status'] as Map<String, dynamic>),
    cooperators: (json['cooperators'] as List?)
        ?.map((e) => Cooperator.fromJson(e))
        .toList(),
    brief: json['brief'] == null
        ? null
        : Brief.fromJson(json['brief'] as Map<String, dynamic>),
    seasons: (json['seasons'] as List<dynamic>?)
        ?.map((e) => Season.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

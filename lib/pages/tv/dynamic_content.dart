import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/utils/id_utils.dart';

/// A repost and its source have separate authors, visibility and actions.
/// Keep media in reading order, with blocked media and duplicates omitted.
class TvDynamicContent {
  TvDynamicContent(this.item);
  final DynamicItemModel item;

  static bool _blocked(DynamicItemModel post) =>
      post.modules.moduleBlocked != null ||
      post.modules.moduleDynamic?.major?.blocked != null;

  static String? postId(DynamicItemModel post) {
    final id = post.idStr?.toString();
    if (id == null || id.length > 24 || !RegExp(r'^[1-9]\d*$').hasMatch(id)) {
      return null;
    }
    return id;
  }

  DynamicItemModel? get original => _blocked(item) ? null : item.orig;
  Iterable<DynamicItemModel> get _posts sync* {
    yield item;
    if (original case final post?) yield post;
  }

  Iterable<ModuleDynamicModel> get _modules sync* {
    for (final post in _posts) {
      if (_blocked(post)) continue;
      if (post.modules.moduleDynamic case final module?) yield module;
    }
  }

  Iterable<DynamicMajorModel> get _majors =>
      _modules.map((m) => m.major).whereType<DynamicMajorModel>();

  String? get opusId =>
      !_blocked(item) && item.modules.moduleDynamic?.major?.opus != null
      ? postId(item)
      : null;

  static String _description(DynamicItemModel post) {
    final module = post.modules.moduleDynamic;
    final major = module?.major;
    final blocked = post.modules.moduleBlocked ?? major?.blocked;
    if (blocked != null) {
      final reason = [
        ?blocked.title,
        ?blocked.hintMessage,
      ].where((v) => v.trim().isNotEmpty).join('\n');
      return reason.isEmpty ? '该内容暂不可见' : reason;
    }
    final desc = module?.desc?.text;
    return <String?>[
          major?.opus?.title,
          desc != null && desc.trim().isNotEmpty
              ? desc
              : major?.opus?.summary?.text,
          major?.archive?.title,
          major?.ugcSeason?.title,
          major?.pgc?.title,
          major?.courses?.title,
          major?.liveRcmd?.title,
          major?.live?.title,
          major?.subscriptionNew?.liveRcmd?.content?.livePlayInfo?.title,
          major?.none?.tips,
        ]
        .whereType<String>()
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .join('\n\n');
  }

  late final text = [
    _description(item),
    if (original case final source?) ...[
      '转发 @${source.modules.moduleAuthor?.name ?? "原作者"}',
      _description(source),
    ],
  ].where((v) => v.isNotEmpty).join('\n\n');

  /// The author is the same throughout a space. Make each row identifiable
  /// even when the preview is hidden to fit a narrow screen.
  String get headline {
    if (!_blocked(item)) {
      final major = item.modules.moduleDynamic?.major;
      for (final value in [
        major?.archive?.title,
        major?.ugcSeason?.title,
        major?.pgc?.title,
        major?.courses?.title,
        major?.opus?.title,
      ]) {
        if (value != null && value.trim().isNotEmpty) return value.trim();
      }
    }
    if (text.isEmpty) return images.isNotEmpty ? '图片动态' : '查看动态';
    return text.split('\n').first.trim();
  }

  String get title =>
      text.isEmpty ? '查看动态' : text.replaceAll(RegExp(r'\s*\n\s*'), ' ');

  Iterable<RichTextNodeItem> get _nodes sync* {
    for (final m in _modules) {
      yield* m.desc?.richTextNodes ?? const [];
      yield* m.major?.opus?.summary?.richTextNodes ?? const [];
    }
  }

  Map<String, TvEmote> get emotes {
    final result = <String, TvEmote>{};
    for (final node in _nodes) {
      final emoji = node.emoji;
      if (emoji == null) continue;
      for (final token in [node.text, node.origText]) {
        if (token == null || token.isEmpty || !text.contains(token)) continue;
        final image = TvEmote(token, [emoji.url], large: emoji.size > 1);
        if (image.sources.isNotEmpty) result.putIfAbsent(token, () => image);
      }
    }
    return result;
  }

  Iterable<OpusPicModel> get _pictures sync* {
    for (final major in _majors) {
      yield* major.opus?.pics ?? const [];
    }
    for (final node in _nodes) {
      yield* node.pics ?? const [];
    }
  }

  late final images = {
    for (final p in _pictures) ?(tvMediaUrl(p.url) ?? tvMediaUrl(p.src)),
  }.toList();
  late final photos = {for (final p in _pictures) ?tvMediaUrl(p.liveUrl)}
      .toList();
  String? get cover {
    for (final major in _majors) {
      for (final raw in [
        major.archive?.cover,
        major.ugcSeason?.cover,
        major.pgc?.cover,
        major.courses?.cover,
        major.liveRcmd?.cover,
        major.live?.cover,
        major.subscriptionNew?.liveRcmd?.content?.livePlayInfo?.cover,
      ]) {
        if (tvMediaUrl(raw) case final url?) return url;
      }
      for (final p in major.opus?.pics ?? const <OpusPicModel>[]) {
        final url = tvMediaUrl(p.url) ?? tvMediaUrl(p.src);
        if (url != null) return url;
      }
    }
    return images.firstOrNull ?? item.modules.moduleAuthor?.face;
  }

  ({String bvid, DynamicArchiveModel item})? get video {
    for (final m in _majors) {
      for (final v in [?m.archive, ?m.ugcSeason]) {
        if (v == m.archive && ((v.epid ?? 0) > 0 || (v.seasonId ?? 0) > 0)) {
          continue;
        }
        if (IdUtils.videoId(v.bvid, aid: v.aid) case final bv?) {
          return (bvid: bv, item: v);
        }
      }
    }
    return null;
  }

  ({int? season, int? ep, bool course})? get series {
    for (final m in _majors) {
      for (final v in [?m.pgc, ?m.courses, ?m.archive]) {
        final ep = (v.epid ?? 0) > 0 ? v.epid : null;
        final season = (v.seasonId ?? 0) > 0
            ? v.seasonId
            : v == m.courses && (v.id ?? 0) > 0
            ? v.id
            : null;
        if (ep != null || season != null) {
          return (season: season, ep: ep, course: v == m.courses);
        }
      }
    }
    return null;
  }

  int? get room {
    for (final m in _majors) {
      for (final id in [
        ?m.live?.id,
        ?m.liveRcmd?.roomId,
        ?m.subscriptionNew?.liveRcmd?.content?.livePlayInfo?.roomId,
      ]) {
        if (id > 0) return id;
      }
    }
    return null;
  }
}

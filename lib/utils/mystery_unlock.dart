import 'package:PiliPlus/models/video/play/url.dart';

/// Local player options. A listed format is not evidence of a usable stream.
abstract final class MysteryUnlock {
  static const bool enabled = true;
  static const bool localVip = enabled;
  static const bool forceGuestTryLook = enabled;
  static const bool showUnavailableQualities = enabled;
  static const bool forceVipDanmaku = enabled;

  static bool useGuestPreview({
    required bool loggedIn,
    required bool prefer1080,
  }) => !loggedIn && (forceGuestTryLook || prefer1080);

  static List<int> qualityCodes(PlayUrlModel model) {
    final tracks = model.dash?.video;
    // Progressive previews and offline files cannot switch DASH tracks.
    if (tracks == null || tracks.isEmpty) return const [];
    return <int>{
      ...tracks.availableVideoQualities,
      if (showUnavailableQualities) ...[
        for (final format in model.supportFormats ?? const <FormatItem>[])
          if (format.quality case final code? when code > 0) code,
        for (final code in model.acceptQuality ?? const <int>[])
          if (code > 0) code,
      ],
    }.toList()..sort((a, b) => b.compareTo(a));
  }

  /// Only a user selection starts a request. Never merge a late response
  /// into a different episode, account, or language.
  static Future<bool> ensureQuality(
    PlayUrlModel model,
    int code, {
    required Future<List<VideoItem>?> Function() load,
    required bool Function() current,
  }) async {
    final tracks = model.dash?.video;
    if (!current() || tracks == null || tracks.isEmpty || code <= 0) {
      return false;
    }
    if (tracks.any((e) => e.id == code)) return true;
    if (!qualityCodes(model).contains(code)) return false;
    try {
      final extra = await load();
      if (!current() || !identical(tracks, model.dash?.video)) return false;
      // The initial background request may already have supplied this track.
      if (tracks.any((e) => e.id == code)) return true;
      final matching = extra
          ?.where((e) => e.id == code && e.playUrls.isNotEmpty)
          .toList();
      if (matching == null || matching.isEmpty) return false;
      tracks.merge(matching);
      return true;
    } catch (_) {
      return false;
    }
  }
}

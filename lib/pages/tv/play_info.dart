import 'dart:async';

import 'package:flutter/services.dart';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';

typedef _Key = (Object, String, int, String?, bool, bool);
typedef _Entry = ({DateTime until, Map<String, dynamic> json});

/// Keep raw UGC data in memory. Each consumer gets its own editable track list.
abstract final class TvPlayInfo {
  static final _cache = <_Key, _Entry>{};
  static final _warm = <_Key, CancelToken>{};
  static DateTime _expires(PlayUrlModel model, DateTime now) {
    var until = now.add(const Duration(minutes: 10));
    for (final url in <String>[
      for (final item in model.dash?.video ?? const <VideoItem>[])
        ...item.playUrls,
      for (final item in model.dash?.audio ?? const <AudioItem>[])
        ...item.playUrls,
      for (final item in model.durl ?? const <Durl>[]) ...item.playUrls,
    ]) {
      final deadline = int.tryParse(
        Uri.tryParse(url)?.queryParameters['deadline'] ?? '',
      );
      if (deadline == null || deadline <= 0 || deadline > 9999999999) continue;
      final expiry = DateTime.fromMillisecondsSinceEpoch(
        (deadline - 30) * 1000,
      );
      if (expiry.isBefore(until)) until = expiry;
    }
    return until;
  }

  static void clear() {
    _cache.clear();
    for (final token in _warm.values) {
      token.cancel();
    }
    _warm.clear();
  }

  static void progress(String bvid, int cid, int ms) {
    for (final e in _cache.entries) {
      if (e.key.$1 == Accounts.videoSession &&
          e.key.$2 == bvid &&
          e.key.$3 == cid) {
        e.value.json['last_play_time'] = ms;
      }
    }
  }

  static Future<void> warm(String? bvid, int? cid) async {
    if (bvid == null ||
        cid == null ||
        cid <= 0 ||
        !tvPref('tv.preload', true)) {
      return;
    }
    final preview = MysteryUnlock.useGuestPreview(
      loggedIn: Accounts.get(AccountType.video).isLogin,
      prefer1080: Pref.p1080,
    );
    final key = (
      Accounts.videoSession,
      bvid,
      cid,
      null,
      preview,
      Pref.audioNormalization != '0',
    );
    if (_warm.containsKey(key) || _warm.length >= 2) return;
    final token = _warm[key] = CancelToken();
    try {
      final result = await get(
        bvid,
        cid,
        null,
        preview,
        key.$6,
        token,
        speculative: true,
      );
      if (result.isSuccess &&
          !token.isCancelled &&
          tvPreferredEngine == tvDefaultEngine &&
          Accounts.videoSession == key.$1) {
        final dash = result.data.dash;
        final urls = <String>[
          if (tvPref('tv.warmCdn', true)) ...[
            ...?dash?.video?.firstOrNull?.playUrls.take(2),
            ...?dash?.audio?.firstOrNull?.playUrls.take(1),
          ],
        ];
        await const MethodChannel('piliplus.tv/media')
            .invokeMethod<void>('preheat', {
              'urls': urls,
              'ipv4': tvActiveNetwork.ipv4,
              if (tvMediaProxy case final proxy?) ...{
                'proxyHost': proxy.host,
                'proxyPort': proxy.port,
              },
            });
      }
    } catch (_) {
      // A speculative failure must never surface a verification dialog.
    } finally {
      if (_warm[key] == token) _warm.remove(key);
    }
  }

  static Future<LoadingState<PlayUrlModel>> get(
    String bvid,
    int cid,
    String? language,
    bool preview,
    bool balance,
    CancelToken owner, {
    bool speculative = false,
    bool refresh = false,
    int? target,
  }) async {
    final key = (Accounts.videoSession, bvid, cid, language, preview, balance);
    if (!speculative) _warm.remove(key)?.cancel();
    final now = DateTime.now();
    _cache.removeWhere((k, v) => k.$1 != key.$1 || !v.until.isAfter(now));
    final entry = _cache.remove(key);
    if (!refresh && entry != null && tvPref('tv.preload', true)) {
      _cache[key] = entry;
      return Success(PlayUrlModel.fromJson(entry.json));
    }
    final primary = CancelToken(), alternate = CancelToken();
    final result = Completer<LoadingState<PlayUrlModel>>();
    Timer? hedge;
    var startedBackup = false;
    LoadingState<PlayUrlModel>? first, second;
    Map<String, dynamic>? firstJson, secondJson;
    bool usable(LoadingState<PlayUrlModel>? value) =>
        value?.dataOrNull?.dash?.video?.isNotEmpty == true ||
        value?.dataOrNull?.durl?.isNotEmpty == true;
    void finish(LoadingState<PlayUrlModel> value, Map<String, dynamic>? raw) {
      if (result.isCompleted) return;
      hedge?.cancel();
      if (!owner.isCancelled &&
          Accounts.videoSession == key.$1 &&
          raw != null &&
          usable(value) &&
          tvPref('tv.preload', true)) {
        if (_cache.length >= 32) _cache.remove(_cache.keys.first);
        _cache[key] = (
          until: _expires(value.data, now),
          json: Map.of(raw),
        );
      }
      result.complete(value);
      primary.cancel();
      alternate.cancel();
    }

    void cancel() => finish(const Error('已取消'), null);
    if (owner.isCancelled) {
      cancel();
      return result.future;
    }
    unawaited(owner.whenCancel.then((_) => cancel()));
    Future<void> load(bool backup) async {
      if (result.isCompleted || (backup && startedBackup)) return;
      if (backup) startedBackup = true;
      LoadingState<PlayUrlModel> value;
      Map<String, dynamic>? raw;
      try {
        value = await VideoHttp.videoUrl(
          bvid: bvid,
          cid: cid,
          qn: VideoQuality.hdrVivid.code,
          language: language,
          tryLook: preview,
          videoType: .ugc,
          voiceBalance: balance,
          allowVerification: !speculative && !backup,
          normalEndpoint: backup,
          cancelToken: backup ? alternate : primary,
          capture: (v) => raw = v,
        );
      } catch (_) {
        value = const Error('播放地址加载失败');
      }
      if (result.isCompleted) return;
      if (owner.isCancelled || Accounts.videoSession != key.$1) {
        cancel();
        return;
      }
      if (backup) {
        second = value;
        secondJson = raw;
      } else {
        first = value;
        firstJson = raw;
      }
      if (usable(value) &&
          (!backup ||
              target == null ||
              value.data.dash?.video?.any((v) => v.id == target) == true)) {
        finish(value, raw);
        return;
      }
      if (!backup &&
          (speculative ||
              value is Error &&
                  (value.errMsg?.contains('验证') == true ||
                      value.code != null && value.code != 0))) {
        finish(value, null);
        return;
      }
      if (!backup && !startedBackup) unawaited(load(true));
      if (first != null && second != null) {
        if (usable(first) || !usable(second)) {
          finish(first!, firstJson);
        } else {
          finish(second!, secondJson);
        }
      }
    }

    if (!speculative) {
      hedge = Timer(
        const Duration(milliseconds: 800),
        () => unawaited(load(true)),
      );
    }
    unawaited(load(false));
    final deadline = Timer(Duration(seconds: speculative ? 4 : 7), () {
      if (usable(second)) {
        finish(second!, secondJson);
      } else {
        finish(const Error('播放地址请求超时，请重新加载'), null);
      }
    });
    return result.future.whenComplete(deadline.cancel);
  }
}

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/danmaku_block.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/danmaku/segment_cache.dart';
import 'package:PiliPlus/pages/tv/danmaku_source.dart';
import 'package:PiliPlus/pages/tv/native_danmaku.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:path/path.dart' as path;
import 'package:dio/dio.dart' show CancelToken;

class PlDanmakuController {
  PlDanmakuController(
    int cid,
    this._player,
    this._isFileSource,
  ) {
    segments = _createSegments(cid);
  }

  final bool _isFileSource;
  final PlPlayerController _player;
  final _account = Accounts.main;
  final _owner = Accounts.main.mid;
  bool get _sameOwner =>
      identical(Accounts.main, _account) && _owner == _account.mid;
  bool get _loggedIn => _sameOwner && _account.isLogin;
  late DanmakuSegments segments;
  late final Future<RuleFilter> _shield = _loadRules();
  final _rulesToken = CancelToken();
  Future<OfflineDanmaku?>? _file;
  bool _disposed = false;

  Future<RuleFilter> _loadRules() async {
    if (!PlatformUtils.isTV) return _player.filters;
    if (!_loggedIn || !tvPref('tv.followShield', true)) {
      return RuleFilter.empty();
    }
    final key = RuleFilter.cacheKey(_owner);
    final cached = GStorage.localCache.get(key);
    final fallback = cached is RuleFilter ? cached : RuleFilter.empty();
    if (_isFileSource) return fallback;
    try {
      final res =
          await DanmakuFilterHttp.danmakuFilter(cancelToken: _rulesToken)
              .timeout(
                const Duration(seconds: 4),
                onTimeout: () {
                  if (!_rulesToken.isCancelled) _rulesToken.cancel();
                  throw StateError('Danmaku rules timed out');
                },
              );
      if (_disposed ||
          !_loggedIn ||
          !res.isSuccess ||
          !tvPref('tv.followShield', true)) {
        return fallback;
      }
      final data = res.data;
      final rules = RuleFilter.fromRuleTypeEntries([
        data.rule,
        data.rule1,
        data.rule2,
      ]);
      // A storage error must not disable the fresh rules.
      GStorage.localCache.put(key, rules).ignore();
      return rules;
    } catch (_) {
      return fallback;
    }
  }

  DanmakuSegments _createSegments(int cid) {
    late final DanmakuSegments source;
    bool current() => !_disposed && identical(segments, source) && _sameOwner;
    Future<DanmakuSegment?> fetch(int index, CancelToken token) async {
      if (!current() || cid <= 0) return null;
      final shield = _shield;
      final List<DanmakuElem> items;
      if (_isFileSource) {
        if (_player.cid != cid || _player.dataSource is! FileSource) {
          return null;
        }
        final file = await (_file ??= OfflineDanmaku.read(
          path.join(
            (_player.dataSource as FileSource).dir,
            PathUtils.danmakuName,
          ),
        ));
        if (!current() || token.isCancelled || file == null) return null;
        items = await file.rows(index);
      } else {
        final response = PlatformUtils.isTV
            ? await TvDanmakuSource.load(
                cid: cid,
                aid: _player.cid == cid ? _player.currentAid : null,
                part: index + 1,
                token: token,
                current: current,
              )
            : (await DmGrpc.dmSegMobile(
                cid: cid,
                segmentIndex: index + 1,
                cancelToken: token,
              )).dataOrNull;
        if (!current() || token.isCancelled || response == null) return null;
        if (response.state == 1) _player.dmState.add(cid);
        items = response.elems;
      }
      final filters = await shield;
      if (!current() || token.isCancelled) return null;
      if (identical(_player.danmakuSegments, source)) _player.filters = filters;
      return DanmakuSegment(
        items,
        filters: filters,
        merge: _player.mergeDanmaku,
        self: _loggedIn ? _player.midHash : null,
      );
    }

    final onlineTV = PlatformUtils.isTV && !_isFileSource;
    source = DanmakuSegments(
      cid,
      fetch,
      loadTimeout: onlineTV ? const Duration(seconds: 10) : null,
      onLoad: onlineTV ? TvNativeDanmaku.reportSegment : null,
    );
    return source;
  }

  void dispose() {
    _disposed = true;
    if (!_rulesToken.isCancelled) _rulesToken.cancel();
    if (identical(_player.danmakuSegments, segments)) {
      _player.danmakuSegments = null;
    }
    segments.dispose();
    _file = null;
  }

  void reset(int cid) {
    final bound = identical(_player.danmakuSegments, segments);
    segments.dispose();
    _file = null;
    segments = _createSegments(cid);
    if (bound) _player.danmakuSegments = segments;
  }

  List<DanmakuElem>? getCurrentDanmaku(int progress) =>
      segments.at(progress, duration: _player.durationInMilliseconds);
}

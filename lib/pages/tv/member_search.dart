import 'package:PiliPlus/grpc/space.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/em.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:fixnum/fixnum.dart' show Int64;
import 'package:dio/dio.dart' show DioException, DioExceptionType;

/// The App cursor and Web page number cannot be interchanged mid-list.
class TvUploadSource {
  bool? _app;

  Future<T> load<T>({
    required int page,
    required bool preferApp,
    required Future<T> Function() app,
    required Future<T> Function() web,
  }) async {
    final owner = Accounts.mainSession;
    var useApp = page == 1 ? preferApp : _app ?? preferApp;
    Future<T> request() => useApp ? app() : web();
    T value;
    try {
      value = await request();
    } catch (e) {
      if (page != 1 ||
          owner != Accounts.mainSession ||
          e is DioException && e.type == DioExceptionType.cancel) {
        rethrow;
      }
      useApp = !useApp;
      value = await request();
    }
    if (owner != Accounts.mainSession) throw StateError('账号已切换');
    _app = useApp;
    return value;
  }
}

typedef TvMemberSearchHit = ({
  TvQueueEntry video,
  int duration,
  String? badge,
  String? author,
  int? published,
  String? description,
});

class TvMemberSearch {
  TvMemberSearch(this.mid, this.keyword, {this.fixedWeb});

  final int mid;
  final String keyword;
  static const _appPageSize = 20;
  static const _webPageSize = 30;
  final bool? fixedWeb;
  bool get web => _useWeb;
  late bool _useWeb = fixedWeb ?? false;
  int pageCount = 1;
  Future<({Set<int> aids, bool complete})>? _chargingUploads;
  final _chargingByAid = <int, bool>{};

  Future<({List<TvMemberSearchHit> entries, bool more})> load(
    int page, {
    bool includeBadges = true,
  }) async {
    if (page == 1) {
      _useWeb = fixedWeb ?? false;
      _chargingUploads = null;
      _chargingByAid.clear();
    }
    if (!_useWeb) {
      try {
        final data = (await SpaceGrpc.searchArchive(
          keyword: keyword,
          mid: Int64(mid),
          pn: page,
          ps: Int64(_appPageSize),
        )).data;
        pageCount = (data.total.toInt() + _appPageSize - 1) ~/ _appPageSize;
        final charging = includeBadges
            ? await _findCharging({
                for (final item in data.archives)
                  if (item.archive.aid > Int64.ZERO &&
                      !item.isPugv &&
                      !item.badges.contains('充电专属'))
                    item.archive.aid.toInt(),
              })
            : const <int>{};
        return (
          entries: [
            for (final item in data.archives)
              if (item.archive case final archive
                  when archive.aid > Int64.ZERO &&
                      archive.aid.toInt() < IdUtils.MAX_AID)
                (
                  video: TvQueueEntry(
                    IdUtils.av2bv(archive.aid.toInt()),
                    Em.regTitle(archive.title).map((part) => part.text).join(),
                    cover: archive.pic,
                    cid: archive.firstCid > Int64.ZERO
                        ? archive.firstCid.toInt()
                        : null,
                  ),
                  duration: archive.duration.toInt(),
                  badge:
                      item.badges.contains('充电专属') ||
                          charging.contains(archive.aid.toInt())
                      ? '充电专属'
                      : item.isPugv
                      ? '课堂'
                      : null,
                  author: archive.author.name,
                  published: archive.pubdate.toInt(),
                  description: archive.desc,
                ),
          ],
          more: page * _appPageSize < data.total.toInt(),
        );
      } catch (_) {
        // Page numbers from the two sources refer to different results.
        if (page != 1 || fixedWeb != null) rethrow;
        _useWeb = true;
      }
    }

    final data = (await MemberHttp.searchArchive(
      mid: mid,
      pn: page,
      ps: _webPageSize,
      keyword: keyword,
    )).data;
    pageCount = ((data.page?.count ?? 0) + _webPageSize - 1) ~/ _webPageSize;
    return (
      entries: [
        if (data.list?.vlist case final videos?)
          for (final video in videos)
            if (IdUtils.videoId(video.bvid) case final bvid?)
              (
                video: TvQueueEntry(
                  bvid,
                  Em.regTitle(video.title).map((part) => part.text).join(),
                  cover: video.cover,
                  cid: (video.cid ?? 0) > 0 ? video.cid : null,
                ),
                duration: video.duration,
                badge: video.badge,
                author: video.owner.name,
                published: video.pubdate,
                description: video.desc,
              ),
      ],
      more: page * _webPageSize < (data.page?.count ?? 0),
    );
  }

  Future<Set<int>> _findCharging(Set<int> aids) async {
    if (aids.isEmpty) return const <int>{};
    final uploads = await (_chargingUploads ??= _loadRecentChargingUploads());
    if (!uploads.complete) {
      final unchecked = [
        for (final aid in aids)
          if (!uploads.aids.contains(aid) && !_chargingByAid.containsKey(aid))
            aid,
      ];
      final account = TvPrivacy.current.anonymousSearch
          ? AnonymousAccount()
          : Accounts.get(.recommend);
      // Avoid scanning every page of an author's uploads for older matches.
      const concurrentLookups = 4;
      for (
        var offset = 0;
        offset < unchecked.length;
        offset += concurrentLookups
      ) {
        await Future.wait([
          for (final aid in unchecked.skip(offset).take(concurrentLookups))
            _readChargingStatus(aid, account),
        ]);
      }
    }
    return {
      for (final aid in aids)
        if (uploads.aids.contains(aid) || _chargingByAid[aid] == true) aid,
    };
  }

  Future<({Set<int> aids, bool complete})> _loadRecentChargingUploads() async {
    try {
      final data = (await MemberHttp.spaceArchive(
        type: .charging,
        mid: mid,
        pn: 0,
      )).data;
      final aids = <int>{
        if (data.item case final items?)
          for (final item in items)
            if (int.tryParse(item.param ?? '') case final aid? when aid > 0)
              aid
            else if (IdUtils.videoId(item.bvid) case final bvid?)
              IdUtils.bv2av(bvid),
      };
      return (
        aids: aids,
        complete:
            data.count == aids.length ||
            (aids.isNotEmpty && (data.hasNext == false || data.next == 0)),
      );
    } catch (_) {
      return (aids: const <int>{}, complete: false);
    }
  }

  Future<void> _readChargingStatus(int aid, Account account) async {
    try {
      final info = (await VideoHttp.videoIntro(
        bvid: IdUtils.av2bv(aid),
        account: account,
      )).dataOrNull;
      if (info?.isUpowerExclusive case final exclusive?) {
        _chargingByAid[aid] = exclusive;
      }
    } catch (_) {
      // Search results remain usable when video details are unavailable.
    }
  }
}

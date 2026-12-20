import 'dart:async';
import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:io'
    show
        Directory,
        File,
        FileMode,
        FileSystemException,
        FileSystemEntity,
        FileSystemEntityType;

import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/download.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart' show PlayUrlModel;
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/download/bili_download_media_file_info.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/services/download/download_manager.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, debugPrint, VoidCallback, compute;
import 'package:dio/dio.dart' show CancelToken;
import 'package:get/get.dart';
import 'package:path/path.dart' as path;
import 'package:synchronized/synchronized.dart';

enum OfflineUpdateResult { updated, partial, empty, failed }

// ref https://github.com/10miaomiao/bilimiao2/blob/master/bilimiao-download/src/main/java/cn/a10miaomiao/bilimiao/download/DownloadService.kt

class DownloadService extends GetxService {
  static const _entryFile = 'entry.json';
  static const _indexFile = 'index.json';
  static const _maxDanmakuConcurrency = 4;

  final _downloadLock = Lock();
  final _metadataLock = Lock();
  final _creating = <int>{};
  int _generation = 0;
  CancelToken? _preparing;

  int _invalidateTransfer() {
    final previous = _preparing;
    _preparing = null;
    final session = ++_generation;
    previous?.cancel();
    return session;
  }

  bool _starting = false;
  bool get hasActiveTransfer =>
      _starting || curDownload.value?.status.isDownloading == true;
  String? scanError;

  final flagNotifier = SetNotifier();
  final waitDownloadQueue = RxList<BiliDownloadEntryInfo>();
  final downloadList = <BiliDownloadEntryInfo>[];

  int? _curCid;
  int? get curCid => _curCid;
  final curDownload = Rxn<BiliDownloadEntryInfo>();
  void _updateCurStatus(DownloadStatus status) {
    if (curDownload.value != null) {
      curDownload
        ..value!.status = status
        ..refresh();
    }
  }

  DownloadManager? _downloadManager;
  DownloadManager? _audioDownloadManager;

  late Future<void> waitForInitialization;

  var cachePlayInfo = Pref.cachePlayInfo;
  void toggleCachePlayInfo() {
    cachePlayInfo = !cachePlayInfo;
    GStorage.setting.put(SettingBoxKey.cachePlayInfo, cachePlayInfo);
  }

  @override
  void onInit() {
    super.onInit();
    initDownloadList();
  }

  void initDownloadList() {
    waitForInitialization = _readDownloadList();
  }

  Future<void> _readDownloadList() async {
    if (curDownload.value?.status.isDownloading == true || _starting) return;
    final session = ++_generation;
    final entries = <BiliDownloadEntryInfo>[];
    scanError = null;
    try {
      final downloadDir = Directory(await _getDownloadPath());
      await for (final dir in downloadDir.list(followLinks: false)) {
        if (session != _generation) return;
        if (dir is Directory) {
          try {
            entries.addAll(await _readDownloadDirectory(dir));
          } on FileSystemException {
            scanError = '部分目录无法访问';
          }
        }
      }
    } on FileSystemException {
      scanError = '缓存目录无法访问，请检查存储设备';
    }
    if (session != _generation) return;
    curDownload.value = null;
    _curCid = null;
    downloadList
      ..clear()
      ..addAll(entries.where((e) => e.isCompleted))
      ..sort((a, b) => b.timeUpdateStamp.compareTo(a.timeUpdateStamp));
    waitDownloadQueue.assignAll(
      entries.where((e) => !e.isCompleted).toList()
        ..sort((a, b) => a.timeCreateStamp.compareTo(b.timeCreateStamp)),
    );
    flagNotifier.refresh();
  }

  static List<String> _mediaNames(BiliDownloadEntryInfo entry) =>
      entry.mediaType == 1
      ? [
          PathUtils.videoNameType1,
          for (var i = 1; i < entry.progressiveDurations.length; i++) '$i.mp4',
        ]
      : [
          PathUtils.videoNameType2,
          if (entry.hasDashAudio) PathUtils.audioNameType2,
        ];

  static bool _hasMedia(BiliDownloadEntryInfo entry) {
    final directory = path.join(entry.entryDirPath, entry.typeTag);
    final names = _mediaNames(entry);
    final sizes = entry.mediaBytes;
    if (sizes.isNotEmpty && names.length != sizes.length) return false;
    var total = 0;
    for (final (i, name) in names.indexed) {
      final file = File(path.join(directory, name));
      final length = file.existsSync() ? file.lengthSync() : 0;
      if (length <= 0 || sizes.isNotEmpty && sizes[i] != length) return false;
      total += length;
    }
    // Older DASH entries counted video only. Preserve their playability and
    // include the separate audio track in storage accounting after a rescan.
    if (entry.mediaType == 1 &&
        entry.totalBytes > 0 &&
        total < entry.totalBytes) {
      return false;
    }
    entry
      ..totalBytes = total
      ..downloadedBytes = total
      ..status = DownloadStatus.completed;
    return true;
  }

  /// Only account for known cache entries. The selected storage directory may
  /// also contain unrelated files, and partial downloads may be larger than
  /// their last saved counter.
  Future<int> bytesOnDisk() async {
    var total = 0;
    final roots = <String>{
      for (final entry in downloadList.followedBy(waitDownloadQueue))
        entry.entryDirPath,
    };
    for (final root in roots) {
      try {
        await for (final file in Directory(
          root,
        ).list(recursive: true, followLinks: false)) {
          if (file is File) {
            final length = file.statSync().size;
            if (length > 0) total += length;
          }
        }
      } on FileSystemException {
        // A task may have disappeared while the size was being measured.
      }
    }
    return total;
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<List<BiliDownloadEntryInfo>> _readDownloadDirectory(
    Directory pageDir,
  ) async {
    final result = <BiliDownloadEntryInfo>[];

    if (!pageDir.existsSync()) {
      return result;
    }

    await for (final entryDir in pageDir.list(followLinks: false)) {
      if (entryDir is Directory) {
        final entryDirPath = entryDir.path;
        final entryFile = File(path.join(entryDirPath, _entryFile));
        if (entryFile.existsSync()) {
          try {
            final entryJson = await entryFile.readAsString();
            final entry =
                BiliDownloadEntryInfo.fromJson(
                    jsonDecode(entryJson),
                    entryDirPath,
                  )
                  ..pageDirPath = pageDir.path
                  ..entryDirPath = entryDirPath;
            final tag = entry.typeTag;
            if (entry.cid <= 0 ||
                entry.mediaType != 1 && entry.mediaType != 2 ||
                entry.pageData == null &&
                    (entry.ep == null || entry.source == null) ||
                tag == null ||
                tag.isEmpty ||
                tag == '.' ||
                tag == '..' ||
                path.basename(tag) != tag) {
              throw const FormatException('缓存信息不完整');
            }
            if (FileSystemEntity.isLinkSync(path.join(entryDirPath, tag))) {
              throw const FormatException('缓存目录无效');
            }
            if (entry.isCompleted && !_hasMedia(entry)) {
              entry
                ..isCompleted = false
                ..status = DownloadStatus.failDownload;
            }
            final coverPath = path.join(entryDirPath, PathUtils.coverName);
            if (FileSystemEntity.typeSync(coverPath, followLinks: false) ==
                FileSystemEntityType.file) {
              entry.localCover = coverPath;
            }
            result.add(entry);
          } catch (_) {
            scanError = '部分缓存信息损坏，已跳过';
          }
        }
      }
    }

    return result;
  }

  Future<bool> downloadVideo({
    required Part page,
    VideoDetailData? videoDetail,
    ugc.EpisodeItem? videoArc,
    required VideoQuality videoQuality,
    AudioQuality? audioQuality,
    SeasonInfo? seasonInfo,
    int fallbackPage = 1,
  }) {
    final cid = page.cid;
    final bvid = IdUtils.videoId(
      videoDetail?.bvid ?? videoArc?.bvid,
      aid: videoDetail?.aid ?? videoArc?.aid ?? videoArc?.arc?.aid,
    );
    if (cid == null || cid <= 0 || bvid == null) {
      throw const FormatException('分集信息不完整');
    }
    final aid = IdUtils.bv2av(bvid);
    final name =
        videoDetail?.title ??
        videoArc?.title ??
        videoArc?.arc?.title ??
        page.part;
    final title = name?.trim().isNotEmpty == true ? name!.trim() : bvid;
    final pageData = PageInfo(
      cid: cid,
      page: (page.page ?? 0) > 0 ? page.page! : fallbackPage,
      from: page.from,
      part: page.part,
      vid: page.vid,
      hasAlias: false,
      tid: 0,
      width: 0,
      height: 0,
      rotate: 0,
      downloadTitle: '视频已缓存完成',
      downloadSubtitle: title,
    );
    final currentTime = DateTime.now().millisecondsSinceEpoch;
    final entry = BiliDownloadEntryInfo(
      mediaType: 2,
      hasDashAudio: false,
      isCompleted: false,
      totalBytes: 0,
      downloadedBytes: 0,
      title: title,
      typeTag: videoQuality.code.toString(),
      cover: (videoDetail?.pic ?? videoArc?.cover ?? page.firstFrame ?? '')
          .http2https,
      preferedVideoQuality: videoQuality.code,
      preferedAudioQuality: audioQuality?.code,
      qualityPithyDescription: videoQuality.desc,
      guessedTotalBytes: 0,
      totalTimeMilli: (page.duration ?? 0) * 1000,
      danmakuCount:
          videoDetail?.stat?.danmaku ?? videoArc?.arc?.stat?.danmaku ?? 0,
      timeUpdateStamp: currentTime,
      timeCreateStamp: currentTime,
      canPlayInAdvance: true,
      interruptTransformTempFile: false,
      avid: aid,
      spid: 0,
      seasonId: null,
      ep: null,
      source: null,
      bvid: bvid,
      ownerId: videoDetail?.owner?.mid ?? videoArc?.arc?.author?.mid,
      ownerName: videoDetail?.owner?.name ?? videoArc?.arc?.author?.name,
      published: videoDetail?.pubdate ?? videoArc?.arc?.pubdate,
      pageData: pageData,
      seasonInfo: seasonInfo,
    );
    return _createDownload(entry);
  }

  Future<bool> downloadBangumi({
    required int index,
    required PgcInfoModel pgcItem,
    required pgc.EpisodeItem episode,
    required VideoQuality quality,
    AudioQuality? audioQuality,
  }) {
    final cid = episode.cid;
    final bvid = IdUtils.videoId(episode.bvid, aid: episode.aid);
    final epId = episode.epId ?? episode.id;
    if (cid == null ||
        cid <= 0 ||
        bvid == null ||
        epId == null ||
        epId <= 0 ||
        (pgcItem.seasonId ?? 0) <= 0) {
      throw const FormatException('剧集信息不完整');
    }
    final cover = episode.cover ?? pgcItem.cover ?? '';
    final currentTime = DateTime.now().millisecondsSinceEpoch;
    final source = SourceInfo(
      avId: IdUtils.bv2av(bvid),
      cid: cid,
    );
    final ep = EpInfo(
      avId: source.avId,
      page: index,
      danmaku: source.cid,
      cover: cover,
      episodeId: epId,
      index: episode.title ?? episode.episodeLabel,
      indexTitle: episode.longTitle ?? '',
      showTitle: episode.showTitle,
      from: episode.from ?? 'bangumi',
      seasonType: pgcItem.type ?? (episode.from == 'pugv' ? -1 : 0),
      width: 0,
      height: 0,
      rotate: 0,
      link: episode.link ?? '',
      bvid: bvid,
      sortIndex: index,
    );
    final entry = BiliDownloadEntryInfo(
      mediaType: 2,
      hasDashAudio: false,
      isCompleted: false,
      totalBytes: 0,
      downloadedBytes: 0,
      title: pgcItem.seasonTitle ?? pgcItem.title ?? '',
      typeTag: quality.code.toString(),
      cover: cover,
      preferedVideoQuality: quality.code,
      preferedAudioQuality: audioQuality?.code,
      qualityPithyDescription: quality.desc,
      guessedTotalBytes: 0,
      totalTimeMilli:
          (episode.duration ?? 0) *
          (episode.from == 'pugv' ? 1000 : 1), // pgc millisec,, pugv sec
      danmakuCount: pgcItem.stat?.danmaku ?? 0,
      timeUpdateStamp: currentTime,
      timeCreateStamp: currentTime,
      canPlayInAdvance: true,
      interruptTransformTempFile: false,
      spid: 0,
      seasonId: pgcItem.seasonId!.toString(),
      bvid: bvid,
      avid: source.avId,
      ep: ep,
      source: source,
      ownerId: pgcItem.upInfo?.mid,
      ownerName: pgcItem.upInfo?.uname,
      published: episode.pubTime,
      pageData: null,
    );
    return _createDownload(entry);
  }

  Future<bool> _createDownload(BiliDownloadEntryInfo entry) async {
    await waitForInitialization;
    if (downloadList.contains(entry) ||
        waitDownloadQueue.contains(entry) ||
        !_creating.add(entry.cid)) {
      return false;
    }
    try {
      final entryDir = await _getDownloadEntryDir(entry);
      entry
        ..pageDirPath = entryDir.parent.path
        ..entryDirPath = entryDir.path
        ..status = DownloadStatus.wait;
      await _updateBiliDownloadEntryJson(entry);
      waitDownloadQueue.add(entry);
      if (!_starting && curDownload.value?.status.isDownloading != true) {
        queueDownload(entry);
      }
      return true;
    } finally {
      _creating.remove(entry.cid);
    }
  }

  Future<Directory> _getDownloadEntryDir(BiliDownloadEntryInfo entry) async {
    late final String dirName;
    late final String pageDirName;
    if (entry.ep case final ep?) {
      dirName = 's_${entry.seasonId}';
      pageDirName = ep.episodeId.toString();
    } else if (entry.pageData case final page?) {
      dirName = entry.avid.toString();
      pageDirName = 'c_${page.cid}';
    }
    final pageDir = Directory(
      path.join(await _getDownloadPath(), dirName, pageDirName),
    );
    if (!pageDir.existsSync()) {
      await pageDir.create(recursive: true);
    }
    return pageDir;
  }

  static Future<String> _getDownloadPath() async {
    final dir = Directory(downloadPath);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  // Equality is CID-based, but a rescan can replace an entry with another
  // directory or format while an action menu is still open.
  bool ownsEntry(BiliDownloadEntryInfo entry) => downloadList
      .followedBy(waitDownloadQueue)
      .any((e) => identical(e, entry));

  Future<void> queueDownload(BiliDownloadEntryInfo entry) async {
    if (entry.isCompleted ||
        !waitDownloadQueue.any((e) => identical(e, entry))) {
      return;
    }
    final session = _invalidateTransfer();
    _starting = true;
    try {
      await _downloadLock.synchronized(() async {
        if (_generation != session) return;
        await _stopTransfers(isDelete: false);
        if (_generation != session ||
            !waitDownloadQueue.any((e) => identical(e, entry))) {
          return;
        }
        final previous = curDownload.value;
        if (previous != null && previous.status.isDownloading) {
          previous.status = .pause;
          await _updateBiliDownloadEntryJson(previous);
        }
        if (_generation != session) return;
        _curCid = entry.cid;
        entry.status = .getPlayUrl;
        curDownload.value = entry;
        waitDownloadQueue.refresh();
        final token = _preparing = CancelToken();
        try {
          await _startDownload(entry, session, token);
        } finally {
          if (identical(_preparing, token)) _preparing = null;
        }
      });
    } catch (_) {
      if (session == _generation) {
        entry.status = .failDownload;
        waitDownloadQueue.refresh();
      }
    } finally {
      if (session == _generation) {
        _starting = false;
        if (!entry.status.isDownloading && entry.status != .pause) {
          nextDownload();
        }
      }
    }
  }

  Future<void> _stopTransfers({required bool isDelete}) async {
    final video = _downloadManager, audio = _audioDownloadManager;
    _downloadManager = null;
    _audioDownloadManager = null;
    await Future.wait([
      ?video?.cancel(isDelete: isDelete),
      ?audio?.cancel(isDelete: isDelete),
    ]);
  }

  static int _danmakuWriteId = 0;

  Future<bool> downloadDanmaku({
    required BiliDownloadEntryInfo entry,
    bool isUpdate = false,
    bool Function()? cancelled,
    CancelToken? cancelToken,
  }) async {
    bool active() =>
        cancelToken?.isCancelled != true &&
        cancelled?.call() != true &&
        ownsEntry(entry);
    final cid = entry.pageData?.cid ?? entry.source?.cid;
    if (cid == null || cid <= 0 || !active()) return false;
    final target = File(path.join(entry.entryDirPath, PathUtils.danmakuName));
    File? temporary;
    try {
      if (!isUpdate &&
          FileSystemEntity.typeSync(target.path, followLinks: false) ==
              FileSystemEntityType.file &&
          target.lengthSync() > 0) {
        return true;
      }
      final count = (entry.totalTimeMilli / DmUtils.segLength).ceil();
      if (count <= 0) return false;
      if (!isUpdate) _updateCurStatus(DownloadStatus.getDanmaku);
      // Never hold an entire movie's decoded protobuf graph on the UI
      // isolate. Write ordered batches and publish only a complete file.
      final file = File(
        '${target.path}.${DateTime.now().microsecondsSinceEpoch}-${++_danmakuWriteId}.tmp',
      );
      await file.create(exclusive: true);
      temporary = file;
      final output = await file.open(mode: FileMode.writeOnly);
      try {
        for (int start = 1; start <= count;) {
          if (!active()) return false;
          // A missing first segment should not fan out further requests.
          final end = start == 1
              ? 1
              : (start + _maxDanmakuConcurrency - 1).clamp(start, count);
          final replies = await Future.wait([
            for (int i = start; i <= end; i++)
              DmGrpc.offlineSegment(
                cid: cid,
                segmentIndex: i,
                cancelToken: cancelToken,
              ),
          ]);
          for (final response in replies) {
            if (!active()) return false;
            final bytes = response.data;
            if (bytes.isNotEmpty) await output.writeFrom(bytes);
          }
          start = end + 1;
        }
        await output.flush();
      } finally {
        await output.close();
      }
      return await _metadataLock.synchronized(() async {
        if (!active()) return false;
        await file.rename(target.path);
        temporary = null;
        return true;
      });
    } catch (e) {
      if (kDebugMode && active()) {
        debugPrint('Offline danmaku: ${e.runtimeType}');
      }
      return false;
    } finally {
      if (temporary case final file?) {
        try {
          await file.delete();
        } on FileSystemException {
          // Removal of the parent cache folder may have won the race.
        }
      }
    }
  }

  Future<bool> _downloadCover({
    required BiliDownloadEntryInfo entry,
    required CancelToken cancelToken,
  }) async {
    try {
      final filePath = path.join(entry.entryDirPath, PathUtils.coverName);
      final kind = FileSystemEntity.typeSync(filePath, followLinks: false);
      if (kind == FileSystemEntityType.file &&
          await File(filePath).length() > 0) {
        entry.localCover = filePath;
        return true;
      }
      if (kind == FileSystemEntityType.link) return false;
      if (entry.cover.trim().isEmpty) return false;
      final file = (await CacheManager.manager.getFileFromCache(
        entry.cover,
      ))?.file;
      final tmp = '$filePath.tmp';
      if (cancelToken.isCancelled || FileSystemEntity.isLinkSync(tmp)) {
        return false;
      }
      if (file != null && file.existsSync()) {
        await file.copy(tmp);
      } else {
        await Request.dio.download(entry.cover, tmp, cancelToken: cancelToken);
      }
      if (await File(tmp).length() == 0) return false;
      await File(tmp).rename(filePath);
      entry.localCover = filePath;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateSegments(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async =>
      await refreshSegments(entry, cancelToken: cancelToken) ==
      OfflineUpdateResult.updated;

  Future<OfflineUpdateResult> refreshSegments(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async {
    if (entry.pageData != null) {
      return await updateUgcSegments(entry, cancelToken: cancelToken)
          ? .updated
          : .failed;
    }
    return _refreshMediaInfo(
      entry,
      includeVolume: false,
      includeSegments: true,
      cancelToken: cancelToken,
    );
  }

  Future<bool> updateUgcSegments(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true || !ownsEntry(entry)) return false;
    final res = await SponsorBlock.getSkipSegments(
      bvid: entry.bvid,
      cid: entry.pageData!.cid,
      cancelToken: cancelToken,
    );
    if (!ownsEntry(entry) || cancelToken?.isCancelled == true) return false;
    if (res case Success(:final response)) {
      entry.segments = response;
      await _updateBiliDownloadEntryJson(entry, existingOnly: true);
      return ownsEntry(entry) && cancelToken?.isCancelled != true;
    }
    return false;
  }

  Future<bool> updatePgcSegmentsAndVolume(
    BiliDownloadEntryInfo entry, {
    bool includeVolume = true,
    bool includeSegments = true,
    CancelToken? cancelToken,
  }) async =>
      entry.ep != null &&
      await _refreshMediaInfo(
            entry,
            includeVolume: includeVolume,
            includeSegments: includeSegments,
            cancelToken: cancelToken,
          ) ==
          OfflineUpdateResult.updated;

  Future<OfflineUpdateResult> _refreshMediaInfo(
    BiliDownloadEntryInfo entry, {
    required bool includeVolume,
    required bool includeSegments,
    CancelToken? cancelToken,
  }) async {
    bool active() => cancelToken?.isCancelled != true && ownsEntry(entry);
    if (!active()) return .failed;
    final ep = entry.ep;
    if (ep == null && (entry.pageData == null || includeSegments)) {
      return .failed;
    }
    final res = await VideoHttp.videoUrl(
      avid: entry.avid,
      bvid: entry.bvid,
      cid: entry.cid,
      seasonId: ep == null ? null : entry.seasonId,
      epid: ep?.episodeId,
      qn: entry.preferedVideoQuality,
      tryLook: false,
      videoType: ep == null
          ? .ugc
          : ep.from == 'pugv'
          ? .pugv
          : .pgc,
      voiceBalance: true,
      allowVerification: false,
      cancelToken: cancelToken,
    );
    if (!active() || res is! Success<PlayUrlModel>) return .failed;
    final data = res.response;
    final clips = includeSegments && !data.damagedClips
        ? data.clipInfoList
        : null;
    final level = includeVolume ? data.volume : null;
    final bad =
        (includeSegments && data.damagedClips) ||
        (includeVolume && data.damagedVolume);
    if (clips == null && level == null) return bad ? .failed : .empty;
    if (clips != null) entry.segments = clips;
    if (level != null) entry.volume = level;
    await _updateBiliDownloadEntryJson(entry, existingOnly: true);
    if (!active()) return .failed;
    return bad ? .partial : .updated;
  }

  Future<bool> updatePlayInfo(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async {
    return await refreshPlayInfo(entry, cancelToken: cancelToken) ==
        OfflineUpdateResult.updated;
  }

  Future<OfflineUpdateResult> refreshPlayInfo(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async {
    bool active() => cancelToken?.isCancelled != true && ownsEntry(entry);
    try {
      if (!active()) return .failed;
      final cid = entry.cid;
      final res = await VideoHttp.playInfo(
        bvid: entry.bvid,
        cid: cid,
        seasonId: entry.seasonId,
        epId: entry.ep?.episodeId,
        cancelToken: cancelToken,
      );
      if (res case Success(:final response)) {
        if (!active()) return .failed;
        final viewPoints = response.viewPoints
            ?.where((v) => v.type == 2 && v.to != null && v.to! > 0)
            .toList();
        final hasChapters = viewPoints != null && viewPoints.isNotEmpty;
        final subtitles =
            response.subtitle?.subtitles ??
            (!Accounts.main.isLogin
                ? DmGrpc.dmViewToSubtitle(
                    (await DmGrpc.dmView(
                      entry.avid,
                      cid,
                      cancelToken: cancelToken,
                    )).dataOrNull,
                  )
                : null);
        if (!active()) return .failed;

        var subtitlesOk = response.subtitle?.incomplete != true;
        final saved = <LocalSubtitle>[];
        final old =
            entry.subtitles?.whereType<LocalSubtitle>().toList() ??
            const <LocalSubtitle>[];
        final reserved = <int>{};
        for (final t in [...old, ...?subtitles]) {
          if (t.id != null) reserved.add(t.id!);
        }
        int nextId = -1;
        final used = <int>{};
        for (final track in subtitles ?? const <Subtitle>[]) {
          if (!active()) return .failed;
          // A missing or repeated server ID must not cause two language
          // tracks to share a file. Keep an ID stable across refreshes.
          if (track.id == null ||
              track.id! <= 0 ||
              used.contains(track.id) ||
              old.any(
                (t) =>
                    t.id == track.id &&
                    (t.lan != track.lan || t.isAi != track.isAi),
              )) {
            final previous = old
                .where(
                  (t) =>
                      t.id != null &&
                      t.id! < 0 &&
                      t.lan == track.lan &&
                      t.isAi == track.isAi &&
                      !used.contains(t.id),
                )
                .firstOrNull;
            while (reserved.contains(nextId)) {
              nextId--;
            }
            track.id = previous?.id ?? nextId--;
          }
          used.add(track.id!);
          if (await _downloadSubtitle(entry, track, cancelToken)) {
            saved.add(track.toLocal(entry.entryDirPath));
          } else {
            subtitlesOk = false;
          }
        }
        if (!active()) return .failed;
        if (saved.isNotEmpty) {
          // If a CDN failed for one language keep its last playable copy.
          if (!subtitlesOk) {
            saved.addAll(
              old
                  .where(
                    (t) => !saved.any(
                      (s) => s.id == t.id || s.lan == t.lan && s.isAi == t.isAi,
                    ),
                  )
                  .toList(),
            );
          }
          entry.subtitles = saved..sort();
        }
        if (hasChapters) entry.viewPoints = viewPoints;
        if (hasChapters || saved.isNotEmpty) {
          await _updateBiliDownloadEntryJson(entry, existingOnly: true);
        }
        if (!active()) return .failed;
        if (!hasChapters && saved.isEmpty) {
          return subtitlesOk ? .empty : .failed;
        }
        return subtitlesOk ? .updated : .partial;
      }
      return .failed;
    } catch (e, s) {
      if (kDebugMode) debugPrint('Subtitle metadata: ${e.runtimeType}\n$s');
      return .failed;
    }
  }

  Future<bool> _downloadSubtitle(
    BiliDownloadEntryInfo entry,
    Subtitle sub,
    CancelToken? cancelToken,
  ) async {
    try {
      final url = sub.subtitleUrl;
      if (url == null || url.isEmpty) return false;
      final bytes = await SubtitleUtils.getSubtitle(
        url,
        cancelToken: cancelToken,
      );
      if (bytes == null ||
          bytes.isEmpty ||
          cancelToken?.isCancelled == true ||
          !ownsEntry(entry)) {
        return false;
      }
      final valid = bytes.length > 32768
          ? await compute(SubtitleUtils.hasCues, bytes)
          : SubtitleUtils.hasCues(bytes);
      if (!valid) return false;
      return await _metadataLock.synchronized(() async {
        if (cancelToken?.isCancelled == true || !ownsEntry(entry)) return false;
        final file = File(sub.toPath(entry.entryDirPath));
        if (FileSystemEntity.isLinkSync(file.parent.path)) return false;
        if (!file.parent.existsSync()) await file.parent.create();
        final temporary = File('${file.path}.tmp');
        if (FileSystemEntity.isLinkSync(temporary.path)) return false;
        await temporary.writeAsBytes(bytes, flush: true);
        if (cancelToken?.isCancelled == true || !ownsEntry(entry)) {
          await temporary.delete();
          return false;
        }
        await temporary.rename(file.path);
        return true;
      });
    } catch (e, s) {
      if (kDebugMode) debugPrint('Subtitle file: ${e.runtimeType}\n$s');
      return false;
    }
  }

  Future<OfflineUpdateResult> refreshVolume(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) => _refreshMediaInfo(
    entry,
    includeVolume: true,
    includeSegments: false,
    cancelToken: cancelToken,
  );

  Future<bool> updateVolume(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async =>
      await refreshVolume(entry, cancelToken: cancelToken) ==
      OfflineUpdateResult.updated;

  Future<bool> updateUgcVolume(
    BiliDownloadEntryInfo entry, {
    CancelToken? cancelToken,
  }) async =>
      entry.pageData != null &&
      await updateVolume(entry, cancelToken: cancelToken);

  Future<bool> updateSeasonInfo(
    BiliDownloadEntryInfo entry, {
    bool refresh = false,
    CancelToken? cancelToken,
  }) {
    if (entry.pageData != null) {
      return updateUgcSeasonInfo(
        entry,
        refresh: refresh,
        cancelToken: cancelToken,
      );
    } else {
      return Future.syncValue(true);
    }
  }

  void refreshIfUpdated(bool isSuccess) {
    if (isSuccess) flagNotifier.refresh();
  }

  Future<bool> updateUgcSeasonInfo(
    BiliDownloadEntryInfo entry, {
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    assert(entry.ep == null);
    try {
      final bvid = entry.bvid;
      if (cancelToken?.isCancelled == true || !ownsEntry(entry)) return false;
      final res = await VideoHttp.videoIntro(
        bvid: bvid,
        cancelToken: cancelToken,
      );
      if (res case Success(:final response)) {
        if (cancelToken?.isCancelled == true || !ownsEntry(entry)) return false;
        final id = IdUtils.videoId(response.bvid, aid: response.aid);
        if (id == null || IdUtils.bv2av(id) != entry.avid) return false;
        SeasonInfo? season;
        if (response.hasSeason) {
          int index = 0;
          for (final section in response.ugcSeason!.sections ?? []) {
            for (final episode in section.episodes ?? []) {
              if (IdUtils.videoId(
                    episode.bvid,
                    aid: episode.aid ?? episode.arc?.aid,
                  ) ==
                  id) {
                season = response.seasonInfo(index);
                break;
              }
              index++;
            }
            if (season != null) break;
          }
        }
        final publication = response.pubdate;
        // A restricted or incomplete response is not evidence of removal.
        // Only a full matching page can clear a previously linked collection.
        final detached =
            !response.hasSeason &&
            (response.seasonId ?? 0) <= 0 &&
            (response.pages?.any((p) => p.cid == entry.cid) ?? false);
        final changed =
            season != null ||
            detached && entry.seasonInfo != null ||
            publication != null &&
                publication > 0 &&
                publication != entry.published;
        if (changed) {
          if (publication != null && publication > 0) {
            entry.published = publication;
          }
          if (season != null || detached) entry.seasonInfo = season;
          await _updateBiliDownloadEntryJson(entry, existingOnly: true);
          if (refresh && ownsEntry(entry)) flagNotifier.refresh();
        }
        return ownsEntry(entry) && (detached || season != null);
      }
    } catch (_) {
      if (kDebugMode) rethrow;
    }
    return false;
  }

  Future<BiliDownloadMediaInfo> resolveMedia(BiliDownloadEntryInfo entry) =>
      DownloadHttp.getVideoUrl(
        entry: entry,
        ep: entry.ep,
        source: entry.source,
        pageData: entry.pageData,
        cancelToken: _preparing,
      );

  /// Match the representation before appending to a partial file. CDN hosts
  /// and access tokens can change on every retry, codecs and track IDs cannot.
  static Map<String, String> _identities(BiliDownloadMediaInfo media) {
    String name(String url) => Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
    String dash(Type2File f) => '${f.id}:${f.codecid}:${name(f.baseUrl)}';
    return switch (media) {
      Type1() => {
        for (final (i, f) in media.segmentList.indexed)
          '$i.mp4': '${f.bytes}:${f.duration}:${name(f.url)}',
      },
      Type2() => {
        PathUtils.videoNameType2: dash(media.video.first),
        if (media.audio?.firstOrNull case final audio?)
          PathUtils.audioNameType2: dash(audio),
      },
      _ => throw const FormatException('不支持的缓存格式'),
    };
  }

  static Future<void> _writeIndex(
    File target,
    BiliDownloadMediaInfo media,
  ) async {
    Map<String, String> previous = const {};
    if (target.existsSync()) {
      try {
        final data =
            jsonDecode(await target.readAsString()) as Map<String, dynamic>;
        previous = _identities(
          data.containsKey('video')
              ? Type2.fromJson(data)
              : Type1.fromJson(data),
        );
      } on FileSystemException {
        rethrow;
      } catch (_) {
        // Do not combine unidentifiable bytes with a new representation.
      }
    }
    for (final item in _identities(media).entries) {
      final file = File(path.join(target.parent.path, item.key));
      final type = FileSystemEntity.typeSync(file.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue;
      if (type != FileSystemEntityType.file) {
        throw const FileSystemException('缓存文件无效');
      }
      if (previous[item.key] != item.value) await file.delete();
    }
    final temp = File('${target.path}.tmp');
    await temp.writeAsString(jsonEncode(media.toJson()), flush: true);
    await temp.rename(target.path);
  }

  Future<void> _startDownload(
    BiliDownloadEntryInfo entry,
    int session,
    CancelToken token,
  ) async {
    // Dio cancels network I/O. Signing, decoding and previously scheduled work
    // can still finish late, so let the queue move on and fence their writes.
    Future<T?> untilCancelled<T>(Future<T> task) => Future.any<T?>([
      task,
      token.whenCancel.then<T?>((_) => null),
    ]);
    bool current() =>
        _generation == session && identical(curDownload.value, entry);
    int videoDone = 0, videoSize = 0, audioDone = 0, audioSize = 0;
    void progress(int received, int total, {bool audio = false}) {
      if (!current()) return;
      if (audio) {
        audioDone = received;
        audioSize = total;
      } else {
        videoDone = received;
        videoSize = total;
      }
      entry
        ..totalBytes = videoSize > 0 && (!entry.hasDashAudio || audioSize > 0)
            ? videoSize + audioSize
            : 0
        ..downloadedBytes = videoDone + audioDone;
      curDownload.refresh();
    }

    void done([Object? error]) {
      if (!current()) return;
      _finishTransfers(entry, session);
    }

    try {
      // Resolve first. Some collection entries only supply a CID; the
      // resolved length determines how many danmaku segments to request.
      _updateCurStatus(DownloadStatus.getPlayUrl);
      final media = await untilCancelled(resolveMedia(entry));
      if (!current() || media == null) return;
      await untilCancelled(
        downloadDanmaku(
          entry: entry,
          cancelled: () => !current(),
          cancelToken: token,
        ),
      );
      if (!current()) return;
      waitDownloadQueue.refresh();
      final videoDir = Directory(path.join(entry.entryDirPath, entry.typeTag));
      if (!videoDir.existsSync()) await videoDir.create(recursive: true);
      if (FileSystemEntity.isLinkSync(videoDir.path)) {
        throw const FileSystemException('缓存目录无效');
      }
      final mediaJsonFile = File(path.join(videoDir.path, _indexFile));
      entry.mediaBytes = const [];
      if (media is Type2) {
        final first = media.video.first;
        entry.pageData
          ?..width = first.width
          ..height = first.height;
        entry.ep
          ?..width = first.width
          ..height = first.height;
      }
      await _updateBiliDownloadEntryJson(entry);
      await Future.wait([
        _writeIndex(mediaJsonFile, media),
        _downloadCover(entry: entry, cancelToken: token),
        if (cachePlayInfo)
          untilCancelled(updatePlayInfo(entry, cancelToken: token)),
        if (entry.pageData != null && Pref.enableSponsorBlock)
          untilCancelled(
            updateUgcSegments(
              entry,
              cancelToken: token,
            ).catchError((_) => false),
          ),
      ]);
      if (!current()) return;
      _updateCurStatus(DownloadStatus.downloading);
      switch (media) {
        case Type1():
          final first = media.segmentList.first;
          _downloadManager = DownloadManager(
            url: first.url,
            path: path.join(videoDir.path, PathUtils.videoNameType1),
            bytes: first.bytes,
            remaining: [
              for (final (i, part) in media.segmentList.indexed.skip(1))
                (
                  url: part.url,
                  path: path.join(videoDir.path, '$i.mp4'),
                  bytes: part.bytes,
                ),
            ],
            onReceiveProgress: progress,
            onDone: done,
          );
        case Type2():
          _downloadManager = DownloadManager(
            url: media.video.first.baseUrl,
            path: path.join(videoDir.path, PathUtils.videoNameType2),
            onReceiveProgress: progress,
            onDone: done,
          );
          final audio = media.audio;
          if (audio != null && audio.isNotEmpty) {
            _audioDownloadManager = DownloadManager(
              url: audio.first.baseUrl,
              path: path.join(videoDir.path, PathUtils.audioNameType2),
              onReceiveProgress: (n, total) => progress(n, total, audio: true),
              onDone: done,
            );
          }
        default:
          throw const FormatException('不支持的缓存格式');
      }
    } on FileSystemException {
      if (current()) _updateCurStatus(DownloadStatus.failDownload);
    } catch (e) {
      if (current()) _updateCurStatus(DownloadStatus.failPlayUrl);
      if (kDebugMode) debugPrint('Offline preparation: ${e.runtimeType}');
    }
  }

  /// Refine legacy whole-second metadata from a confirmed local playback.
  /// Reject temporary zero durations and partial timelines during transitions.
  Future<void> recordMediaDuration(BiliDownloadEntryInfo entry, int ms) async {
    if (ms <= 0 ||
        !entry.isCompleted ||
        !ownsEntry(entry) ||
        entry.progressiveDurations.length > 1 ||
        entry.totalTimeMilli == ms ||
        entry.totalTimeMilli > 0 && (ms - entry.totalTimeMilli).abs() > 2000) {
      return;
    }
    entry.totalTimeMilli = ms;
    await _updateBiliDownloadEntryJson(entry, existingOnly: true);
  }

  Future<void> _updateBiliDownloadEntryJson(
    BiliDownloadEntryInfo entry, {
    bool existingOnly = false,
  }) => _metadataLock.synchronized(() async {
    if (existingOnly && !ownsEntry(entry)) return;
    final target = path.join(entry.entryDirPath, _entryFile);
    final temporary = File('$target.tmp');
    if (FileSystemEntity.isLinkSync(temporary.path)) {
      throw const FileSystemException('缓存文件无效');
    }
    await temporary.writeAsString(jsonEncode(entry.toJson()), flush: true);
    await temporary.rename(target);
  });

  Future<void> _finishTransfers(
    BiliDownloadEntryInfo entry,
    int session,
  ) async {
    await _downloadLock.synchronized(() async {
      if (session != _generation || !identical(curDownload.value, entry)) {
        return;
      }
      final video = _downloadManager?.status,
          audio = _audioDownloadManager?.status;
      if (video == DownloadStatus.downloading) return;
      if (video == DownloadStatus.completed &&
          audio == DownloadStatus.downloading) {
        _updateCurStatus(DownloadStatus.audioDownloading);
        return;
      }
      final failed =
          video != DownloadStatus.completed ||
          audio != null && audio != DownloadStatus.completed;
      if (failed) {
        _updateCurStatus(
          video != DownloadStatus.completed
              ? DownloadStatus.failDownload
              : DownloadStatus.failDownloadAudio,
        );
        await _stopTransfers(isDelete: false);
      } else {
        entry
          ..mediaBytes = [
            ..._downloadManager!.completedLengths,
            ...?_audioDownloadManager?.completedLengths,
          ]
          ..downloadedBytes = entry.totalBytes
          ..timeUpdateStamp = DateTime.now().millisecondsSinceEpoch
          ..isCompleted = true;
      }
      try {
        await _updateBiliDownloadEntryJson(entry);
      } catch (_) {
        entry.isCompleted = false;
        _updateCurStatus(DownloadStatus.failDownload);
      }
      // A queued selection may arrive during the metadata flush. This writer
      // still owns the lock and must finish committing a completed download.
      if (!identical(curDownload.value, entry)) return;
      if (entry.isCompleted && waitDownloadQueue.remove(entry)) {
        entry.status = DownloadStatus.completed;
        downloadList.insert(0, entry);
      }
      _curCid = null;
      curDownload.value = null;
      _downloadManager = null;
      _audioDownloadManager = null;
      flagNotifier.refresh();
      if (session == _generation) nextDownload();
    });
  }

  void nextDownload() {
    if (_starting || curDownload.value?.status.isDownloading == true) return;
    for (final item in waitDownloadQueue) {
      if (item.status == DownloadStatus.wait) {
        queueDownload(item);
        return;
      }
    }
  }

  Future<void> deleteDownload({
    required BiliDownloadEntryInfo entry,
    bool removeList = false,
    bool removeQueue = false,
    bool refresh = true,
    bool downloadNext = true,
  }) async {
    final active = curDownload.value?.cid == entry.cid;
    final page = Directory(entry.pageDirPath);
    final item = Directory(entry.entryDirPath);
    if (!path.equals(page.parent.path, downloadPath) ||
        !path.equals(item.parent.path, page.path) ||
        FileSystemEntity.isLinkSync(page.path) ||
        FileSystemEntity.isLinkSync(item.path) ||
        downloadList
            .followedBy(waitDownloadQueue)
            .any((e) => e.cid == entry.cid && !identical(e, entry))) {
      throw const FileSystemException('缓存目录已变更，请刷新后重试');
    }
    if (active) await cancelDownload(isDelete: true, downloadNext: false);
    try {
      // Remove just this entry. User-selected storage may contain other files.
      await _metadataLock.synchronized(() async {
        if (item.existsSync()) await item.delete(recursive: true);
        if (page.existsSync() && await page.list(followLinks: false).isEmpty) {
          await page.tryDel();
        }
      });
      if (removeList) downloadList.remove(entry);
      if (removeQueue) waitDownloadQueue.remove(entry);
      if (GStorage.watchProgress.isOpen) {
        await GStorage.watchProgress.delete(entry.cid.toString());
      }
    } on FileSystemException {
      if (!entry.isCompleted) entry.status = DownloadStatus.failDownload;
      rethrow;
    } finally {
      if (active && downloadNext) nextDownload();
    }
    if (refresh) {
      flagNotifier.refresh();
    }
  }

  Future<void> deletePage({
    required String pageDirPath,
    bool refresh = true,
  }) async {
    final targets = downloadList
        .where((e) => e.pageDirPath == pageDirPath)
        .toList();
    for (final entry in targets) {
      await deleteDownload(entry: entry, removeList: true, refresh: false);
    }
    if (refresh) {
      flagNotifier.refresh();
    }
  }

  Future<void> cancelDownload({
    required bool isDelete,
    bool downloadNext = true,
  }) async {
    final session = _invalidateTransfer();
    _starting = false;
    await _downloadLock.synchronized(() async {
      if (session != _generation) return;
      await _stopTransfers(isDelete: isDelete);
      final entry = curDownload.value;
      if (entry != null && !isDelete) {
        _updateCurStatus(DownloadStatus.pause);
        await _updateBiliDownloadEntryJson(entry);
      }
      if (isDelete) {
        _curCid = null;
        curDownload.value = null;
      }
      if (downloadNext) nextDownload();
    });
  }
}

typedef SetNotifier = Set<VoidCallback>;

extension SetNotifierExt on SetNotifier {
  void refresh() {
    for (final i in toList()) {
      i();
    }
  }
}

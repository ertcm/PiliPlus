import 'dart:async';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/maintenance.dart';
import 'package:PiliPlus/pages/tv/library_panel.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/pages/tv/offline_choices.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

Future<void> chooseTvDownload(
  BuildContext context,
  VideoDetailController source,
) async {
  try {
    final service = Get.find<DownloadService>();
    final cid = source.cid.value;
    final account = Accounts.videoSession;
    bool active() =>
        context.mounted &&
        !source.isClosed &&
        source.cid.value == cid &&
        account == Accounts.videoSession &&
        !source.tvCovered;
    await service.waitForInitialization;
    if (!context.mounted || !active()) return;
    final groups = source.isUgc
        ? tvUgcDownloads(service, source.ugcIntroCtr.videoDetail.value)
        : tvPgcDownloads(service, source.pgcIntroCtr.pgcItem);
    if (groups.isEmpty) {
      SmartDialog.showToast('暂无可以缓存的分集');
      return;
    }
    final selectedGroup = groups.length == 1
        ? 0
        : await chooseTv(
            context,
            '离线缓存 · 选择分组',
            [
              for (final g in groups)
                '${g.entries.containsKey(cid) ? "当前  " : ""}${g.title}    ${g.entries.length} 集',
            ],
            initial: groups
                .indexWhere((g) => g.entries.containsKey(cid))
                .clamp(0, groups.length - 1),
          );
    if (selectedGroup == null || !context.mounted || !active()) return;
    final group = groups[selectedGroup];
    final tasks = group.items;
    final focus = tasks.indexWhere((it) => it.cid == cid);
    final known = <int>{
      for (final entry in service.downloadList.followedBy(
        service.waitDownloadQueue,
      ))
        entry.cid,
    };
    final available = tasks.where((t) => !known.contains(t.cid)).toList();
    final scope = groups.length == 1 ? '选择分集' : group.title;
    final all =
        '缓存${groups.length == 1 ? "全部" : "本组"}未添加的分集    ${available.length} 个';
    final count = tasks.length + (available.length > 1 ? 2 : 1);
    final selection = await chooseTvIndexed(
      context,
      '离线缓存 · $scope',
      count,
      (i) {
        if (i == count - 1) return '查看缓存任务';
        if (i == tasks.length) return all;
        final task = tasks[i];
        final prefix = known.contains(task.cid)
            ? '已添加  '
            : task.cid == cid
            ? '当前  '
            : '';
        return '$prefix${task.title}';
      },
      initial: focus < 0 ? 0 : focus,
      jumpTitle: '快速定位',
      jumps: [
        if (focus >= 0) (index: focus, title: '当前分集'),
        if (available.length > 1) (index: tasks.length, title: all),
        (index: count - 1, title: '查看缓存任务'),
      ],
    );
    if (!context.mounted || !active() || selection == null) return;
    if (selection == count - 1 ||
        selection < tasks.length && known.contains(tasks[selection].cid)) {
      await openTvOffline(context);
      return;
    }
    final selected = selection == tasks.length ? available : [tasks[selection]];
    final codes =
        (source.data.dash?.video?.availableVideoQualities.toList() ?? [])
          ..sort((a, b) => b.compareTo(a));
    final qualities = codes.isEmpty
        ? [
            source.currentVideoQa.value ??
                VideoQuality.fromCode(Pref.defaultVideoQa),
          ]
        : [for (final code in codes) VideoQuality.fromCode(code)];
    final q = await chooseTv(
      context,
      '缓存画质',
      [for (final v in qualities) v.desc],
      initial: qualities
          .indexWhere(
            (v) =>
                v.code ==
                GStorage.setting.get(
                  'tv.download.video',
                  defaultValue:
                      source.currentVideoQa.value?.code ?? Pref.defaultVideoQa,
                ),
          )
          .clamp(0, qualities.length - 1),
    );
    if (q == null || !context.mounted || !active()) return;
    final quality = qualities[q];
    final audios = <AudioQuality>{
      for (final a in source.data.dash?.audio ?? [])
        AudioQuality.fromCode(a.id),
    }.toList()..sort((a, b) => b.rank.compareTo(a.rank));
    var audio = AudioQuality.fromCode(
      GStorage.setting.get(
        'tv.download.audio',
        defaultValue: source.currentAudioQa?.code ?? Pref.defaultAudioQa,
      ),
    );
    if (audios.length > 1) {
      final a = await chooseTv(context, '缓存音质', [
        for (final v in audios) v.desc,
      ], initial: audios.indexOf(audio).clamp(0, audios.length - 1));
      if (a == null || !context.mounted || !active()) return;
      audio = audios[a];
    } else if (audios.isNotEmpty) {
      audio = audios.first;
    }
    if (await chooseTv(
          context,
          '缓存 ${selected.length} 个视频 · ${quality.desc}${audios.isNotEmpty ? ' · ${audio.desc}' : ''}\n${selected.length == 1
              ? selected.first.title
              : groups.length == 1
              ? "全部未添加的分集"
              : scope}',
          [
            '取消',
            '确认加入缓存队列',
          ],
        ) !=
        1) {
      return;
    }
    if (!active()) return;
    await GStorage.setting.putAll({
      if (qualities.length > 1) 'tv.download.video': quality.code,
      if (audios.length > 1) 'tv.download.audio': audio.code,
    });
    int added = 0, skipped = 0;
    for (final task in selected) {
      if (!active()) break;
      try {
        if (await task.enqueue(quality, audio)) {
          added++;
        } else {
          skipped++;
        }
      } catch (_) {
        // Continue adding independently usable episodes.
      }
    }
    if (!active()) return;
    SmartDialog.showToast(
      skipped == selected.length
          ? '所选视频已在缓存列表中'
          : added == 0
          ? '添加失败，请检查分集信息和存储空间'
          : '已添加 $added / ${selected.length} 个，可在「我的 → 个人中心」查看',
    );
  } catch (_) {
    SmartDialog.showToast('暂时无法准备缓存，请稍后重试');
  }
}

/// Build a fresh, ordered view of the completed files. A UGC collection may
/// contain several AVs with multiple parts; numeric IDs from different
/// namespaces (PGC seasons, UGC collections and AVs) can overlap.
class TvOfflineGroup {
  TvOfflineGroup(this.id, this.season);
  final String id;
  final SeasonInfo? season;
  final entries = <BiliDownloadEntryInfo>[];

  String get title => season?.title.trim().isNotEmpty == true
      ? season!.title.trim()
      : entries.first.title;
  String get cover => season?.cover.trim().isNotEmpty == true
      ? season!.cover.trim()
      : entries.first.cover;
  String get info {
    if (season == null) return '共 ${entries.length} 集';
    final videos = entries.map((e) => e.avid).toSet().length;
    return [
      if (season!.uname.trim().isNotEmpty) season!.uname.trim(),
      '$videos 个投稿',
      if (videos != entries.length) '${entries.length} 个分 P',
    ].join('   ·   ');
  }
}

Map<String, TvOfflineGroup> tvOfflineGroups(
  Iterable<BiliDownloadEntryInfo> downloads,
) {
  final groups = <String, TvOfflineGroup>{};
  final series = <int, SeasonInfo>{};
  final done = <int, BiliDownloadEntryInfo>{};
  for (final e in downloads) {
    if (!e.isCompleted || e.cid <= 0 || done.containsKey(e.cid)) continue;
    done[e.cid] = e;
    // Old downloads can have the collection field on just one part.
    if (e.seasonInfo case final SeasonInfo s
        when e.pageData != null && e.avid > 0 && s.id > 0) {
      series.putIfAbsent(e.avid, () => s);
    }
  }
  for (final e in done.values) {
    final season = e.ep == null ? series[e.avid] : null;
    final id = e.ep != null
        ? 'pgc:${e.ep!.from}:${e.seasonId ?? e.avid}'
        : season != null
        ? 'collection:${season.id}'
        : 'video:${e.avid}';
    (groups[id] ??= TvOfflineGroup(id, season)).entries.add(e);
  }
  for (final group in groups.values) {
    group.entries.sort((a, b) {
      if (group.season != null && a.avid != b.avid) {
        final order = series[a.avid]!.index.compareTo(series[b.avid]!.index);
        return order != 0 ? order : b.avid.compareTo(a.avid);
      }
      final order = a.sortKey.compareTo(b.sortKey);
      return order != 0 ? order : a.cid.compareTo(b.cid);
    });
  }
  return groups;
}

String tvOfflineTitle(BiliDownloadEntryInfo e) {
  final part = e.showTitle.trim(), title = e.title.trim();
  if (e.pageData == null || title.isEmpty || part == title) {
    return part.isEmpty ? title : part;
  }
  if (part.isEmpty || part.toUpperCase() == 'P1' && e.pageData!.page == 1) {
    return title;
  }
  return '$title · $part';
}

String tvOfflineDetails(BiliDownloadEntryInfo entry) {
  final duration = entry.totalTimeMilli;
  final saved = TvPrivacy.current.anonymousHistory
      ? 0
      : GStorage.watchProgress.get(entry.cid.toString()) ?? 0;
  return [
    if (entry.ownerName?.trim().isNotEmpty == true) entry.ownerName!.trim(),
    ?tvPublishedDate(entry.published),
    if (saved > 0 && duration > 0 && saved >= duration - 400)
      '已看完'
    else if (saved >= 1000)
      '看到 ${DurationUtils.formatDuration(saved ~/ 1000)}',
    if (duration > 0) DurationUtils.formatDuration(duration ~/ 1000),
    if (entry.audioQuality case final quality?)
      AudioQuality.fromCode(quality).desc,
  ].join('   ·   ');
}

Future<void> openTvOffline(BuildContext context) {
  final service = Get.find<DownloadService>();
  final library = TvShelfController();
  Future<void> play(
    BuildContext ctx,
    BiliDownloadEntryInfo entry, {
    List<BiliDownloadEntryInfo>? group,
    TvShelfController? collection,
  }) async {
    if (!service.ownsEntry(entry)) {
      SmartDialog.showToast('该缓存已移除，请刷新列表');
      return;
    }
    if (!entry.isCompleted) {
      if (service.curCid == entry.cid && entry.status.isDownloading) {
        await service.cancelDownload(isDelete: false, downloadNext: false);
      } else {
        // Allow the remote to pause or switch tasks during URL and caption lookup.
        unawaited(service.queueDownload(entry));
      }
      return;
    }
    var current = entry;
    await PageUtils.toVideoPage(
      aid: entry.avid,
      cid: entry.cid,
      cover: entry.cover,
      title: tvOfflineTitle(entry),
      extraArguments: {
        'sourceType': SourceType.file,
        'entry': entry,
        'onLocalEpisode': (BiliDownloadEntryInfo item) {
          current = item;
        },
        'playlist':
            group ?? service.downloadList.where((e) => e.isCompleted).toList(),
      },
    );
    if (ctx.mounted && current != entry && service.ownsEntry(current)) {
      (collection ?? library).focus(current.cid);
    }
  }

  Future<OfflineUpdateResult> update(
    BiliDownloadEntryInfo e,
    int index, {
    CancelToken? cancel,
  }) async {
    if (!e.isCompleted ||
        !service.ownsEntry(e) ||
        cancel?.isCancelled == true) {
      return .failed;
    }
    try {
      if (index == 1) {
        return await service.refreshVolume(e, cancelToken: cancel);
      }
      if (index == 2) {
        return await service.refreshSegments(e, cancelToken: cancel);
      }
      if (index == 3) {
        return await service.refreshPlayInfo(e, cancelToken: cancel);
      }
      final updated = await switch (index) {
        0 => service.downloadDanmaku(
          entry: e,
          isUpdate: true,
          cancelToken: cancel,
        ),
        4 => service.updateSeasonInfo(e, refresh: true, cancelToken: cancel),
        _ => throw ArgumentError.value(index),
      };
      return updated ? .updated : .failed;
    } catch (_) {
      return .failed;
    }
  }

  Future<void> updateOne(BiliDownloadEntryInfo entry, int i) async {
    final result = await update(entry, i);
    if (!service.ownsEntry(entry)) {
      SmartDialog.showToast('该缓存已变化，请刷新列表');
      return;
    }
    SmartDialog.showToast(switch (result) {
      .updated => switch (i) {
        0 => '弹幕已更新',
        1 => '音量均衡已更新',
        2 => entry.segments?.isEmpty == true ? '暂无片段，已同步' : '片段已更新',
        4 => entry.seasonInfo == null ? '已更新视频信息，该视频暂无合集' : '合集信息已更新',
        _ => '播放信息已更新',
      },
      .partial => '已更新部分播放信息，保留可用字幕',
      .empty => switch (i) {
        1 => '本次未提供音量均衡数据，已保留原有设置',
        2 => '本次未提供片段信息，已保留原有数据',
        _ => '暂无可更新的字幕或分段信息',
      },
      .failed => switch (i) {
        1 => '音量均衡更新失败，已保留原有数据',
        2 => '未能更新片段，已保留原有数据',
        _ => '更新失败，请稍后重试',
      },
    });
  }

  const ops = ['更新弹幕', '更新音量均衡', '更新片段', '更新字幕、分段信息', '更新合集信息', '删除所选'];
  Future<void> batch(BuildContext ctx) async {
    await service.waitForInitialization;
    final all = {
      for (final e in service.waitDownloadQueue.followedBy(
        service.downloadList,
      ))
        e.cid.toString(): e,
    };
    if (!ctx.mounted) return;
    if (all.isEmpty) {
      SmartDialog.showToast('暂无缓存');
      return;
    }
    await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => TvLibraryPanel(
        title: '离线缓存 · 批量管理',
        selected: '',
        first: (
          rows: [
            for (final e in all.values)
              (id: e.cid.toString(), title: tvOfflineTitle(e), cover: e.cover),
          ],
          more: false,
        ),
        operations: ops,
        onSubmit: (_, _) async => false,
        submitSelection: (context, index, rows, job) async {
          final delete = index == ops.length - 1;
          final entries = [
            for (final row in rows)
              if (delete ||
                  all[row.id]!.isCompleted &&
                      (index != 4 || all[row.id]!.pageData != null))
                all[row.id]!,
          ];
          if (entries.isEmpty) {
            SmartDialog.showToast(index == 4 ? '请选择已缓存的投稿视频' : '请选择已完成的缓存');
            return false;
          }
          if (!await tvConfirm(
            context,
            '${ops[index]} · ${entries.length} 项',
            '${delete ? "此操作将删除本机缓存文件，无法撤回。" : "只更新已完成的缓存。"}\n\n${entries.map(tvOfflineTitle).join("\n")}',
            accept: delete ? '确认删除' : '开始更新',
          )) {
            return false;
          }
          if (!context.mounted || job.stopped) return false;
          final cancel = CancelToken();
          job.start(
            entries.map((e) => e.cid.toString()),
            cancel: delete ? null : cancel.cancel,
          );
          final continueQueue =
              delete &&
              entries.contains(service.curDownload.value) &&
              service.curDownload.value?.status.isDownloading == true;
          try {
            for (final entry in entries) {
              if (job.stopped || !context.mounted) break;
              final id = entry.cid.toString();
              job.processing(tvOfflineTitle(entry));
              if (!service.ownsEntry(entry)) {
                job.record(id, issue: '缓存已变化');
                continue;
              }
              if (delete) {
                try {
                  await service.deleteDownload(
                    entry: entry,
                    removeList: true,
                    removeQueue: true,
                    downloadNext: false,
                  );
                  if (service.ownsEntry(entry)) {
                    job.record(id, issue: '删除未完成');
                  } else {
                    job.record(id, removed: true);
                  }
                } catch (_) {
                  job.record(id, issue: '删除未完成');
                }
              } else {
                final outcome = await Future.any<OfflineUpdateResult>([
                  update(entry, index, cancel: cancel),
                  cancel.whenCancel.then((_) => OfflineUpdateResult.failed),
                ]);
                job.record(
                  id,
                  issue: switch (outcome) {
                    .updated => null,
                    .partial => '部分更新',
                    .empty => switch (index) {
                      1 => '无均衡数据',
                      2 => '无片段数据',
                      _ => '暂无数据',
                    },
                    .failed => '更新失败',
                  },
                );
              }
            }
          } finally {
            if (continueQueue && service.curDownload.value == null) {
              service.nextDownload();
            }
          }
          if (!context.mounted) return false;
          if (job.completed < job.total) return false;
          SmartDialog.showToast(job.summary);
          return true;
        },
      ),
    );
  }

  Future<void> collections(BuildContext ctx) async {
    await service.waitForInitialization;
    if (!ctx.mounted) return;
    final overview = TvShelfController(), episodes = TvShelfController();
    void changed() {
      overview.refresh();
      episodes.refresh();
    }

    Map<String, TvOfflineGroup> current() =>
        tvOfflineGroups(service.downloadList);

    Future<void> showGroup(BuildContext ctx, TvOfflineGroup group) async {
      final id = group.id;
      await openShelf(
        ctx,
        TvShelf(
          title: group.title,
          empty: '此合集暂无已完成的缓存',
          controller: episodes,
          load: (_) async {
            final latest = current()[id];
            if (latest == null) return const ShelfBatch([]);
            return ShelfBatch(
              [
                for (final e in latest.entries)
                  ShelfEntry(
                    tvOfflineTitle(e),
                    verb: '播放',
                    id: e.cid,
                    info: tvOfflineDetails(e),
                    image: e.cover,
                    localCover: e.localCover,
                    open: (ctx) async {
                      final active = current()[id];
                      if (active == null ||
                          !active.entries.any((it) => identical(it, e))) {
                        SmartDialog.showToast('缓存已变更，请重新选择');
                      } else {
                        await play(
                          ctx,
                          e,
                          group: active.entries,
                          collection: episodes,
                        );
                      }
                      if (ctx.mounted) await episodes.refresh();
                    },
                  ),
              ],
              heading: latest.title,
              summary: latest.info,
            );
          },
        ),
      );
    }

    service.flagNotifier.add(changed);
    try {
      await openShelf(
        ctx,
        TvShelf(
          title: '缓存合集',
          empty: '缓存完成后可在这里选集',
          controller: overview,
          load: (_) async => ShelfBatch([
            for (final group in current().values)
              ShelfEntry(
                group.title,
                info: group.info,
                id: group.id,
                image: group.cover,
                localCover: group.entries.first.localCover,
                verb: '选集',
                open: (ctx) => showGroup(ctx, group),
              ),
          ]),
        ),
      );
    } finally {
      service.flagNotifier.remove(changed);
    }
  }

  ShelfEntry row(BiliDownloadEntryInfo entry) {
    final done = entry.isCompleted;
    final percent = entry.totalBytes > 0
        ? '${(entry.downloadedBytes * 100 / entry.totalBytes).clamp(0, 100).toStringAsFixed(1)}%'
        : entry.downloadedBytes > 0
        ? '${(entry.downloadedBytes / 1048576).toStringAsFixed(1)} MB'
        : '';
    final state = done ? '已完成' : entry.status.message;
    final size = entry.totalBytes > 0
        ? '${(entry.totalBytes / 1048576).toStringAsFixed(1)} MB'
        : '';
    final details = tvOfflineDetails(entry);
    return ShelfEntry(
      tvOfflineTitle(entry),
      id: entry.cid,
      info: [
        state,
        if (done && size.isNotEmpty) size,
        if (!done && percent.isNotEmpty) percent,
        entry.qualityPithyDescription,
      ].join('   '),
      body: [
        if (details.isNotEmpty) details,
        if (entry.seasonInfo case final info? when info.title.isNotEmpty)
          '合集 · ${info.title}',
      ].join('\n'),
      image: entry.cover,
      localCover: entry.localCover,
      verb: done
          ? '离线播放'
          : entry.status.isDownloading
          ? '暂停缓存'
          : '继续缓存',
      open: (ctx) => play(ctx, entry),
      actions: {
        if (done)
          for (final i in [0, 1, if (entry.pageData != null) 4, 2, 3])
            ops[i]: (ctx) => updateOne(entry, i),
        '删除此缓存': (ctx) async {
          if (await chooseTv(ctx, tvOfflineTitle(entry), ['取消', '确认删除本地缓存']) !=
                  1 ||
              !ctx.mounted ||
              !service.ownsEntry(entry)) {
            return;
          }
          await service.deleteDownload(
            entry: entry,
            removeList: true,
            removeQueue: true,
          );
        },
      },
    );
  }

  return openShelf(
    context,
    TvShelf(
      title: '离线缓存',
      icon: Icons.download_done_rounded,
      controller: library,
      empty: '暂无缓存，请在播放菜单中选择「离线缓存」',
      refresh: const Duration(seconds: 1),
      pollWhile: () => service.hasActiveTransfer,
      tools: {
        '批量管理': batch,
        '缓存管理': tvStorage,
        '缓存合集': collections,
        '切换缓存播放信息': (ctx) async {
          final target = await chooseTv(ctx, '同时缓存字幕、章节等信息', [
            '关闭',
            '开启',
          ], initial: service.cachePlayInfo ? 1 : 0);
          if (target != null && service.cachePlayInfo != (target == 1)) {
            service.toggleCachePlayInfo();
          }
        },
      },
      load: (_) async {
        await service.waitForInitialization;
        final queue = service.waitDownloadQueue;
        return ShelfBatch(
          [
            for (final entry in queue.followedBy(service.downloadList))
              row(entry),
          ],
          summary:
              service.scanError ??
              '缓存任务 ${queue.length}      已完成 ${service.downloadList.length}      同时保存播放信息  ${service.cachePlayInfo ? '开' : '关'}',
        );
      },
    ),
  );
}

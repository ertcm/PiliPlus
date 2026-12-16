import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/maintenance.dart';
import 'package:PiliPlus/pages/tv/library_panel.dart';
import 'package:PiliPlus/models/common/video/source_type.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart' as ugc;
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

typedef _Task = ({
  int cid,
  String title,
  Future<void> Function(VideoQuality, AudioQuality) enqueue,
});

Future<void> chooseTvDownload(
  BuildContext context,
  VideoDetailController source,
) async {
  try {
    final service = Get.find<DownloadService>();
    await service.waitForInitialization;
    if (!context.mounted) return;
    final tasks = <_Task>[];
    final cid = source.cid.value;
    if (source.isUgc) {
      final detail = source.ugcIntroCtr.videoDetail.value;
      final episodes = <ugc.EpisodeItem>[
        for (final section in detail.ugcSeason?.sections ?? [])
          ...?(section.episodes),
      ];
      void add(ugc.EpisodeItem? parent, int index) {
        final pages = parent == null ? detail.pages : parent.pages;
        if (pages == null) return;
        for (final part in pages) {
          if (part.cid == null) continue;
          tasks.add((
            cid: part.cid!,
            title: pages.length > 1
                ? '${parent?.title ?? ''}  P${part.page}  ${part.part ?? ''}'
                      .trim()
                : parent?.title ?? detail.title ?? part.part ?? '当前视频',
            enqueue: (q, a) => service.downloadVideo(
              page: part,
              videoDetail: parent == null ? detail : null,
              videoArc: parent,
              videoQuality: q,
              audioQuality: a,
              seasonInfo: detail.seasonInfo(index),
            ),
          ));
        }
      }

      for (final (index, episode) in episodes.indexed) {
        add(episode, index);
      }
      if (!tasks.any((it) => it.cid == cid)) add(null, 0);
    } else {
      final series = source.pgcIntroCtr.pgcItem;
      final episodes = series.episodes;
      if (episodes != null) {
        for (final (index, ep) in episodes.indexed) {
          if (ep.cid == null) continue;
          tasks.add((
            cid: ep.cid!,
            title: ep.showTitle ?? '${ep.title ?? ''} ${ep.longTitle ?? ''}',
            enqueue: (q, a) => service.downloadBangumi(
              index: index,
              pgcItem: series,
              episode: ep,
              quality: q,
              audioQuality: a,
            ),
          ));
        }
      }
    }
    if (tasks.isEmpty) {
      SmartDialog.showToast('暂无可以缓存的分集');
      return;
    }
    int focus = tasks.indexWhere((it) => it.cid == cid);
    final known = <int>{
      for (final entry in service.downloadList.followedBy(
        service.waitDownloadQueue,
      ))
        entry.cid,
    };
    final available = tasks.where((t) => !known.contains(t.cid)).toList();
    final selection = await chooseTv(context, '离线缓存 · 选择分集', [
      for (final task in tasks)
        '${known.contains(task.cid)
            ? '已添加  '
            : task.cid == cid
            ? '当前  '
            : ''}${task.title}',
      if (available.length > 1) '缓存全部未添加的分集    ${available.length} 个',
      '查看缓存任务',
    ], initial: focus < 0 ? 0 : focus);
    if (!context.mounted || selection == null) return;
    if (selection == tasks.length + (available.length > 1 ? 1 : 0) ||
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
          .indexOf(source.currentVideoQa.value ?? qualities.first)
          .clamp(0, qualities.length - 1),
    );
    if (q == null || !context.mounted) return;
    final quality = qualities[q];
    final audios = <AudioQuality>{
      for (final a in source.data.dash?.audio ?? [])
        AudioQuality.fromCode(a.id),
    }.toList();
    var audio =
        source.currentAudioQa ?? AudioQuality.fromCode(Pref.defaultAudioQa);
    if (audios.length > 1) {
      final a = await chooseTv(context, '缓存音质', [
        for (final v in audios) v.desc,
      ], initial: audios.indexOf(audio).clamp(0, audios.length - 1));
      if (a == null || !context.mounted) return;
      audio = audios[a];
    } else if (audios.isNotEmpty) {
      audio = audios.first;
    }
    if (await chooseTv(context, '缓存 ${selected.length} 个视频 · ${quality.desc}', [
          '取消',
          '确认加入缓存队列',
        ]) !=
        1) {
      return;
    }
    int added = 0;
    for (final task in selected) {
      if (!known.add(task.cid)) continue;
      try {
        await task.enqueue(quality, audio);
        added++;
      } catch (_) {}
    }
    SmartDialog.showToast(
      added == 0
          ? '添加失败，请检查存储空间'
          : '已添加 $added / ${selected.length} 个，可在「我的 → 个人中心」查看',
    );
  } catch (_) {
    SmartDialog.showToast('暂时无法准备缓存，请稍后重试');
  }
}

Future<void> openTvOffline(BuildContext context) {
  final service = Get.find<DownloadService>();
  Future<void> play(
    BuildContext ctx,
    BiliDownloadEntryInfo entry, {
    List<BiliDownloadEntryInfo>? group,
  }) async {
    if (!entry.isCompleted) {
      if (service.curCid == entry.cid && entry.status.isDownloading) {
        await service.cancelDownload(isDelete: false, downloadNext: false);
      } else {
        await service.queueDownload(entry);
      }
      return;
    }
    await PageUtils.toVideoPage(
      aid: entry.avid,
      cid: entry.cid,
      cover: entry.cover,
      title: entry.showTitle,
      extraArguments: {
        'sourceType': SourceType.file,
        'entry': entry,
        'playlist':
            group ?? service.downloadList.where((e) => e.isCompleted).toList(),
      },
    );
  }

  Future<bool> update(BiliDownloadEntryInfo e, int index) async {
    if (!e.isCompleted) return false;
    return switch (index) {
      0 => service.downloadDanmaku(entry: e, isUpdate: true),
      1 => service.updateVolume(e),
      2 => service.updateSegments(e),
      4 => service.updateSeasonInfo(e, refresh: true),
      _ => service.updatePlayInfo(e),
    };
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
              (id: e.cid.toString(), title: e.showTitle, cover: e.cover),
          ],
          more: false,
        ),
        operations: ops,
        onSubmit: (_, _) async => false,
        submitSelection: (context, index, rows) async {
          final delete = index == ops.length - 1;
          final entries = [
            for (final row in rows)
              if (delete || all[row.id]!.isCompleted) all[row.id]!,
          ];
          if (entries.isEmpty) {
            SmartDialog.showToast('请选择已完成的缓存');
            return false;
          }
          if (!await tvConfirm(
            context,
            '${ops[index]} · ${entries.length} 项',
            '${delete ? "此操作将删除本机缓存文件，无法撤回。" : "只更新已完成的缓存。"}\n\n${entries.map((e) => e.showTitle).join("\n")}',
            accept: delete ? '确认删除' : '开始更新',
          )) {
            return false;
          }
          int count = 0;
          for (final entry in entries) {
            try {
              if (delete) {
                await service.deleteDownload(
                  entry: entry,
                  removeList: true,
                  removeQueue: true,
                );
                count++;
              } else if (await update(entry, index)) {
                count++;
              }
            } catch (_) {}
          }
          SmartDialog.showToast('已完成 $count / ${entries.length} 项');
          return true;
        },
      ),
    );
  }

  Future<void> collections(BuildContext ctx) async {
    await service.waitForInitialization;
    final groups = <String, List<BiliDownloadEntryInfo>>{};
    for (final entry in service.downloadList.where((e) => e.isCompleted)) {
      (groups[entry.pageId] ??= []).add(entry);
    }
    for (final entries in groups.values) {
      entries.sort((a, b) => a.sortKey.compareTo(b.sortKey));
    }
    if (ctx.mounted) {
      await openShelf(
        ctx,
        TvShelf(
          title: '缓存合集',
          load: (_) async => ShelfBatch([
            for (final group in groups.values)
              ShelfEntry(
                group.first.title,
                info: '共 ${group.length} 集',
                image: group.first.cover,
                verb: '选集',
                open: (ctx) => openShelf(
                  ctx,
                  TvShelf(
                    title: group.first.title,
                    load: (_) async => ShelfBatch([
                      for (final e in group)
                        if (service.downloadList.contains(e))
                          ShelfEntry(
                            e.showTitle,
                            verb: '播放',
                            image: e.cover,
                            open: (ctx) => play(
                              ctx,
                              e,
                              group: group
                                  .where(service.downloadList.contains)
                                  .toList(),
                            ),
                          ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
    }
  }

  ShelfEntry row(BiliDownloadEntryInfo entry) {
    final done = entry.isCompleted;
    final percent = entry.totalBytes > 0
        ? '${(entry.downloadedBytes * 100 / entry.totalBytes).clamp(0, 100).toStringAsFixed(1)}%'
        : '';
    final state = done ? '已完成' : entry.status.message;
    final size = entry.totalBytes > 0
        ? '${(entry.totalBytes / 1048576).toStringAsFixed(1)} MB'
        : '';
    return ShelfEntry(
      entry.showTitle,
      info:
          '$state   ${done ? size : percent}   ${entry.qualityPithyDescription}',
      body: entry.title,
      image: entry.cover,
      verb: done
          ? '离线播放'
          : entry.status.isDownloading
          ? '暂停缓存'
          : '继续缓存',
      open: (ctx) => play(ctx, entry),
      actions: {
        if (done)
          for (int i = 0; i < 2; i++)
            ops[i]: (ctx) async {
              final ok = await update(entry, i);
              SmartDialog.showToast(ok ? '已更新' : '更新失败');
            },
        if (done)
          '更新合集信息': (ctx) async {
            final ok = await service.updateSeasonInfo(entry, refresh: true);
            SmartDialog.showToast(ok ? '已更新' : '更新失败');
          },
        if (done)
          '更新片段': (ctx) async {
            final ok = await service.updateSegments(entry);
            SmartDialog.showToast(ok ? '片段已更新' : '未能更新片段');
          },
        if (done)
          '更新字幕、分段信息': (ctx) async {
            final ok = await service.updatePlayInfo(entry);
            SmartDialog.showToast(ok ? '播放信息已更新' : '未能更新播放信息');
          },
        '删除此缓存': (ctx) async {
          if (await chooseTv(ctx, entry.showTitle, ['取消', '确认删除本地缓存']) != 1) {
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
      empty: '暂无缓存，播放时按上键选择离线缓存',
      refresh: const Duration(seconds: 1),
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
              '缓存任务 ${queue.length}      已完成 ${service.downloadList.length}      同时保存播放信息  ${service.cachePlayInfo ? '开' : '关'}',
        );
      },
    ),
  );
}

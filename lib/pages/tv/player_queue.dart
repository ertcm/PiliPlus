part of 'player.dart';

typedef _TvSection = ({
  TvEpisodeGroup group,
  List<BaseEpisodeItem> episodes,
  int? season,
  bool playlist,
});

extension _PlayerQueue on TvPlayerState {
  bool get _playlistAdvances =>
      queue != null &&
      switch (player.playRepeat) {
        PlayRepeat.listOrder ||
        PlayRepeat.listCycle ||
        PlayRepeat.autoPlayRelated => true,
        _ => false,
      };

  bool get _hasStory =>
      !streaming &&
      video!.isUgc &&
      !video!.isFileSource &&
      (video!.graphVersion != null ||
          video!.steinEdgeInfo != null ||
          intro?.videoDetail.value.rights?.isSteinGate == 1);

  bool _activeVideo((String, int) id) =>
      mounted &&
      !video!.isClosed &&
      id == (video!.bvid, video!.cid.value) &&
      ModalRoute.isCurrentOf(context) == true;

  Future<void> _story({bool auto = false}) async {
    if (!_hasStory || panelOpen || switching) return;
    final source = video!;
    final id = (source.bvid, source.cid.value);
    final ctr = intro;
    if (ctr is! UgcIntroController) return;
    final resume = playing;
    switching = true;
    try {
      if (resume) await player.pause();
      if (source.pendingStein != null) await source.pendingStein;
      if (!_activeVideo(id)) return;
      if (source.steinEdgeInfo == null) {
        await source.getSteinEdgeInfo(source.currentEdge);
      }
      if (!_activeVideo(id)) return;
      final options = source
          .steinEdgeInfo
          ?.edges
          ?.questions
          ?.firstOrNull
          ?.choices
          ?.where((c) => c.id != null && (c.cid ?? 0) > 0)
          .toList();
      final count = options?.length ?? 0;
      if (count == 0 &&
          source.steinEdgeInfo != null &&
          auto &&
          _playlistAdvances) {
        switching = false;
        await _moveInQueue(true);
        return;
      }
      final failed = source.steinEdgeInfo == null;
      final result = await _panel(
        failed
            ? '互动视频 · 分支加载失败'
            : count == 0
            ? '互动视频 · 当前剧情已结束'
            : '互动视频 · 选择分支',
        [
          for (var i = 0; i < count; i++)
            options![i].option?.trim().isNotEmpty == true
                ? options[i].option!
                : '分支 ${i + 1}',
          if (failed) '重新加载',
          '重新播放本段',
        ],
      );
      if (!_activeVideo(id)) return;
      if (result == null) {
        if (resume) await player.play();
        return;
      }
      if (result < count) {
        final selected = options![result];
        if (await ctr.onChangeEpisode(selected, isStein: true)) {
          if (mounted &&
              source.bvid == id.$1 &&
              source.cid.value == selected.cid) {
            unawaited(source.getSteinEdgeInfo(selected.id));
          }
        } else {
          SmartDialog.showToast('无法进入该分支，请重试');
        }
      } else if (failed && result == count) {
        switching = false;
        await _story();
      } else {
        await player.play(repeat: true);
      }
    } finally {
      switching = false;
      if (mounted) _show();
    }
  }

  Future<bool> _playQueueEntry(TvQueueEntry entry) async {
    final ctr = intro;
    if (ctr is! UgcIntroController || !mounted) return false;
    if (entry.bvid == video!.bvid &&
        (entry.cid == null || entry.cid == video!.cid.value)) {
      await player.play(repeat: true);
      return true;
    }
    final id = (video!.bvid, video!.cid.value);
    final cid = entry.cid ?? await SearchHttp.ab2c(bvid: entry.bvid);
    if (!_activeVideo(id) || cid == null || cid <= 0) return false;
    return ctr.onChangeEpisode(
      BaseEpisodeItem(
        bvid: entry.bvid,
        cid: cid,
        title: entry.title,
        cover: entry.cover,
      ),
    );
  }

  Future<void> _moveInQueue(bool forward) async {
    if (switching || panelOpen) return;
    final list = queue!;
    final ctr = intro!;
    final id = (video!.bvid, video!.cid.value);
    switching = true;
    try {
      // Exhaust the current video's parts before moving on to the next BV.
      final detail = ctr.videoDetail.value;
      final parts = detail.bvid == id.$1 ? detail.pages : null;
      if (parts != null && parts.length > 1 && !_hasStory) {
        final target = tvPartTarget(
          parts.indexWhere((e) => e.cid == id.$2),
          parts.length,
          forward: forward,
        );
        if (target != null) {
          ctr.onChangeEpisode(parts[target]);
          return;
        }
      }
      final target = await list.adjacent(
        id.$1,
        forward: forward,
        loop: player.playRepeat == PlayRepeat.listCycle,
      );
      if (!_activeVideo(id)) return;
      if (target == null) {
        SmartDialog.showToast(forward ? '已是最后一集' : '已是第一集');
      } else if (!await _playQueueEntry(target)) {
        SmartDialog.showToast('视频不可用，请在播放列表中选择其他视频');
      }
    } catch (_) {
      if (mounted) SmartDialog.showToast('播放列表加载失败，请重试');
    } finally {
      switching = false;
      if (mounted) _show();
    }
  }

  List<_TvSection> _sections() {
    final groups = <_TvSection>[];
    final ctr = intro!;
    final source = video!;
    final list = queue;
    if (list != null && list.entries.isNotEmpty) {
      groups.add((
        playlist: true,
        season: null,
        episodes: const <BaseEpisodeItem>[],
        group: TvEpisodeGroup(
          title: '播放列表 · ${list.title}',
          current: list.indexOf(source.bvid),
          reversed: list.reverse,
          more: list.hasMore,
          rows: [
            for (final item in list.entries)
              (title: item.title, cover: item.cover),
          ],
        ),
      ));
    }
    void add(
      String title,
      List<BaseEpisodeItem> items,
      bool reversed, {
      int? season,
    }) {
      if (items.isEmpty) return;
      final current = season != null && ctr is UgcIntroController
          ? ctr.seasonCid
          : source.cid.value;
      groups.add((
        playlist: false,
        season: season,
        episodes: items,
        group: TvEpisodeGroup(
          title: title,
          current: items.indexWhere((e) => e.cid == current),
          reversed: reversed,
          rows: [
            for (final e in items)
              (
                title:
                    switch (e) {
                      Part() => e.part,
                      pgc.EpisodeItem() =>
                        e.showTitle ?? e.longTitle ?? e.title,
                      _ => e.title,
                    } ??
                    '正片',
                cover: e is Part ? e.firstFrame : e.cover,
              ),
          ],
        ),
      ));
    }

    if (ctr is PgcIntroController) {
      add('选集', ctr.episodes, pgcReversed);
    } else {
      final info = ctr.videoDetail.value;
      if (info.hasParts) add('分P', info.pages!, info.isPageReversed);
      final sections = info.ugcSeason?.sections;
      if (list == null && sections != null) {
        for (final (i, section) in sections.indexed) {
          if (section.episodes case final episodes?) {
            add(
              section.title?.isNotEmpty == true
                  ? '合集 · ${section.title}'
                  : '合集',
              episodes,
              section.isReversed,
              season: i,
            );
          }
        }
      }
    }
    return groups;
  }

  Future<void> _episodeBrowser() async {
    if (switching || panelOpen) return;
    final id = (video!.bvid, video!.cid.value);
    int? focus, initial;
    _hide();
    panelOpen = true;
    try {
      while (mounted) {
        final groups = _sections();
        if (groups.isEmpty) {
          SmartDialog.showToast('当前视频没有分集或合集');
          return;
        }
        initial ??= groups
            .indexWhere((e) => e.group.current >= 0)
            .clamp(0, groups.length - 1);
        if (!mounted) return;
        final result = await showDialog<TvEpisodeResult>(
          context: context,
          builder: (_) => TvEpisodePanel(
            [for (final e in groups) e.group],
            initial: initial!,
            focus: focus,
          ),
        );
        if (result == null || !_activeVideo(id)) return;
        final group = groups[result.group];
        final ctr = intro!;
        if (result.action == TvEpisodeAction.load) {
          focus = result.index;
          initial = result.group;
          await queue!.fetchMore();
          if (!_activeVideo(id)) return;
          continue;
        }
        if (result.action == TvEpisodeAction.reverse) {
          if (group.playlist) {
            final other = await queue!.flipped();
            if (!_activeVideo(id)) return;
            if (await _playQueueEntry(other.entries.first)) {
              queue = other;
              video!.args['tvPlaylist'] = other;
            } else {
              SmartDialog.showToast('无法切换播放顺序');
              return;
            }
          } else if (ctr is PgcIntroController) {
            ctr.reverseEpisodes();
            pgcReversed = !pgcReversed;
            if (player.reverseFromFirst && ctr.episodes.first.cid != id.$2) {
              await ctr.onChangeEpisode(ctr.episodes.first);
            }
          } else {
            widget.onReverse?.call(
              isSeason: group.season != null,
              sectionIndex: group.season,
            );
          }
          if (mounted) {
            SmartDialog.showToast(group.group.reversed ? '正序播放' : '倒序播放');
          }
        } else if (result.index != group.group.current) {
          if (group.playlist) {
            if (!await _playQueueEntry(queue!.entries[result.index])) {
              SmartDialog.showToast('视频不可用，请选择其他条目');
            }
          } else {
            ctr.onChangeEpisode(group.episodes[result.index]);
          }
        }
        return;
      }
    } catch (_) {
      if (mounted) SmartDialog.showToast('暂时无法加载选集，请稍后重试');
    } finally {
      panelOpen = false;
      if (mounted) _show();
    }
  }
}

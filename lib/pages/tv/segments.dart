import 'dart:async';

import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';

import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/http/loading_state.dart' as result;
import 'package:PiliPlus/pages/sponsor_block/segment_playback.dart';
import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/segment_logic.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/video/controller.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class TvSegments extends StatefulWidget {
  static const double panelWidth = 454;
  const TvSegments({
    super.key,
    required this.source,
    required this.drafts,
    this.startSubmission = false,
  });
  final bool startSubmission;
  final VideoDetailController source;
  final List<SegmentDraft> drafts;
  @override
  State<TvSegments> createState() => _TvSegmentsState();
}

typedef _Line = ({
  String title,
  String value,
  IconData icon,
  Color? color,
  VoidCallback tap,
});

class _TvSegmentsState extends State<TvSegments> {
  VideoDetailController get source => widget.source;
  late final player = source.plPlayerController;
  late final id = (source.bvid, source.cid.value);
  late final duration = player.durationInMilliseconds;
  late final drafts = widget.drafts;
  late final _account = Accounts.main;
  late final int owner = _account.mid;
  bool get same =>
      mounted &&
      !source.isClosed &&
      identical(_account, Accounts.main) &&
      (source.bvid, source.cid.value) == id &&
      player.cid == id.$2 &&
      !source.tvCovered;
  bool get community =>
      source.isBlock && player.enableSponsorBlock && !source.isFileSource;
  int get position => player.positionInMilliseconds.clamp(0, duration);
  final scroll = ScrollController();
  int index = 0;
  SegmentDraft? edit;
  bool busy = false, preview = false, cancelPreview = false;
  late final Timer poll;
  static const extent = 48.0;

  late final _draftKey = 'tv.drafts.$owner.${id.$1}.${id.$2}';
  final _previewMute = SegmentMute();
  AppLifecycleListener? _lifecycle;
  Timer? _saveDelay;
  void _changed() {
    if (!_remember || TvPrivacy.active) return;
    _saveDelay?.cancel();
    _saveDelay = Timer(const Duration(milliseconds: 250), _persist);
  }

  late final _remember = !TvPrivacy.active;
  void _persist() {
    _saveDelay?.cancel();
    if (!_remember ||
        TvPrivacy.active ||
        !identical(_account, Accounts.main) ||
        !GStorage.setting.isOpen) {
      return;
    }
    (drafts.isEmpty
            ? GStorage.setting.delete(_draftKey)
            : GStorage.setting.put(_draftKey, [
                for (final item in drafts) item.record,
              ]))
        .catchError((Object _) {
          if (mounted) SmartDialog.showToast('草稿未能写入本机，请检查存储空间');
        });
  }

  Future<void> _syncVideo() => _perform(() async {
    final input = await tvInput(
      context,
      '搬运视频同步',
      hint: 'YouTube 视频 ID 或链接',
      validate: (s) => tvYoutubeId(s) == null ? '请输入有效的视频 ID 或链接' : null,
    );
    if (input == null || !same || duration <= 0) return;
    final ytb = tvYoutubeId(input)!;
    final server = Pref.blockServer;
    final lookup = await SponsorBlock.getPortVideo(bvid: id.$1, cid: id.$2);
    if (!mounted || !same || server != Pref.blockServer) return;
    if (!lookup.isSuccess && !(lookup is result.Error && lookup.code == 404)) {
      SmartDialog.showToast('无法核对当前绑定，请稍后重试');
      return;
    }
    final existing = lookup.dataOrNull;
    if (existing == ytb) {
      SmartDialog.showToast('已绑定该视频');
      return;
    }
    if (!await tvConfirm(
          context,
          '搬运视频同步',
          '${id.$1} · ${id.$2}\n${existing == null ? "" : "当前绑定  $existing\n"}将向空降助手提交 YouTube 视频 $ytb 和当前视频时长。',
          accept: '确认绑定',
          note: Uri.tryParse(Pref.blockServer)?.host,
        ) ||
        !same ||
        !community ||
        server != Pref.blockServer) {
      return;
    }
    if (await tvResult(
          () => SponsorBlock.postPortVideo(
            bvid: id.$1,
            cid: id.$2,
            ytbId: ytb,
            videoDuration: (duration / 1000).round(),
          ),
        ) &&
        same) {
      await source.querySponsorBlock(bvid: id.$1, cid: id.$2, refresh: true);
    }
  });

  @override
  void initState() {
    super.initState();
    source.editingSegments = true;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached) {
          if (preview) cancelPreview = true;
          _persist();
        }
      },
    );
    if (_remember && drafts.isEmpty) {
      final rows = GStorage.setting.get(_draftKey);
      if (rows is List) {
        drafts.addAll(rows.map(SegmentDraft.restore).whereType<SegmentDraft>());
      }
    }
    if (widget.startSubmission && community) {
      if (drafts.isEmpty) {
        final draft = SegmentDraft(position);
        drafts.add(draft);
        edit = draft;
        _changed();
      } else {
        // Focus the review action, but always require explicit confirmation.
        index = 1;
      }
    }
    poll = Timer.periodic(const Duration(milliseconds: 220), (_) {
      if (!same) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      } else if (edit != null || source.loadingSegments || loading) {
        loading = source.loadingSegments;
        setState(() {});
      }
    });
  }

  bool loading = true;

  @override
  void dispose() {
    poll.cancel();
    _lifecycle?.dispose();
    _previewMute.release();
    _persist();
    source.editingSegments = false;
    scroll.dispose();
    super.dispose();
  }

  void _select(int i) {
    setState(() => index = i);
    revealRow(scroll, i, extent);
  }

  void _page(SegmentDraft? draft) {
    setState(() {
      edit = draft;
      index = 0;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void _key(TvKey key) {
    if (preview) {
      if (key == TvKey.back || key == TvKey.ok) cancelPreview = true;
      return;
    }
    if (busy) {
      if (key == TvKey.back && source.loadingSegments && edit == null) {
        Navigator.pop(context);
      }
      return;
    }
    if (!same) {
      Navigator.pop(context);
      return;
    }
    if (key == TvKey.back) {
      if (edit == null) {
        Navigator.pop(context);
      } else {
        player.pause();
        _page(null);
      }
      return;
    }
    final rows = _rows;
    final i = index.clamp(0, rows.length - 1);
    switch (key) {
      case TvKey.up || TvKey.down:
        _select((i + (key == TvKey.up ? -1 : 1)).clamp(0, rows.length - 1));
      case TvKey.ok:
        rows[i].tap();
      case TvKey.left || TvKey.right:
        final d = edit;
        if (d == null) return;
        final direction = key == TvKey.left ? -1 : 1;
        if (i == 0) {
          _seek(position + direction * 5000);
        } else if (!d.full && (i == 1 || i == 2 && !d.point)) {
          final first = i == 1;
          final target = (first ? d.start : d.end) + direction * 1000;
          _mark(d, first, target);
        }
      case TvKey.toggle || TvKey.pause || TvKey.play:
        if (edit != null) {
          final playing = player.videoPlayerController?.state.playing == true;
          if (key == TvKey.toggle ||
              (key == TvKey.pause && playing) ||
              (key == TvKey.play && !playing)) {
            _play();
          }
        }
      default:
        break;
    }
  }

  Future<void> _seek(int at) async {
    await player.pause();
    if (same && duration > 0) {
      await player.seekTo(Duration(milliseconds: at.clamp(0, duration - 1)));
    }
  }

  void _play() {
    if (player.videoPlayerController?.state.playing == true) {
      player.pause();
    } else {
      player.play();
    }
  }

  void _mark(SegmentDraft d, bool first, int at) {
    setState(() => d.mark(first, at, duration));
    _changed();
    _seek(first ? d.start : d.end);
  }

  Future<void> _time(SegmentDraft d, bool first) async {
    await player.pause();
    if (!mounted || !same) return;
    final current = first ? d.start : d.end;
    final i = await chooseTv(context, first ? '开始' : '结束', [
      '设为当前    ${markTime(position)}',
      '输入精确时间',
      '提前 0.1 秒',
      '推后 0.1 秒',
      first ? '视频开头' : '视频结尾',
      '定位到标记处',
    ]);
    if (!mounted || !same || i == null) return;
    if (i == 5) return _seek(current);
    if (i == 1) {
      final v = await tvInput(
        context,
        '输入秒数或 分:秒.毫秒',
        initial: markTime(current),
        validate: (text) {
          final value = parseMarkTime(text);
          return value == null || value > duration ? '请输入视频范围内的有效时间' : null;
        },
      );
      if (v != null && same) _mark(d, first, parseMarkTime(v)!);
      return;
    }
    _mark(d, first, switch (i) {
      0 => position,
      2 => current - 100,
      3 => current + 100,
      _ => first ? 0 : duration,
    });
  }

  Future<void> _classify(SegmentDraft d) async {
    final i = await chooseTv(context, '分类', [
      for (final c in SegmentType.values) c.title,
    ], initial: d.category.index);
    if (same && i != null) {
      setState(() => d.classify(SegmentType.values[i]));
      _changed();
    }
  }

  Future<void> _behavior(SegmentDraft d) async {
    final allowed = d.category.toActionType;
    final i = await chooseTv(context, '行为类别', [
      for (final a in allowed) a.title,
    ], initial: allowed.indexOf(d.action));
    if (same && i != null) {
      setState(() => d.action = allowed[i]);
      _changed();
    }
  }

  Future<void> _preview(SegmentDraft d) async {
    final problem = d.invalid(duration);
    if (problem != null) {
      SmartDialog.showToast(problem);
      return;
    }
    final media = player.videoPlayerController;
    if (media == null || d.full) return;
    final original = position;
    final start = d.start, end = d.range.$2;
    final before = (start - 2000).clamp(0, duration);
    final stop = (end + 2400).clamp(
      0,
      duration > 200 ? duration - 200 : duration,
    );
    bool crossed = false;
    cancelPreview = false;
    setState(() => preview = true);
    try {
      await _seek(before);
      if (!mounted || !same || cancelPreview) return;
      await player.play();
      final watch = Stopwatch()..start();
      while (same && !cancelPreview && watch.elapsed.inSeconds < 16) {
        await Future<void>.delayed(const Duration(milliseconds: 35));
        if (!same || cancelPreview) break;
        final now = position;
        if (!crossed && now >= start) {
          crossed = true;
          if (d.action == ActionType.skip) {
            if (end >= stop) break;
            await player.seekTo(Duration(milliseconds: end));
            continue;
          } else if (d.action == ActionType.mute) {
            await _previewMute.mute(media);
          }
        }
        if (_previewMute.active && now >= end) {
          await _previewMute.release();
        }
        if (now >= stop) break;
      }
    } catch (_) {
      if (same) SmartDialog.showToast('预览中断，请重试');
    } finally {
      try {
        await _previewMute.release();
        if (same && player.videoPlayerController == media) {
          await _seek(original);
        }
      } finally {
        if (mounted) setState(() => preview = false);
      }
    }
  }

  Future<void> _save(SegmentDraft d) async {
    await player.pause();
    if (!mounted || !same) return;
    final problem = d.invalid(duration);
    if (problem != null) {
      SmartDialog.showToast(problem);
      return;
    }
    _persist();
    _page(null);
    _select(1);
  }

  Future<void> _remove(SegmentDraft d) async {
    if (await chooseTv(context, '移除此草稿？', ['取消', '移除']) != 1 || !same) return;
    drafts.remove(d);
    _persist();
    player.pause();
    _page(null);
  }

  Future<void> _perform(Future<void> Function() run) async {
    if (!same || busy) return;
    setState(() => busy = true);
    try {
      await run();
    } catch (_) {
      SmartDialog.showToast('操作未确认，请刷新片段后核对');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _refresh() => _perform(() async {
    await source.querySponsorBlock(bvid: id.$1, cid: id.$2, refresh: true);
    if (same) {
      SmartDialog.showToast(
        source.segmentError ?? '已获取 ${source.activeSegments.length} 个片段',
      );
      final refreshRow = _rows.indexWhere((row) => row.icon == Icons.refresh);
      if (refreshRow >= 0) _select(refreshRow);
    }
  });

  Future<void> _post() async {
    final problem = validateBatch(drafts, duration);
    if (problem != null) {
      SmartDialog.showToast(problem);
      return;
    }
    await player.pause();
    if (!mounted || !same) return;
    final server = Pref.blockServer;
    final rows = [for (final d in drafts) d.label];
    final confirm = await chooseTv(
      context,
      '提交至 ${Uri.parse(server).host} · ${rows.length} 段',
      ['取消并保留草稿', ...rows, '确认提交全部片段'],
    );
    if (!same || confirm == null || confirm == 0) return;
    if (confirm <= rows.length) {
      _page(drafts[confirm - 1]);
      return;
    }
    if (!community || Pref.blockServer != server) return;
    await _perform(() async {
      final result = await SponsorBlock.postSkipSegments(
        bvid: id.$1,
        cid: id.$2,
        videoDuration: duration / 1000,
        segments: drafts.map((item) => item.toPost()).toList(),
      );
      if (!result.isSuccess) {
        SmartDialog.showToast('提交未确认 · $result');
        return;
      }
      drafts.clear();
      _persist();
      if (same) {
        source.handleSBData(result.data);
        _select(0);
        SmartDialog.showToast('已提交 ${rows.length} 个片段');
      }
    });
  }

  Future<void> _detail(SegmentModel s) async {
    final (a, b) = s.segment;
    final jump = s.action != ActionType.full,
        skip = b > a && s.action == ActionType.skip;
    final options = [
      if (jump) '跳至此片段',
      if (skip) '跳过此片段',
      if (community && s.uuid.isNotEmpty) ...['赞成票', '反对票', '更改类别'],
    ];
    final i = await chooseTv(
      context,
      '${s.segmentType.title} · ${s.action.title} · ${s.skipType.label}',
      options,
    );
    if (!mounted || i == null || !same) return;
    final action = options[i];
    if (action == '跳至此片段' || action == '跳过此片段') {
      if (action == '跳至此片段') {
        await _seek(a);
      } else {
        await source.onSkip(s);
      }
      if (mounted && same) Navigator.pop(context);
      return;
    }
    SegmentType? category;
    if (action == '更改类别') {
      final choice = await chooseTv(context, '选择正确的分类', [
        for (final item in SegmentType.values) item.title,
      ], initial: s.segmentType.index);
      if (!mounted || choice == null || !same) return;
      category = SegmentType.values[choice];
      if (category == s.segmentType) return;
    }
    final label = category == null ? '投$action' : '改为${category.title}';
    if (await chooseTv(
              context,
              '${s.segmentType.shortTitle} · ${markTime(a)}',
              ['取消', '确认$label'],
            ) !=
            1 ||
        !same) {
      return;
    }
    await _perform(() async {
      final res = await SponsorBlock.voteOnSponsorTime(
        uuid: s.uuid,
        category: category,
        type: category != null
            ? null
            : action == '赞成票'
            ? 1
            : 0,
      );
      if (same) SmartDialog.showToast(res.isSuccess ? '投票已提交' : '操作未确认 · $res');
    });
  }

  _Line _line(
    IconData icon,
    String title,
    String value,
    VoidCallback tap, [
    Color? color,
  ]) => (title: title, value: value, icon: icon, tap: tap, color: color);

  List<_Line> get _rows {
    final d = edit;
    if (d != null) {
      final playing = player.videoPlayerController?.state.playing == true;
      return [
        _line(
          playing ? Icons.pause_circle_outline : Icons.play_circle_outline,
          playing ? '暂停' : '播放',
          markTime(position),
          _play,
        ),
        if (!d.full) ...[
          _line(
            Icons.first_page,
            d.point ? '精彩时刻' : '开始',
            markTime(d.start),
            () => _time(d, true),
          ),
          if (!d.point)
            _line(
              Icons.last_page,
              '结束',
              markTime(d.end),
              () => _time(d, false),
            ),
        ],
        _line(
          Icons.category_outlined,
          '分类',
          d.category.title,
          () => _classify(d),
          d.category.color,
        ),
        _line(Icons.tune, '行为类别', d.action.title, () => _behavior(d)),
        if (!d.full)
          _line(
            Icons.slow_motion_video,
            '预览',
            '从起点前 2 秒开始',
            () => _preview(d),
          ),
        _line(
          Icons.check,
          '保存到草稿',
          d.full || d.point
              ? d.span
              : d.invalid(duration) ??
                    '${((d.end - d.start) / 1000).toStringAsFixed(2)} 秒',
          () => _save(d),
        ),
        _line(Icons.delete_outline, '移除草稿', '', () => _remove(d)),
      ];
    }
    final items = source.activeSegments;
    return [
      if (community) ...[
        _line(Icons.add_rounded, '添加片段', markTime(position), () {
          final draft = SegmentDraft(position);
          drafts.add(draft);
          _changed();
          _page(draft);
        }),
        if (drafts.isNotEmpty) ...[
          _line(
            Icons.cloud_upload_outlined,
            '提交片段',
            '${drafts.length} 个草稿',
            _post,
          ),
          for (final (i, item) in drafts.indexed)
            _line(
              Icons.edit_outlined,
              '草稿 ${i + 1} · ${item.category.shortTitle} · ${item.action.title}',
              item.span,
              () => _page(item),
              item.category.color,
            ),
        ],
        _line(Icons.sync, '搬运视频同步', 'YouTube', _syncVideo),
        _line(
          Icons.refresh,
          '刷新片段',
          source.loadingSegments
              ? '正在获取…'
              : source.segmentError ??
                    (items.isEmpty ? '暂无标记' : '${items.length} 个标记'),
          _refresh,
        ),
        if (canChooseBlockRoute)
          _line(Icons.alt_route, '网络线路', blockRouteLabel, () async {
            if (await chooseBlockRoute(context) && same) await _refresh();
          }),
        _line(
          Icons.network_check,
          '连接诊断',
          '2.4.1 · ${Uri.parse(Pref.blockServer).host}',
          () => showBlockDiagnostics(context),
        ),
      ],
      for (final s in items)
        _line(
          Icons.bookmark,
          s.canMute
              ? '${s.segmentType.shortTitle} · 静音'
              : s.segmentType.shortTitle,
          s.action == ActionType.full
              ? '整个视频'
              : s.segment.$1 == s.segment.$2
              ? markTime(s.segment.$1)
              : '${markTime(s.segment.$1)} – ${markTime(s.segment.$2)}',
          () => _detail(s),
          player.blockColor[s.segmentType.index],
        ),
      if (community)
        _line(
          Icons.bar_chart,
          '您的信息',
          Uri.parse(Pref.blockServer).host,
          () => showBlockStats(context),
        ),
      if (!community && items.isEmpty)
        _line(Icons.arrow_back, '暂无可用片段', '返回', () => Navigator.pop(context)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final d = edit;
    final accent = tvAccent(context);
    final selected = index.clamp(0, rows.length - 1);
    return Remote(
      onKey: _key,
      child: TvStage(
        child: preview
            ? Align(
                alignment: const Alignment(0, -.85),
                child: TvButton(
                  '预览 · ${d!.action.title}     确认结束',
                  focused: true,
                  onTap: () => cancelPreview = true,
                  icon: Icons.visibility_outlined,
                ),
              )
            : Align(
                alignment: Alignment.centerRight,
                child: Container(
                  decoration: tvPanel(context),
                  width: TvSegments.panelWidth,
                  padding: const EdgeInsets.fromLTRB(22, 21, 22, 17),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.shield_outlined, color: accent, size: 25),
                          const SizedBox(width: 10),
                          Text(
                            d == null ? '片段信息' : '提交片段',
                            style: const TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            markTime(duration),
                            style: const TextStyle(color: soft, fontSize: 14),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (busy)
                        const LinearProgressIndicator()
                      else
                        LinearProgressIndicator(
                          value: duration > 0 ? position / duration : null,
                          color: accent,
                          backgroundColor: Colors.white12,
                        ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ListView.builder(
                          controller: scroll,
                          itemCount: rows.length,
                          itemExtent: extent,
                          itemBuilder: (_, i) {
                            final row = rows[i];
                            final active = i == selected;
                            return GestureDetector(
                              onTap: busy ? null : row.tap,
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 2),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? accent
                                      : Colors.white.withValues(alpha: .06),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      row.icon,
                                      size: 20,
                                      color:
                                          row.color ?? (active ? ink : accent),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      row.title,
                                      style: TextStyle(
                                        fontSize: 16,
                                        color: active ? ink : Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        row.value,
                                        textAlign: TextAlign.right,
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: active ? ink : soft,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        d == null
                            ? (_remember
                                  ? '确认查看或投票    草稿保存在本机'
                                  : '无痕模式    草稿仅本次播放有效')
                            : selected == 0
                            ? '确认播放 / 暂停     左右快退 / 快进 5 秒'
                            : !d.full &&
                                  (selected == 1 || selected == 2 && !d.point)
                            ? '左右微调 1 秒     确认打点或输入精确时间'
                            : rows[selected].title == '分类'
                            ? d.category.description
                            : '上下选择     确认操作     返回保留草稿',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: soft,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

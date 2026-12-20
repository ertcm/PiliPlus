import 'dart:async' show StreamSubscription, Timer;
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/pages/sponsor_block/segment_playback.dart';
import 'package:PiliPlus/utils/tv_preferences.dart' show TvPrivacy;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

mixin BlockConfigMixin {
  late final pgcSkipType = Pref.pgcSkipType;
  late final enablePgcSkip = pgcSkipType != SkipType.disable;
  late final enableSponsorBlock = Pref.enableSponsorBlock;
  late final enableBlock = enableSponsorBlock || enablePgcSkip;
  late final blockColor = Pref.blockColor;
  late final blockLimit = Pref.blockLimit * 1000;
  late final blockSettings = Pref.blockSettings;
  late final enableList = blockSettings
      .where((item) => item.second != SkipType.disable)
      .map((item) => item.first.name)
      .toSet();

  Color _getColor(SegmentType segment) => blockColor[segment.index];
}

mixin BlockMixin on GetxController {
  int? _lastBlockPos;
  int _generation = 0;
  final _mute = SegmentMute();
  bool _editing = false;
  bool get editingSegments => _editing;
  set editingSegments(bool value) {
    _editing = value;
    _lastBlockPos = null;
    if (value) {
      _mute.release();
    } else if (ownsPlayer && player != null) {
      _onPosChanged(player!.state.position);
    }
  }

  bool get ownsPlayer => true;
  String? segmentError;
  bool loadingSegments = false;
  List<SegmentModel> get activeSegments => List.of(_segmentList)..sort();

  List<Segment> markersForDuration(int milliseconds) {
    // Subscribe even if markers arrive before the play URL gives us duration.
    if (milliseconds <= 0 ||
        segmentProgressList.isEmpty && _segmentList.isEmpty) {
      return segmentProgressList.toList();
    }
    return [
      for (final item in _segmentList)
        if (item.segment.$1 <= milliseconds)
          Segment(
            start: (item.segment.$1 / milliseconds).clamp(0.0, 1.0),
            end: (item.segment.$2 / milliseconds).clamp(0.0, 1.0),
            color: blockConfig._getColor(item.segmentType),
          ),
    ];
  }

  BlockConfigMixin get blockConfig;
  StreamSubscription<Duration>? _blockListener;
  StreamSubscription<Duration>? get blockListener => _blockListener;
  late final List<SegmentModel> _segmentList = <SegmentModel>[];
  late final RxList<Segment> segmentProgressList = <Segment>[].obs;

  Timer? _skipTimer;
  late final listKey = GlobalKey<AnimatedListState>();
  late final List<Object> listData = [];

  RxString? get videoLabel => null;
  PlatformPlayer? get player;
  bool get autoPlay;
  int? get timeLength;
  bool get preInitPlayer;
  int get currPosInMilliseconds;
  bool get isFullScreen => false;

  bool get isUgc;
  bool get isFileSource => false;
  late final isBlock = isUgc || !blockConfig.enablePgcSkip;

  Future<void> querySponsorBlock({
    required String bvid,
    required int cid,
    bool refresh = false,
  }) async {
    if (!refresh) resetBlock();
    final generation = ++_generation;
    loadingSegments = true;
    segmentError = null;

    final LoadingState<List<SegmentItemModel>> result;
    try {
      result = await SponsorBlock.getSkipSegments(bvid: bvid, cid: cid);
    } catch (_) {
      if (generation == _generation && !isClosed) {
        loadingSegments = false;
        segmentError = '片段加载失败，请重试';
      }
      return;
    }
    if (generation != _generation || isClosed) return;
    loadingSegments = false;
    switch (result) {
      case Success<List<SegmentItemModel>>(:final response):
        if (refresh) resetBlock();
        handleSBData(response);
      case Error(:final code) when code != 404:
        segmentError = result.toString();
        if (kDebugMode) {
          result.toast();
        }
      default:
        if (refresh) resetBlock();
    }
  }

  Future<void> initSkip() async {
    if (isClosed) return;
    if (_segmentList.isNotEmpty && ownsPlayer) {
      // Ignore events queued by a previous player or a covered video.
      final source = player;
      if (source == null) return;
      _blockListener?.cancel();
      _blockListener = source.stream.position.listen((value) {
        if (identical(player, source)) _onPosChanged(value);
      });
      _lastBlockPos = null;
      _onPosChanged(source.state.position);
    }
  }

  void _onPosChanged(Duration position) {
    if (editingSegments || isClosed || !ownsPlayer) return;
    final ms = position.inMilliseconds;
    if (ms == _lastBlockPos) return;
    _lastBlockPos = ms;
    final target = player;
    if (target == null) return;
    final plan = segmentPlayback(_segmentList, ms, duration: timeLength);
    if (plan.mute) {
      _mute.mute(target);
    } else if (_mute.active) {
      _mute.release();
    }
    for (var i = listData.length - 1; i >= 0; i--) {
      final row = listData[i];
      if (row is SegmentModel &&
          (!row.segment.contains(ms) || plan.jump != null)) {
        onRemoveItem(i, row);
      }
    }
    if (plan.jump case final item?) {
      onSkip(item);
    } else if (plan.prompt case final item?) {
      onAddItem(item);
    }
  }

  void handleSBData(List<SegmentItemModel> list) {
    if (isClosed) return;

    if (list.isNotEmpty) {
      try {
        final duration = list.first.videoDuration ?? timeLength ?? 0;
        final existing = _segmentList
            .map((item) => item.uuid)
            .where((id) => id.isNotEmpty)
            .toSet();
        // segmentList
        _segmentList.addAll(
          list
              .where(
                (item) =>
                    (isBlock
                        ? blockConfig.enableList.contains(item.category)
                        : SegmentType.values.any(
                            (v) => v.name == item.category,
                          )) &&
                    item.segment.length == 2 &&
                    item.segment[0] >= 0 &&
                    item.segment[1] >= item.segment[0] &&
                    (item.uuid.isEmpty || existing.add(item.uuid)),
              )
              .map(
                (item) {
                  final segmentModel = SegmentModel.fromItemModel(
                    item,
                    isBlock ? blockConfig : null,
                  );
                  if (segmentModel.action == .full) {
                    videoLabel?.value +=
                        '${videoLabel!.value.isNotEmpty ? '/' : ''}${segmentModel.segmentType.title}';
                  }

                  return segmentModel;
                },
              ),
        );

        // _segmentProgressList
        if (duration > 0) {
          segmentProgressList.assignAll(
            _segmentList.map((e) {
              double start = (e.segment.$1 / duration).clamp(0.0, 1.0);
              double end = (e.segment.$2 / duration).clamp(0.0, 1.0);
              return Segment(
                start: start,
                end: end,
                color: blockConfig._getColor(e.segmentType),
              );
            }),
          );
        }
        if (_blockListener == null && ownsPlayer) {
          initSkip();
        }
      } catch (e) {
        if (kDebugMode) debugPrint('failed to parse sponsorblock: $e');
      }
    }
  }

  void onAddItem(Object item) {
    if (listData.contains(item)) return;
    listData.insert(0, item);
    listKey.currentState?.insertItem(0);
    _skipTimer ??= Timer.periodic(const Duration(seconds: 4), (_) {
      if (listData.isNotEmpty) {
        onRemoveItem(listData.length - 1, listData.last);
      }
    });
  }

  void onRemoveItem(int index, Object item) {
    if (index < 0 || index >= listData.length || listData[index] != item) {
      return;
    }
    listData.removeAt(index);
    if (listData.isEmpty) _stopSkipTimer();
    listKey.currentState?.removeItem(
      index,
      (context, animation) => buildItem(item, animation),
    );
  }

  Widget buildItem(Object item, Animation<double> animation) =>
      throw UnimplementedError();

  void _stopSkipTimer() {
    if (_skipTimer != null) {
      _skipTimer!.cancel();
      _skipTimer = null;
    }
  }

  Future<void>? onSeek(Duration duration);

  void _skipToast(SegmentModel item) {
    if (autoPlay && Pref.blockToast) {
      _showBlockToast('已跳过${item.segmentType.shortTitle}片段');
    }
    if (isBlock &&
        item.uuid.isNotEmpty &&
        !TvPrivacy.active &&
        Pref.blockTrack) {
      SponsorBlock.viewedVideoSponsorTime(item.uuid);
    }
  }

  Future<void> onSkip(SegmentModel item, {bool isSkip = true}) async {
    if (!ownsPlayer || isClosed) return;
    final generation = _generation;
    try {
      if (isSkip && item.canMute) {
        final media = player;
        if (media == null ||
            !item.segment.contains(media.state.position.inMilliseconds)) {
          return;
        }
        item.muting = true;
        await _mute.mute(media);
        if (generation == _generation &&
            ownsPlayer &&
            !isClosed &&
            Pref.blockToast) {
          _showBlockToast('已静音至片段结束');
        }
        return;
      }
      await onSeek(Duration(milliseconds: item.segment.$2));
      if (generation != _generation || isClosed || !ownsPlayer) return;
      if (isSkip) {
        _skipToast(item);
      } else {
        _showBlockToast('已跳至${item.segmentType.shortTitle}');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('failed to skip: $e');
      if (isSkip) {
        _showBlockToast('${item.segmentType.shortTitle}片段跳过失败');
      } else {
        _showBlockToast('跳转失败');
      }
    }
  }

  void _showBlockToast(String msg) {
    SmartDialog.showToast(
      msg,
      alignment: isFullScreen ? const Alignment(0, 0.7) : null,
    );
  }

  void _showVoteDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: [
          DialogOption(
            child: const Text('赞成票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 1);
            },
          ),
          DialogOption(
            child: const Text('反对票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 0);
            },
          ),
          DialogOption(
            child: const Text('更改类别', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _showCategoryDialog(segment);
            },
          ),
        ],
      ),
    );
  }

  void _doVote(String uuid, int type) => SponsorBlock.voteOnSponsorTime(
    uuid: uuid,
    type: type,
  ).then((i) => SmartDialog.showToast(i.isSuccess ? '投票成功' : '投票失败: $i'));

  void _showCategoryDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: SegmentType.values
            .map(
              (item) => ListTile(
                dense: true,
                onTap: () {
                  Get.back();
                  SponsorBlock.voteOnSponsorTime(
                    uuid: segment.uuid,
                    category: item,
                  ).then((i) {
                    SmartDialog.showToast(
                      '类别更改${i.isSuccess ? '成功' : '失败: $i'}',
                    );
                  });
                },
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.title}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void showSBDetail() {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: _segmentList
            .map(
              (item) => ListTile(
                onTap: () {
                  Get.back();
                  if (isBlock) {
                    _showVoteDialog(item);
                  }
                },
                dense: true,
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item.segmentType),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.segmentType.title}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                subtitle: Text(
                  '${DurationUtils.formatDuration(item.segment.$1 / 1000)} 至 ${DurationUtils.formatDuration(item.segment.$2 / 1000)}',
                  style: const TextStyle(fontSize: 13),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.skipType.label,
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (item.segment.$2 != 0)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          tooltip: item.skipType == SkipType.showOnly
                              ? '跳至此片段'
                              : '跳过此片段',
                          onPressed: () {
                            Get.back();
                            onSkip(
                              item,
                              isSkip: item.skipType != SkipType.showOnly,
                            );
                          },
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            item.skipType == SkipType.showOnly
                                ? Icons.my_location
                                : MdiIcons.debugStepOver,
                            size: 18,
                            color: ColorScheme.of(
                              context,
                            ).onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 10),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void cancelBlockListener() {
    _mute.release();
    if (_blockListener != null) {
      _blockListener!.cancel();
      _blockListener = null;
    }
  }

  void resetBlock() {
    _generation++;
    loadingSegments = false;
    segmentError = null;
    for (var i = listData.length - 1; i >= 0; i--) {
      if (listData[i] is! SegmentModel) continue;
      listData.removeAt(i);
      listKey.currentState?.removeItem(i, (_, _) => const SizedBox.shrink());
    }
    if (listData.isEmpty) _stopSkipTimer();
    cancelBlockListener();
    _lastBlockPos = null;
    videoLabel?.value = '';
    _segmentList.clear();
    segmentProgressList.clear();
  }

  Duration? getFirstSegment([int pos = 0]) {
    for (var i in _segmentList..sort()) {
      final (start, end) = i.segment;
      if (!i.canJump ||
          end <= pos ||
          timeLength != null && timeLength! > 0 && end > timeLength! + 1000) {
        continue;
      } else if (start - pos < 100) {
        if (switch (i.skipType) {
          .alwaysSkip => true,
          .skipOnce => !i.hasSkipped,
          _ => false,
        }) {
          _skipToast(i);
          i.hasSkipped = true;
          pos = math.max(pos, i.segment.$2);
        }
      } else {
        break;
      }
    }
    if (pos != 0) {
      return Duration(milliseconds: pos);
    }
    return null;
  }

  @override
  void onClose() {
    _stopSkipTimer();
    if (blockConfig.enableBlock) {
      resetBlock();
    }
    super.onClose();
  }
}

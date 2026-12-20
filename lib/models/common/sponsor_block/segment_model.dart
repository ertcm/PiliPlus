import 'package:PiliPlus/models/common/sponsor_block/action_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

class SegmentModel implements Comparable<SegmentModel> {
  SegmentModel({
    required this.uuid,
    required this.segmentType,
    required this.segment,
    required this.skipType,
    this.action = ActionType.skip,
  });
  final String uuid;
  final SegmentType segmentType;
  final (int, int) segment;
  final SkipType skipType;
  final ActionType action;
  bool hasSkipped = false;
  bool muting = false;
  bool get canJump => action == .skip && segment.$2 > segment.$1;
  bool get canMute => action == .mute && segment.$2 > segment.$1;
  bool get canApply => canJump || canMute;

  factory SegmentModel.fromItemModel(
    SegmentItemModel model,
    BlockConfigMixin? config,
  ) {
    final segmentType = SegmentType.values.byName(model.category);
    final segment = (model.segment[0], model.segment[1]);
    final explicit = ActionType.values
        .where((v) => v.name == model.actionType)
        .firstOrNull;
    final inferred = segment.isEq
        ? (segmentType == SegmentType.poi_highlight || segment.$1 > 0
              ? ActionType.poi
              : ActionType.full)
        : segmentType.toActionType.first;
    final action = explicit ?? inferred;
    final valid =
        (model.actionType == null ||
            model.actionType!.isEmpty ||
            explicit != null) &&
        segmentType.toActionType.contains(action);
    SkipType skipType;
    if (config != null) {
      skipType = config.blockSettings[segmentType.index].second;
      if (skipType != SkipType.showOnly) {
        if (segment.isEq || segment.length < config.blockLimit) {
          skipType = SkipType.showOnly;
        }
      }
    } else {
      skipType = Pref.pgcSkipType;
    }

    return SegmentModel(
      uuid: model.uuid,
      segmentType: segmentType,
      segment: segment,
      action: action,
      skipType: valid ? skipType : SkipType.showOnly,
    );
  }

  @override
  int compareTo(SegmentModel other) => segment.$1.compareTo(other.segment.$1);
}

extension IntRecordExt on (int, int) {
  bool get isEq => $1 == $2;
  int get length => $2 - $1;
  bool contains(num other) => $1 <= other && other < $2;
}

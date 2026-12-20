import 'package:PiliPlus/utils/parse_int.dart';
import 'package:PiliPlus/models_new/reply/content.dart';
import 'package:PiliPlus/models_new/reply/folder.dart';
import 'package:PiliPlus/models_new/reply/member.dart';
import 'package:PiliPlus/models_new/reply/reply_control.dart';
import 'package:PiliPlus/models_new/reply/up_action.dart';

class ReplyItemModel {
  int? rpid;
  int? oid;
  int? type;
  int? mid;
  int? root;
  int? parent;
  int? dialog;
  int? count;
  int? rcount;
  int? state;
  int? fansgrade;
  int? attr;
  int? ctime;
  String? midStr;
  String? oidStr;
  String? rpidStr;
  String? rootStr;
  String? parentStr;
  String? dialogStr;
  int? like;
  int? action;
  ReplyMember? member;
  ReplyContent? content;
  List<ReplyItemModel>? replies;
  int? assist;
  UpAction? upAction;
  bool? invisible;
  ReplyControl? replyControl;
  ReplyFolder? folder;
  int? dynamicId;
  String? dynamicIdStr;
  String? noteCvidStr;
  String? trackInfo;

  ReplyItemModel({
    this.rpid,
    this.oid,
    this.type,
    this.mid,
    this.root,
    this.parent,
    this.dialog,
    this.count,
    this.rcount,
    this.state,
    this.fansgrade,
    this.attr,
    this.ctime,
    this.midStr,
    this.oidStr,
    this.rpidStr,
    this.rootStr,
    this.parentStr,
    this.dialogStr,
    this.like,
    this.action,
    this.member,
    this.content,
    this.replies,
    this.assist,
    this.upAction,
    this.invisible,
    this.replyControl,
    this.folder,
    this.dynamicId,
    this.dynamicIdStr,
    this.noteCvidStr,
    this.trackInfo,
  });

  factory ReplyItemModel.fromJson(Map<String, dynamic> json) => ReplyItemModel(
    rpid: safeToInt(json['rpid'] ?? json['rpid_str']),
    oid: safeToInt(json['oid'] ?? json['oid_str']),
    type: safeToInt(json['type']),
    mid: safeToInt(json['mid'] ?? json['mid_str']),
    root: safeToInt(json['root'] ?? json['root_str']),
    parent: safeToInt(json['parent'] ?? json['parent_str']),
    dialog: safeToInt(json['dialog'] ?? json['dialog_str']),
    count: safeToInt(json['count']),
    rcount: safeToInt(json['rcount']),
    state: safeToInt(json['state']),
    fansgrade: safeToInt(json['fansgrade']),
    attr: safeToInt(json['attr']),
    ctime: safeToInt(json['ctime']),
    midStr: json['mid_str']?.toString(),
    oidStr: json['oid_str']?.toString(),
    rpidStr: json['rpid_str']?.toString(),
    rootStr: json['root_str']?.toString(),
    parentStr: json['parent_str']?.toString(),
    dialogStr: json['dialog_str']?.toString(),
    like: safeToInt(json['like']),
    action: safeToInt(json['action']),
    member: json['member'] == null
        ? null
        : ReplyMember.fromJson(json['member'] as Map<String, dynamic>),
    content: json['content'] == null
        ? null
        : ReplyContent.fromJson(json['content'] as Map<String, dynamic>),
    replies: json['replies'] is List
        ? (json['replies'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ReplyItemModel.fromJson)
              .toList()
        : null,
    assist: safeToInt(json['assist']),
    upAction: json['up_action'] == null
        ? null
        : UpAction.fromJson(json['up_action'] as Map<String, dynamic>),
    invisible: json['invisible'] as bool?,
    replyControl: json['reply_control'] == null
        ? null
        : ReplyControl.fromJson(json['reply_control'] as Map<String, dynamic>),
    folder: json['folder'] == null
        ? null
        : ReplyFolder.fromJson(json['folder'] as Map<String, dynamic>),
    dynamicId: safeToInt(json['dynamic_id']),
    dynamicIdStr: json['dynamic_id_str'] as String?,
    noteCvidStr: json['note_cvid_str'] as String?,
    trackInfo: json['track_info'] as String?,
  );
}

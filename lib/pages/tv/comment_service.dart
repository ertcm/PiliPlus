import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo, Mode;
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/http/loading_state.dart' as api;
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models_new/reply/reply.dart';
import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/pictures.dart' show tvMediaUrl;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

class TvDiscussion {
  TvDiscussion({required this.oid, required this.type, this.upMid});
  final int oid, type;
  final int? upMid;
  int? lastSentId;
  // A thread and the list under it share this discussion.
  final deleted = ValueNotifier<TvComment?>(null);

  static bool display(ReplyItemModel item) =>
      (item.rpid ?? 0) > 0 &&
      !Pref.blackMids.contains(
        item.mid ?? int.tryParse(item.member?.mid ?? ''),
      ) &&
      (!Pref.antiGoodsReply ||
          !tvGoodsComment(
            item.content?.message ?? '',
            item.content?.jumpUrl,
            Constants.goodsUrlPrefix,
          ));
  static TvComment fromItem(
    ReplyItemModel item, {
    bool pinned = false,
    bool preview = true,
  }) => TvComment(
    avatar: item.member?.avatar,
    time: item.ctime,
    upLiked: item.upAction?.like == true,
    parent: item.parent ?? 0,
    dialog: item.dialog ?? 0,
    pinned: pinned,
    disliked: item.action == 2,
    pictures: [
      for (final pic in item.content?.pictures ?? []) ?tvMediaUrl(pic.imgSrc),
    ],
    previews: [
      if (preview)
        for (final reply in item.replies ?? const <ReplyItemModel>[])
          if (display(reply)) fromItem(reply, preview: false),
    ],
    id: item.rpid!,
    root: item.root ?? 0,
    author: item.mid ?? int.tryParse(item.member?.mid ?? '') ?? 0,
    name: item.member?.uname ?? '用户',
    text: tvHttpComment(item.content?.message ?? ''),
    emotes: tvReplyEmotes(item.content?.emotes),
    children: item.rcount ?? item.count ?? 0,
    likes: item.like ?? 0,
    liked: item.action == 1,
  );

  static TvComment saved(ReplyInfo data) => TvComment(
    avatar: data.member.face,
    time: data.ctime.toInt(),
    id: data.id.toInt(),
    root: data.root.toInt(),
    author: data.mid.toInt(),
    name: data.member.name.isEmpty ? '用户' : data.member.name,
    text: data.content.message,
    emotes: {
      for (final entry in data.content.emotes.entries)
        if (entry.key.isNotEmpty)
          entry.key: TvEmote(entry.key, [
            entry.value.webpUrl,
            entry.value.gifUrl,
            entry.value.url,
          ], large: entry.value.size.toInt() > 1),
    },
    likes: data.like.toInt(),
    children: data.count.toInt(),
    liked: data.replyControl.action.toInt() == 1,
    disliked: data.replyControl.action.toInt() == 2,
    pinned: data.replyControl.isUpTop,
    parent: data.parent.toInt(),
    dialog: data.dialog.toInt(),
    pictures: [
      for (final pic in data.content.pictures) ?tvMediaUrl(pic.imgSrc),
    ],
  );

  Future<
    ({TvComment? parent, List<TvComment> items, bool disabled, String next})
  >
  replies({
    required int root,
    required int? dialog,
    required int? focus,
    required bool latest,
    required String offset,
  }) async {
    if (dialog != null) {
      final result = (await ReplyGrpc.dialogList(
        type: type,
        oid: oid,
        root: root,
        dialog: dialog,
        offset: offset.isEmpty ? null : offset,
      )).data;
      return (
        parent: null,
        items: result.replies.map(saved).toList(),
        disabled: result.subjectControl.inputDisable,
        next: result.cursor.isEnd ? '' : result.paginationReply.nextOffset,
      );
    }
    final result = (await ReplyGrpc.detailList(
      type: type,
      oid: oid,
      root: root,
      rpid: focus ?? 0,
      mode: latest ? Mode.MAIN_LIST_TIME : Mode.MAIN_LIST_HOT,
      offset: offset.isEmpty ? null : offset,
    )).data;
    if (result.root.id.toInt() != root) throw StateError('未获取到楼主评论');
    return (
      parent: saved(result.root),
      items: result.root.replies.map(saved).toList(),
      disabled: result.subjectControl.inputDisable,
      next: result.cursor.isEnd ? '' : result.paginationReply.nextOffset,
    );
  }

  List<TvComment> mine() {
    final store = GStorage.reply;
    if (!Accounts.main.isLogin || store == null) return [];
    final result = <TvComment>[];
    for (final data in store.values) {
      try {
        final info = ReplyInfo.fromBuffer(data);
        if (info.mid.toInt() == Accounts.main.mid &&
            info.oid.toInt() == oid &&
            info.type.toInt() == type) {
          result.add(saved(info));
        }
      } catch (_) {
        // Ignore an unreadable historical entry without losing the rest.
      }
    }
    result.sort((a, b) {
      final byTime = (b.time ?? 0).compareTo(a.time ?? 0);
      return byTime == 0 ? b.id.compareTo(a.id) : byTime;
    });
    return result;
  }

  Future<VisibilityResult> check(TvComment item) {
    final session = Accounts.mainSession;
    bool sameUser() =>
        Accounts.mainSession == session &&
        Accounts.main.isLogin &&
        Accounts.main.mid == item.author;
    return checkCommentVisibility(
      onLatestPage: item.root != 0
          ? null
          : () async {
              if (!sameUser()) return false;
              final latest = await ReplyHttp.replyList(
                isLogin: false,
                oid: oid,
                type: type,
                nextOffset: '',
                page: 1,
                sort: 0,
              );
              return sameUser() &&
                  latest.dataOrNull?.replies?.any(
                        (e) => e.rpid == item.id,
                      ) ==
                      true;
            },
      lookup: (signedIn, page) async {
        if (!sameUser()) return CommentLookup.unknown;
        final res = await ReplyHttp.replyReplyList(
          isLogin: signedIn,
          oid: oid,
          type: type,
          root: item.thread,
          pageNum: page,
          isCheck: true,
        );
        if (!sameUser()) return CommentLookup.unknown;
        if (res case api.Error(:final errMsg)) {
          return errMsg?.startsWith('12022') == true
              ? CommentLookup.absent
              : CommentLookup.unknown;
        }
        final data = res.data;
        if (item.root == 0) {
          return data.root?.rpid == item.id
              ? CommentLookup.found
              : CommentLookup.unknown;
        }
        final replies = data.replies ?? [];
        if (replies.any((e) => e.rpid == item.id)) return CommentLookup.found;
        final size = data.page?.size ?? 20;
        final total = data.page?.count;
        if (total != null && size > 0 && size * page >= total) {
          return CommentLookup.absent;
        }
        if (replies.isEmpty) return CommentLookup.unknown;
        return CommentLookup.more;
      },
    );
  }

  Future<bool> post(
    String message,
    TvComment? target, {
    Map<String, int>? at,
  }) async {
    if (!Accounts.main.isLogin || message.trim().isEmpty) return false;
    final owner = Accounts.main;
    lastSentId = null;
    final result = await VideoHttp.replyAdd(
      type: type,
      oid: oid,
      message: message,
      atNameToMid: at,
      root: target?.thread,
      parent: target?.id,
    );
    if (!result.isSuccess) {
      await result.toast();
      return false;
    }
    final info = result.data;
    if (!identical(Accounts.main, owner)) return true;
    final verify = Pref.enableCommAntifraud;
    if (info == null || info.id.toInt() <= 0) {
      SmartDialog.showToast(verify ? '已提交，未返回评论编号，暂时无法检查' : '评论已提交');
      return true;
    }
    lastSentId = info.id.toInt();
    SmartDialog.showToast(verify ? '已发送，8 秒后检查评论可见性' : '已发送');
    if (verify) {
      final item = saved(info);
      Future<void>.delayed(const Duration(seconds: 8), () async {
        if (!identical(Accounts.main, owner)) return;
        final result = await check(item);
        if (identical(Accounts.main, owner)) {
          SmartDialog.showToast(
            '发评反诈 · ${result.label}',
            displayTime: const Duration(seconds: 5),
          );
        }
      });
    }
    return true;
  }
}

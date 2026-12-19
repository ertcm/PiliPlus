import 'dart:convert';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/tv_actions.dart';

import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart' as im;
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:protobuf/protobuf.dart' show PbMap;

part 'im_settings.dart';

enum TvInbox {
  replies('回复我的'),
  mentions('@我'),
  likes('收到的赞'),
  system('系统通知'),
  chats('私信');

  const TvInbox(this.label);
  final String label;
}

String _date(int? seconds) => seconds == null || seconds <= 0
    ? ''
    : DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
          .toString()
          .substring(0, 16);

ShelfEntry _notice(
  String title,
  String? content,
  int? time,
  int? mid, {
  String? image,
  String? link,
}) {
  final bvid = IdUtils.bvRegex.firstMatch(link ?? '')?.group(0);
  final aid = IdUtils.avRegex.firstMatch(link ?? '')?.group(1);
  final video = bvid ?? (aid == null ? null : IdUtils.av2bv(int.parse(aid)));
  return ShelfEntry(
    title,
    image: image,
    avatar: true,
    info: '${_date(time)}  ${content ?? ''}',
    body: content ?? '',
    actions: {
      if (mid != null && mid > 0) '查看主页': (ctx) => openTvMember(ctx, mid),
      if (video != null) '播放相关视频': (ctx) => playTvVideo(ctx, video),
    },
  );
}

Future<void> openTvInbox(BuildContext context, TvInbox box) {
  int? cursor, time;
  PbMap<int, im.Offset>? offsets;
  bool advance(int? id, int? t, bool? end) {
    final more = end != true && id != null && (cursor != id || time != t);
    cursor = id;
    time = t;
    return more;
  }

  return openShelf(
    context,
    TvShelf(
      title: box.label,
      icon: Icons.mail_outline,
      load: (page) async {
        if (page == 1) {
          cursor = null;
          time = null;
          offsets = null;
        }
        switch (box) {
          case TvInbox.replies:
            final data = (await MsgHttp.msgFeedReplyMe(
              cursor: cursor,
              cursorTime: time,
            )).data;
            return ShelfBatch(
              [
                for (final m in data.items ?? [])
                  _notice(
                    '${m.user?.nickname ?? '用户'}   回复了我',
                    [
                      m.item?.sourceContent,
                      if (m.item?.targetReplyContent != null)
                        '我的评论\n${m.item?.targetReplyContent}',
                    ].whereType<String>().join('\n\n'),
                    m.replyTime,
                    m.user?.mid,
                    image: m.user?.avatar,
                    link: m.item?.nativeUri,
                  ),
              ],
              more: advance(
                data.cursor?.id,
                data.cursor?.time,
                data.cursor?.isEnd,
              ),
            );
          case TvInbox.mentions:
            final data = (await MsgHttp.msgFeedAtMe(
              cursor: cursor,
              cursorTime: time,
            )).data;
            return ShelfBatch(
              [
                for (final m in data.items ?? [])
                  _notice(
                    '${m.user?.nickname ?? '用户'}   提到了我',
                    m.item?.sourceContent,
                    m.atTime,
                    m.user?.mid,
                    image: m.user?.avatar,
                    link: m.item?.nativeUri,
                  ),
              ],
              more: advance(
                data.cursor?.id,
                data.cursor?.time,
                data.cursor?.isEnd,
              ),
            );
          case TvInbox.likes:
            final data = (await MsgHttp.msgFeedLikeMe(
              cursor: cursor,
              cursorTime: time,
            )).data;
            final c = data.total?.cursor;
            final rows = [
              if (page == 1) ...?data.latest?.items,
              ...?data.total?.items,
            ];
            final seen = <int>{};
            return ShelfBatch([
              for (final m in rows)
                if (m.id == null || seen.add(m.id!))
                  _notice(
                    '${m.users?.firstOrNull?.nickname ?? '用户'}${(m.counts ?? 0) > 1 ? ' 等 ${m.counts} 人' : ''}   赞了我',
                    m.item?.title,
                    m.likeTime,
                    m.users?.firstOrNull?.mid,
                    image: m.users?.firstOrNull?.avatar,
                    link: m.item?.nativeUri,
                  ),
            ], more: advance(c?.id, c?.time, c?.isEnd));
          case TvInbox.system:
            final list =
                (await MsgHttp.msgFeedNotify(cursor: cursor)).data ?? [];
            return ShelfBatch([
              for (final m in list)
                ShelfEntry(
                  m.title ?? '系统通知',
                  info: m.timeAt ?? '',
                  body: m.content ?? '',
                ),
            ], more: advance(list.lastOrNull?.cursor, null, list.length < 20));
          case TvInbox.chats:
            final data = (await ImGrpc.sessionMain(offset: offsets)).data;
            offsets = data.paginationParams.offsets;
            return ShelfBatch([
              for (final session in data.sessions)
                if (session.id.hasPrivateId()) _session(session),
            ], more: data.paginationParams.hasMore);
        }
      },
    ),
  );
}

String _message(String raw) {
  try {
    final content = jsonDecode(raw);
    if (content is Map) {
      for (final key in ['content', 'text', 'title', 'description']) {
        if (content[key] is String) return content[key] as String;
      }
      if (content['url'] != null) return '[图片或附件]';
    }
  } catch (_) {}
  return '[暂不支持的消息类型]';
}

Future<void> _conversation(BuildContext context, int uid, String name) {
  Int64? end;
  return openShelf(
    context,
    TvShelf(
      title: name,
      icon: Icons.forum_outlined,
      tools: {
        '聊天设置': (ctx) => _chatSettings(ctx, uid, name),
        '发送文字私信': (ctx) async {
          final mid = Accounts.main.mid;
          final value = await tvInput(ctx, '发送给 $name', maxLength: 500);
          if (value == null || value.trim().isEmpty || !ctx.mounted) return;
          if (await chooseTv(ctx, '向 $name 发送私信？', ['取消', '确认发送']) != 1 ||
              Accounts.main.mid != mid) {
            return;
          }
          final res = await ImGrpc.sendMsg(
            senderUid: mid,
            receiverId: uid,
            content: jsonEncode({'content': value}),
          );
          if (!res.isSuccess) {
            await res.toast();
            return;
          }
          SmartDialog.showToast('已发送，刷新列表可查看');
        },
        '查看主页': (ctx) => openTvMember(ctx, uid),
      },
      load: (page) async {
        if (page == 1) end = null;
        final data = (await ImGrpc.syncFetchSessionMsgs(
          talkerId: uid,
          beginSeqno: end == null ? null : Int64.ZERO,
          endSeqno: end,
        )).data;
        end = data.messages.lastOrNull?.msgSeqno;
        return ShelfBatch(
          [
            for (final m in data.messages)
              ShelfEntry(
                m.msgStatus == 1 ? '已撤回消息' : _message(m.content),
                info:
                    '${m.senderUid.toInt() == uid ? name : '我'}    ${_date(m.timestamp.toInt())}',
                body: m.msgStatus == 1 ? '已撤回消息' : _message(m.content),
                actions: {
                  if (m.senderUid.toInt() == Accounts.main.mid &&
                      m.msgStatus != 1)
                    '撤回私信': (ctx) async {
                      final owner = m.senderUid.toInt();
                      if (await tvWrite(
                        ctx,
                        '撤回私信',
                        '发给 $name\n${_message(m.content)}',
                        () => ImGrpc.sendMsg(
                          senderUid: owner,
                          receiverId: uid,
                          content: m.msgKey.toString(),
                          msgType: .EN_MSG_TYPE_DRAW_BACK,
                        ),
                        owner: owner,
                      )) {
                        m.msgStatus = 1;
                        SmartDialog.showToast('已撤回，请刷新列表');
                      }
                    },
                },
              ),
          ],
          more: data.hasMore != 0,
          summary: '最新消息在前     菜单键可发送文字私信',
        );
      },
    ),
  );
}

Future<void> openTvReplies(BuildContext context) => openShelf(
  context,
  TvShelf(
    title: '评论记录',
    icon: Icons.chat_bubble_outline,
    empty: '当前账号没有本机评论记录',
    load: (_) async {
      final replies = <ReplyInfo>[];
      for (final entry in GStorage.reply?.values ?? const []) {
        if (entry is! List<int>) continue;
        try {
          final info = ReplyInfo.fromBuffer(entry);
          if (info.mid.toInt() == Accounts.main.mid) replies.add(info);
        } catch (_) {}
      }
      replies.sort((a, b) => b.ctime.compareTo(a.ctime));
      return ShelfBatch([for (final item in replies) _reply(item)]);
    },
  ),
);

ShelfEntry _reply(ReplyInfo info) {
  final discussion = TvDiscussion(
    oid: info.oid.toInt(),
    type: info.type.toInt(),
  );
  final item = TvDiscussion.saved(info);
  return ShelfEntry(
    item.text,
    info: '${_date(info.ctime.toInt())}    ${item.root == 0 ? '评论' : '回复'}',
    body: item.text,
    emotes: item.emotes,
    actions: {
      '检查评论': (ctx) async {
        final check = await discussion.check(item);
        if (ctx.mounted) {
          await readOnTv(
            ctx,
            '发评反诈',
            item.text,
            note: check.label,
            emotes: item.emotes,
          );
        }
      },
      if (item.root != 0) '定位到楼中楼': (ctx) => openTvReply(ctx, discussion, item),
      if (item.dialog > 0 && item.root != 0)
        '查看对话': (ctx) =>
            openTvReply(ctx, discussion, item, dialog: item.dialog),
      '打开评论区': (ctx) => showDialog<void>(
        context: ctx,
        builder: (_) => TvComments(discussion: discussion),
      ),
      if (discussion.type == 1)
        '播放相关视频': (ctx) => playTvVideo(ctx, IdUtils.av2bv(discussion.oid)),
    },
  );
}

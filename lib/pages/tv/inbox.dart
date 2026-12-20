import 'dart:convert';
import 'dart:math' as math;

import 'package:PiliPlus/grpc/bilibili/app/im/v1.pb.dart' as im;
import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show Msg, MsgType;
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/grpc/im.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/pages/tv/article.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/comments.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/im_content.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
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

ShelfEntry _notice(
  String title,
  String? content,
  int? time,
  int? mid, {
  int? id,
  String? image,
  String? link,
}) {
  final video = IdUtils.videoLink(link);
  return ShelfEntry(
    title,
    id: id,
    image: tvMessageImage(image),
    avatar: true,
    info: '${tvMessageDate(time)}  ${content ?? ''}',
    body: content ?? '',
    actions: {
      if (mid != null && mid > 0) '查看主页': (ctx) => openTvMember(ctx, mid),
      if (video != null) '播放相关视频': (ctx) => playTvVideo(ctx, video),
    },
  );
}

Future<void> openTvInbox(BuildContext context, TvInbox box) {
  final state = TvShelfController();
  final owner = Accounts.main;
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
      controller: state,
      icon: Icons.mail_outline,
      load: (page) async {
        if (!owner.isLogin || !identical(owner, Accounts.main)) {
          throw StateError('账号已切换');
        }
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
                    id: m.id,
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
                    id: m.id,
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
                    id: m.id,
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
                  id: m.id,
                  info: m.timeAt ?? '',
                  body: m.content ?? '',
                ),
            ], more: advance(list.lastOrNull?.cursor, null, list.length < 20));
          case TvInbox.chats:
            final data = (await ImGrpc.sessionMain(offset: offsets)).data;
            if (!identical(owner, Accounts.main)) throw StateError('账号已切换');
            final more =
                data.paginationParams.hasMore &&
                _hasNextOffset(offsets, data.paginationParams.offsets);
            offsets = data.paginationParams.offsets;
            return ShelfBatch([
              for (final session in data.sessions)
                if (session.id.hasPrivateId() &&
                    session.id.privateId.talkerUid > Int64.ZERO)
                  _session(session, state),
            ], more: more);
        }
      },
    ),
  );
}

bool _hasNextOffset(
  PbMap<int, im.Offset>? previous,
  PbMap<int, im.Offset> next,
) {
  if (next.isEmpty) return false;
  if (previous == null || previous.length != next.length) return true;
  return next.entries.any((e) {
    final before = previous[e.key];
    return before == null ||
        before.normalOffset != e.value.normalOffset ||
        before.topOffset != e.value.topOffset;
  });
}

Future<void> _conversation(
  BuildContext context,
  int uid,
  String name, {
  required VoidCallback onChanged,
}) {
  Int64? end;
  final owner = Accounts.main;
  bool valid() => owner.isLogin && identical(owner, Accounts.main);
  final state = TvShelfController();
  var emotes = <String, TvEmote>{};
  final withdrawn = <Int64>{};
  ShelfEntry row(Msg message) {
    final mine = message.senderUid.toInt() == owner.mid;
    final hidden =
        message.msgStatus == 1 ||
        message.sysCancel ||
        withdrawn.contains(message.msgKey);
    final content = TvMessage.parse(
      message.msgType,
      message.content,
      withdrawn: hidden,
    );
    final text = content.text;
    final id = message.msgKey != Int64.ZERO
        ? message.msgKey
        : ('seq', message.msgSeqno);
    final sender = mine ? '我' : name;
    final subtitle = '$sender    ${tvMessageDate(message.timestamp.toInt())}';
    final pictures = content.photo;
    final related = <String, ShelfAction>{
      if (pictures != null) '查看图片': (ctx) => showTvPictures(ctx, [pictures]),
      if (content.bvid case final bv?)
        '播放视频': (ctx) =>
            playTvVideo(ctx, bv, title: text, cover: content.cover),
      if (content.article case final cv?)
        '查看专栏': (ctx) => openTvArticle(ctx, cv, text, null),
      if (content.live case final room?)
        '查看直播': (ctx) async => PageUtils.toLiveRoom(room),
      if (content.ep case final ep?)
        '播放番剧': (ctx) => PageUtils.viewPgc(
          epId: ep,
          current: () => ctx.mounted && ModalRoute.isCurrentOf(ctx) == true,
        ),
    };
    return ShelfEntry(
      text,
      id: id,
      info: subtitle,
      body: text,
      image: pictures ?? content.cover,
      emotes: emotes,
      verb: related.keys.firstOrNull ?? '阅读',
      open:
          related.values.firstOrNull ??
          (ctx) => readOnTv(ctx, subtitle, text, emotes: emotes),
      actions: {
        ...related,
        if (related.isNotEmpty)
          '查看消息': (ctx) => readOnTv(ctx, subtitle, text, emotes: emotes),
        if (mine && !hidden && message.msgKey != Int64.ZERO)
          '撤回私信': (ctx) async {
            if (!valid()) return;
            final done = await tvWrite(
              ctx,
              '撤回私信',
              '发给 $name\n$text',
              () => ImGrpc.sendMsg(
                senderUid: owner.mid,
                receiverId: uid,
                content: message.msgKey.toString(),
                msgType: .EN_MSG_TYPE_DRAW_BACK,
              ),
              owner: owner.mid,
            );
            if (!done || !valid()) return;
            withdrawn.add(message.msgKey);
            state.replace(id, row(message));
            onChanged();
          },
      },
    );
  }

  return openShelf(
    context,
    TvShelf(
      title: name,
      icon: Icons.forum_outlined,
      controller: state,
      tools: {
        '聊天设置': (ctx) => _chatSettings(ctx, uid, name, onChanged: onChanged),
        '发送文字私信': (ctx) async {
          if (!valid()) return;
          var draft = '';
          while (valid()) {
            if (!ctx.mounted) return;
            final value = await tvInput(
              ctx,
              '发送给 $name',
              initial: draft,
              maxLength: 500,
              validate: (s) => s.isEmpty ? '请输入消息内容' : null,
            );
            if (value == null || !ctx.mounted || !valid()) return;
            draft = value;
            if (!await tvConfirm(
              ctx,
              '向 $name 发送私信？',
              value,
              accept: '确认发送',
              note: 'UID $uid',
            )) {
              continue;
            }
            if (!ctx.mounted || !valid()) return;
            if (await tvResult(
                  () => ImGrpc.sendMsg(
                    senderUid: owner.mid,
                    receiverId: uid,
                    content: jsonEncode({'content': value}),
                  ),
                  done: '已发送',
                ) &&
                valid()) {
              onChanged();
              await state.refresh(first: true);
            }
            return;
          }
        },
        '查看主页': (ctx) => openTvMember(ctx, uid),
      },
      load: (page) async {
        if (!valid()) throw StateError('账号已切换');
        final before = page == 1 ? null : end;
        final data = (await ImGrpc.syncFetchSessionMsgs(
          talkerId: uid,
          beginSeqno: before == null ? null : Int64.ZERO,
          endSeqno: before,
        )).data;
        if (!valid()) throw StateError('账号已切换');
        if (page == 1) emotes = <String, TvEmote>{};
        for (final emotion in data.eInfos) {
          if (emotion.text.isEmpty) continue;
          final emote = TvEmote(emotion.text, [
            tvMessageImage(emotion.gifUrl),
            tvMessageImage(emotion.url),
          ], large: emotion.size > 1);
          if (emote.sources.isNotEmpty) emotes[emotion.text] = emote;
        }
        for (final m in data.messages) {
          if (m.msgType == MsgType.EN_MSG_TYPE_DRAW_BACK.value) {
            final key = int.tryParse(m.content);
            if (key != null && key != 0) withdrawn.add(Int64(key));
          }
        }
        final entries = [
          for (final m in data.messages)
            if (m.msgType != MsgType.EN_MSG_TYPE_DRAW_BACK.value) row(m),
        ];
        end = data.messages.lastOrNull?.msgSeqno;
        return ShelfBatch(
          entries,
          more:
              data.hasMore != 0 &&
              end != null &&
              end != Int64.ZERO &&
              end != before,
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
    id: info.id.toString(),
    info:
        '${tvMessageDate(info.ctime.toInt())}    ${item.root == 0 ? '评论' : '回复'}',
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
      if (discussion.type == 1 &&
          discussion.oid > 0 &&
          discussion.oid < IdUtils.MAX_AID)
        '播放相关视频': (ctx) => playTvVideo(ctx, IdUtils.av2bv(discussion.oid)),
    },
  );
}

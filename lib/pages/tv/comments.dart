import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/pages/tv/composer.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/models_new/reply/reply.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/tv/account.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/comment_card.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/comment_service.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openTvReply(
  BuildContext context,
  TvDiscussion discussion,
  TvComment reply, {
  TvComment? root,
  int? dialog,
}) {
  final parent =
      root ??
      (reply.root == 0
          ? reply
          : TvComment(
              id: reply.root,
              root: 0,
              author: 0,
              name: '楼主',
              text: '',
            ));
  return showDialog<void>(
    context: context,
    builder: (_) => TvComments(
      discussion: discussion,
      thread: parent,
      focusId: reply.root == 0 ? null : reply.id,
      dialog: dialog,
    ),
  );
}

class TvComments extends StatefulWidget {
  static const double panelWidth = 562;
  const TvComments({
    super.key,
    required this.discussion,
    this.thread,
    this.focusId,
    this.dialog,
  });
  final int? focusId, dialog;
  final TvDiscussion discussion;
  final TvComment? thread;

  @override
  State<TvComments> createState() => _TvCommentsState();
}

class _TvCommentsState extends State<TvComments> {
  final _tops = <double>[0];
  void _revealComment() {
    if (row < 0 || row >= items.length) return;
    while (_tops.length <= row) {
      _tops.add(_tops.last + TvCommentCard.extentFor(items[_tops.length - 1]));
    }
    revealRow(
      scroll,
      0,
      TvCommentCard.extentFor(items[row]),
      start: _tops[row],
    );
  }

  int lastRow = 0;
  final scroll = ScrollController();
  final items = <TvComment>[];
  int sort = 1, tab = 1, row = -1, page = 1, generation = 0;
  final _seenOffsets = <String>{};
  String offset = '';
  String? error;
  bool loading = false, more = true, pending = false, disabled = false;
  TvDiscussion get discussion => widget.discussion;
  TvComment? root;
  late int? focusId = widget.focusId;
  bool useHttp = false;
  bool get dialogue => widget.dialog != null;
  TvComment? get thread => root ?? widget.thread;
  bool get mine => thread == null && sort == 3;
  List<String> get tabs => thread == null
      ? [
          '发表评论',
          ReplySortType.hot.descShort,
          ReplySortType.time.descShort,
          '评论记录',
        ]
      : dialogue
      ? ['回复楼主', '对话列表', '查看原评']
      : [
          '回复楼主',
          ReplySortType.hot.descShort,
          ReplySortType.time.descShort,
          '查看原评',
        ];

  @override
  void initState() {
    super.initState();
    discussion.deleted.addListener(_removeDeleted);
    _load(first: true);
  }

  @override
  void dispose() {
    discussion.deleted.removeListener(_removeDeleted);
    scroll.dispose();
    super.dispose();
  }

  void _removeDeleted() {
    final removed = discussion.deleted.value;
    if (!mounted || removed == null) return;
    setState(() {
      _tops.length = 1;
      final selected = row >= 0 ? items[row].id : null;
      items.removeWhere(
        (item) => item.id == removed.id || item.root == removed.id,
      );
      if (removed.root != 0) {
        final parent = items.indexWhere((item) => item.id == removed.root);
        if (parent >= 0) items[parent] = items[parent].withoutReply(removed.id);
        if (thread?.id == removed.root) root = thread!.withoutReply(removed.id);
      }
      if (selected != null) {
        final index = items.indexWhere((item) => item.id == selected);
        row = index < 0 ? row.clamp(-1, items.length - 1) : index;
        lastRow = row < 0 ? 0 : row;
      }
    });
    if (items.isEmpty && more && thread?.id != removed.id) _load(first: true);
  }

  Future<List<TvComment>> _fetch(bool login, bool Function() active) async {
    final batch = <TvComment>[];
    if (mine) {
      batch.addAll(discussion.mine());
      more = false;
    } else if (thread case final parent?) {
      if (!useHttp) {
        try {
          final data = await discussion.replies(
            root: parent.thread,
            dialog: widget.dialog,
            focus: page == 1 && !dialogue ? focusId : null,
            latest: sort == 2,
            offset: offset,
          );
          if (!active()) return const [];
          root = data.parent ?? root;
          disabled = data.disabled;
          batch.addAll(data.items);
          more = data.next.isNotEmpty && _seenOffsets.add(data.next);
          offset = data.next;
        } catch (_) {
          if (!active()) return const [];
          if (dialogue || page != 1 || sort != 1) rethrow;
          useHttp = true;
        }
      }
      if (useHttp) {
        final data = (await ReplyHttp.replyReplyList(
          isLogin: login,
          oid: discussion.oid,
          type: discussion.type,
          root: parent.thread,
          pageNum: page,
        )).data;
        if (!active()) return const [];
        disabled = data.control?.inputDisable ?? disabled;
        final floor = data.root;
        if (floor != null && floor.rpid == parent.thread) {
          root = TvComment(
            id: parent.thread,
            root: 0,
            author: floor.mid ?? parent.author,
            name: floor.member?.uname ?? parent.name,
            text: floor.content?.message == null
                ? parent.text
                : tvHttpComment(floor.content!.message!),
            pinned: parent.pinned,
            upLiked: floor.upAction?.like ?? parent.upLiked,
            liked: floor.action == null ? parent.liked : floor.action == 1,
            disliked: floor.action == null
                ? parent.disliked
                : floor.action == 2,
            emotes: floor.content?.emotes == null
                ? parent.emotes
                : tvReplyEmotes(floor.content?.emotes),
            avatar: floor.member?.avatar ?? parent.avatar,
            time: floor.ctime ?? parent.time,
            likes: floor.like ?? parent.likes,
            children: floor.rcount ?? floor.count ?? parent.children,
            pictures: floor.content?.pictures == null
                ? parent.pictures
                : [
                    for (final pic in floor.content!.pictures!)
                      ?tvMediaUrl(pic.imgSrc),
                  ],
          );
        }
        for (final item in data.replies ?? []) {
          if (TvDiscussion.display(item)) {
            batch.add(TvDiscussion.fromItem(item));
          }
        }
        final count = data.page?.count, size = data.page?.size ?? 20;
        more = count == null
            ? (data.replies?.length ?? 0) >= size
            : size > 0 && size * page < count;
      }
    } else {
      final data = (await ReplyHttp.replyList(
        isLogin: login,
        oid: discussion.oid,
        type: discussion.type,
        nextOffset: offset,
        page: page,
        sort: sort == 1 ? 1 : 0,
      )).data;
      if (!active()) return const [];
      disabled = data.control?.inputDisable ?? disabled;
      final next = data.cursor?.paginationReply?.nextOffset ?? '';
      more = login
          ? (data.replies?.length ?? 0) >= 20
          : data.cursor?.isEnd != true &&
                next.isNotEmpty &&
                _seenOffsets.add(next);
      offset = next;
      final pinned = data.top?.upper;
      if (page == 1 && pinned?.rpid != null) {
        final model = ReplyItemModel(
          rpid: pinned!.rpid,
          root: pinned.root,
          mid: pinned.mid,
          content: pinned.content,
          member: pinned.member,
          action: pinned.action,
          ctime: pinned.ctime,
          like: pinned.like,
          count: pinned.count,
          rcount: pinned.rcount,
          replies: pinned.replies,
          upAction: pinned.upAction,
        );
        if (TvDiscussion.display(model)) {
          batch.add(TvDiscussion.fromItem(model, pinned: true));
        }
      }
      for (final item in [...?data.topReplies, ...?data.replies]) {
        if (TvDiscussion.display(item)) {
          batch.add(
            TvDiscussion.fromItem(
              item,
              pinned:
                  item.rpid == data.top?.upper?.rpid ||
                  data.topReplies?.any((v) => v.rpid == item.rpid) == true,
            ),
          );
        }
      }
    }
    return batch;
  }

  Future<void> _load({bool first = false}) async {
    if (loading || !more) return;
    final current = generation;
    final owner = Accounts.main;
    final login = owner.isLogin;
    bool active() =>
        mounted &&
        generation == current &&
        identical(Accounts.main, owner) &&
        owner.isLogin == login;
    setState(() {
      error = null;
      loading = true;
    });
    try {
      final seen = items.map((e) => e.id).toSet();
      // A filtered or duplicate-only page is not necessarily the last page.
      // Cap automatic lookahead so a bad cursor cannot spin on a slow TV.
      for (var attempt = 0; attempt < 3; attempt++) {
        final batch = await _fetch(login, active);
        if (!active()) return;
        final before = items.length;
        items.addAll(batch.where((item) => item.id > 0 && seen.add(item.id)));
        page++;
        if (!more ||
            items.length > before &&
                (focusId == null || seen.contains(focusId))) {
          break;
        }
      }
      if (first && tab == sort) {
        final position = tvReplyFocus(items, focusId);
        if (position < 0 && focusId != null && !dialogue) {
          SmartDialog.showToast('当前结果中未找到指定回复');
        }
        row = position < 0 && items.isNotEmpty ? 0 : position;
        if (position > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && generation == current && row == position) {
              _revealComment();
            }
          });
        }
      }
      focusId = null;
    } catch (_) {
      if (active()) {
        if (!dialogue &&
            sort == 1 &&
            page == 1 &&
            thread?.previews.isNotEmpty == true) {
          items.addAll(thread!.previews);
          row = first ? 0 : -1;
          more = false;
          error = '仅显示已有回复，按菜单键重新加载';
        } else {
          error = '加载失败，按菜单键重试';
        }
      }
    } finally {
      if (mounted && generation == current) {
        if (!active()) {
          _reload(sort, enter: first);
        } else {
          setState(() => loading = false);
        }
      }
    }
  }

  void _reload(int next, {bool enter = false}) {
    generation++;
    disabled = false;
    useHttp = false;
    sort = tab = next;
    items.clear();
    _tops.length = 1;
    lastRow = 0;
    _seenOffsets.clear();
    offset = '';
    row = -1;
    page = 1;
    loading = false;
    more = true;
    if (scroll.hasClients) scroll.jumpTo(0);
    _load(first: enter);
  }

  Future<int?> _reader(
    String title,
    String message,
    List<String> actions, {
    String? note,
    List<String> photos = const [],
    Map<String, TvEmote> emotes = const {},
  }) => showDialog<int>(
    context: context,
    builder: (_) => TvCommentReader(
      title: title,
      content: message,
      emotes: emotes,
      actions: actions,
      note: note,
      attachment: photos.isEmpty ? null : TvPictureStrip(photos),
    ),
  );

  void _openComment(TvComment item) {
    if (pending) return;
    if (thread == null && item.opensThread) {
      openTvReply(context, discussion, item);
    } else {
      _write(item);
    }
  }

  Future<void> _readFull(TvComment item) async {
    final reply = item.root == 0 && (thread != null || item.hasReplies)
        ? '回复楼主'
        : '回复';
    final actions = [if (item.pictures.isNotEmpty) '查看图片', reply, '返回'];
    final note = [
      if (item.time != null && item.time! > 0)
        DateFormatUtils.dateFormat(item.time),
      '${item.likes} 赞',
      if (item.hasReplies) '${item.children} 回复',
      if (item.pictures.isNotEmpty) '${item.pictures.length} 张图片',
    ].join('   ·   ');
    final result = await _reader(
      item.name,
      item.text,
      actions,
      note: note,
      photos: item.pictures,
      emotes: item.emotes,
    );
    if (!mounted || result == null) return;
    if (actions[result] == reply) return _write(item);
    if (actions[result] == '查看图片') await showTvPictures(context, item.pictures);
  }

  Future<void> _actions(TvComment item) async {
    if (pending) return;
    final session = Accounts.mainSession;
    final account = Accounts.main.isLogin ? Accounts.main.mid : 0;
    bool active() =>
        Accounts.mainSession == session &&
        (Accounts.main.isLogin ? Accounts.main.mid : 0) == account;
    final owner = account > 0 && account == item.author;
    final canPin =
        account > 0 &&
        discussion.upMid == account &&
        !mine &&
        thread == null &&
        item.root == 0;
    final pin = item.pinned ? '取消置顶' : '置顶评论';
    final negative = item.disliked ? '取消点踩' : '点踩';
    final actions = item.actions(
      account: account,
      history: mine,
      inThread: thread != null,
      dialogue: dialogue,
      upMid: discussion.upMid,
    );
    final result = await chooseTv(
      context,
      '${item.name} · ${item.root == 0 ? "评论" : "回复"}',
      actions,
    );
    if (!mounted || result == null) return;
    if (!active()) return;
    final action = actions[result];
    if (action == '举报评论') {
      await tvReport(
        context,
        target: item.text,
        rpid: item.id,
        oid: discussion.oid,
        type: discussion.type,
      );
      return;
    }
    if (action == '查看全文') {
      await _readFull(item);
    } else if (action == '进入楼中楼') {
      await openTvReply(context, discussion, item);
    } else if (action == '定位回复') {
      final labels = [
        for (final p in item.previews) '${p.name}  ·  ${tvReplyText(p)}',
      ];
      final i = await chooseTv(
        context,
        '定位到楼中楼',
        labels,
        label: (index, style) => TvEmoteText(
          labels[index],
          emotes: item.previews[index].emotes,
          maxLines: 2,
          style: style,
        ),
      );
      if (mounted && i != null) {
        await openTvReply(context, discussion, item.previews[i], root: item);
      }
    } else if (action == '定位到楼中楼') {
      await openTvReply(context, discussion, item, root: thread);
    } else if (action == '查看对话') {
      await openTvReply(
        context,
        discussion,
        item,
        root: thread,
        dialog: item.dialog,
      );
    } else if (action == '查看图片') {
      await showTvPictures(context, item.pictures);
    } else if (action == '查看主页') {
      await openTvMember(context, item.author);
    } else if (action == '检查评论可见性' && owner) {
      setState(() => pending = true);
      final result = await discussion.check(item);
      if (!mounted) return;
      setState(() => pending = false);
      if (!active()) return;
      await _reader(
        '发评反诈',
        item.text,
        ['关闭'],
        note: result.label,
        emotes: item.emotes,
      );
    } else {
      if (!Accounts.main.isLogin) {
        await _login();
        if (mounted) _reload(sort, enter: true);
        return;
      }
      if (!active()) return;
      final disliking = action == negative;
      final pinning = action == pin;
      if (pinning &&
          (!canPin ||
              await _reader(pin, item.text, [
                    '返回',
                    '确认$pin',
                  ], emotes: item.emotes) !=
                  1 ||
              !mounted ||
              !active())) {
        return;
      }
      final deleting = action == '删除评论';
      if (deleting) {
        if (!owner ||
            await _reader('删除后无法恢复', item.text, [
                  '保留',
                  '确认删除',
                ], emotes: item.emotes) !=
                1 ||
            !mounted ||
            !active()) {
          return;
        }
      }
      setState(() => pending = true);
      try {
        final res = deleting
            ? await VideoHttp.replyDel(
                type: discussion.type,
                oid: discussion.oid,
                rpid: item.id,
              )
            : pinning
            ? await ReplyHttp.replyTop(
                type: discussion.type,
                oid: discussion.oid,
                rpid: item.id,
                isUpTop: item.pinned,
              )
            : disliking
            ? await ReplyHttp.hateReply(
                type: discussion.type,
                oid: discussion.oid,
                rpid: item.id,
                action: item.disliked ? 0 : 1,
              )
            : await ReplyHttp.likeReply(
                type: discussion.type,
                oid: discussion.oid,
                rpid: item.id,
                action: item.liked ? 0 : 1,
              );
        if (!mounted || !active()) return;
        if (!res.isSuccess) {
          await res.toast();
        } else if (deleting || pinning) {
          SmartDialog.showToast(deleting ? '评论已删除' : '$pin完成');
          if (deleting) {
            discussion.deleted.value = item;
            if (item.id == thread?.id) Navigator.pop(context);
          } else {
            _reload(sort, enter: true);
          }
        } else {
          final i = items.indexWhere((e) => e.id == item.id);
          final updated = disliking
              ? item.withDislike(!item.disliked)
              : item.withLike(!item.liked);
          if (i >= 0) items[i] = updated;
          if (item.id == thread?.id) root = updated;
          SmartDialog.showToast(
            disliking
                ? (item.disliked ? '已取消点踩' : '已点踩')
                : (item.liked ? '已取消点赞' : '已点赞'),
          );
        }
      } catch (_) {
        SmartDialog.showToast('操作结果未确认，请刷新评论区');
      } finally {
        if (mounted) setState(() => pending = false);
      }
    }
  }

  Future<void> _login() async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const TvLogin()));
  }

  Future<void> _write(TvComment? target) async {
    if (disabled) {
      SmartDialog.showToast('当前评论区暂不允许发言');
      return;
    }
    final prefix = target?.prefix ?? '';
    final title = target == null ? '发表评论' : '回复 @${target.name}';
    String draft = '';
    final composer = TvComposer();
    bool edit = true;
    while (mounted) {
      if (edit) {
        final text = await showDialog<String>(
          context: context,
          barrierColor: thread == null ? Colors.black54 : Colors.black12,
          builder: (_) => TvDraft(
            besideThread: thread != null,
            title: title,
            initial: draft,
            insert: composer.insert,
            emotes: composer.emotes,
            limit: (1000 - prefix.characters.length).clamp(1, 1000),
          ),
        );
        if (!mounted || text == null) return;
        draft = text;
      }
      final session = Accounts.mainSession;
      final loggedIn = Accounts.main.isLogin;
      final mid = Accounts.main.mid;
      final message = '$prefix$draft';
      final choice = await _reader(
        '预览 · $title',
        message,
        ['继续编辑', loggedIn ? '确认发送' : '登录后发送', '取消'],
        emotes: composer.emotes,
        note: loggedIn
            ? '将以 ${Pref.userInfoCache?.mid == mid ? Pref.userInfoCache?.uname ?? mid : mid} 的身份公开发布'
            : '尚未登录，登录后需再次确认',
      );
      if (!mounted || choice == 2) return;
      edit = choice == null || choice == 0;
      if (edit) continue;
      if (!loggedIn) {
        await _login();
        continue;
      }
      if (session != Accounts.mainSession ||
          !Accounts.main.isLogin ||
          Accounts.main.mid != mid) {
        continue;
      }
      if (disabled) {
        SmartDialog.showToast('当前评论区暂不允许发言');
        return;
      }
      setState(() => pending = true);
      bool success = false;
      try {
        success = await discussion.post(
          message,
          target,
          at: composer.mentions(message),
        );
      } catch (_) {
        SmartDialog.showToast('发送结果未知，请先查看评论区，避免重复发送');
      } finally {
        if (mounted) setState(() => pending = false);
      }
      if (!mounted || session != Accounts.mainSession) return;
      if (success) {
        if (thread != null && !dialogue) focusId = discussion.lastSentId;
        _reload(
          mine
              ? 3
              : thread == null
              ? 2
              : sort,
          enter: true,
        );
        return;
      }
      edit = true;
    }
  }

  void _tab(int next, {bool enter = false}) {
    if (pending) return;
    setState(() {
      if (row >= 0) lastRow = row;
      tab = next;
      row = -1;
    });
    // Moving across tabs should not clear the list or issue requests.
    if (!enter) return;
    if (thread != null && next == tabs.length - 1) {
      _readFull(thread!);
    } else if (next == 0) {
      _write(thread);
    } else if (next != sort || error != null) {
      _reload(next, enter: true);
    } else if (items.isNotEmpty) {
      _select(lastRow.clamp(0, items.length - 1));
    } else if (more && !loading) {
      _load(first: true);
    } else if (mine && !Accounts.main.isLogin) {
      _login().then((_) {
        if (mounted) _reload(3, enter: true);
      });
    }
  }

  void _right(TvComment item) {
    if (thread == null && item.opensThread) {
      openTvReply(context, discussion, item);
    } else if (item.pictures.isNotEmpty) {
      showTvPictures(context, item.pictures);
    } else if (!dialogue && item.dialog > 0 && item.root != 0) {
      openTvReply(context, discussion, item, root: thread, dialog: item.dialog);
    } else {
      _readFull(item);
    }
  }

  void _select(int index) {
    setState(() {
      row = index;
      if (index >= 0) lastRow = index;
      tab = sort;
    });
    if (index >= 0) {
      _revealComment();
      if (row + 3 >= items.length && error == null) _load();
    }
  }

  void _key(TvKey key) {
    if (key == TvKey.back) {
      Navigator.pop(context);
      return;
    }
    if (pending) return;
    if (key == TvKey.menu) {
      if (row >= 0) focusId = items[row].id;
      _reload(sort, enter: true);
    } else if (row == -1) {
      if (key == TvKey.left || key == TvKey.right) {
        _tab((tab + (key == TvKey.left ? -1 : 1)).clamp(0, tabs.length - 1));
      } else if (key == TvKey.ok) {
        _tab(tab, enter: true);
      } else if (key == TvKey.down) {
        _tab(
          tab == 0 || thread != null && tab == tabs.length - 1 ? sort : tab,
          enter: true,
        );
      }
    } else if (key == TvKey.previous || key == TvKey.next) {
      final pageSize = scroll.hasClients
          ? (scroll.position.viewportDimension /
                    TvCommentCard.extentFor(items[row]))
                .floor()
                .clamp(1, 10)
          : 2;
      _select(
        (row + (key == TvKey.previous ? -pageSize : pageSize)).clamp(
          0,
          items.length - 1,
        ),
      );
    } else if (key == TvKey.up) {
      _select(row - 1);
    } else if (key == TvKey.down) {
      if (row + 1 < items.length) {
        _select(row + 1);
      } else {
        _load();
      }
    } else if (key == TvKey.left) {
      _tab(sort);
    } else if (key == TvKey.right) {
      _right(items[row]);
    } else if (key == TvKey.ok) {
      _openComment(items[row]);
    }
  }

  String get _empty {
    if (error != null) return error!;
    if (more && !loading) return '暂无可显示的评论，按确认继续加载';
    if (mine) {
      return Accounts.main.isLogin ? '本机暂无此视频的发评记录' : '按确认登录后查看本机发评记录';
    }
    return thread == null ? '还没有评论' : '还没有回复';
  }

  @override
  Widget build(BuildContext context) {
    final preview = loading && items.isEmpty && !dialogue && sort == 1
        ? thread?.previews ?? const <TvComment>[]
        : const <TvComment>[];
    return Remote(
      onKey: _key,
      onHold: pending
          ? null
          : row >= 0
          ? () => _actions(items[row])
          : thread != null && (tab == 0 || tab == tabs.length - 1)
          ? () => _actions(thread!)
          : null,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: TvComments.panelWidth,
            decoration: tvPanel(context),
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  thread == null
                      ? '评论区'
                      : dialogue
                      ? '对话列表'
                      : '楼中楼 · ${thread!.name}',
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 13),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      for (final (i, label) in tabs.indexed)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: TvButton(
                            label,
                            icon: i == 0 ? Icons.edit_outlined : null,
                            focused: row == -1 && tab == i,
                            selected: sort == i,
                            onTap: () => _tab(i, enter: true),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (thread case final parent?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: GestureDetector(
                      onTap: () => _readFull(parent),
                      onLongPress: () => _actions(parent),
                      child: Row(
                        children: [
                          Expanded(
                            child: TvEmoteText(
                              tvReplyText(parent),
                              emotes: parent.emotes,
                              maxLines: 2,
                              style: const TextStyle(color: soft, fontSize: 14),
                            ),
                          ),
                          if (parent.pictures.isNotEmpty)
                            GestureDetector(
                              onTap: () =>
                                  showTvPictures(context, parent.pictures),
                              child: SizedBox.square(
                                dimension: 44,
                                child: TvPicture(
                                  parent.pictures.first,
                                  thumbnail: true,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                SizedBox(
                  height: 2,
                  child: pending || loading
                      ? LinearProgressIndicator(color: tvAccent(context))
                      : null,
                ),
                Expanded(
                  child: preview.isNotEmpty
                      ? ListView.builder(
                          itemExtentBuilder: (i, _) => i < preview.length
                              ? TvCommentCard.extentFor(preview[i])
                              : null,
                          itemCount: preview.length,
                          itemBuilder: (_, i) => TvCommentCard(
                            item: preview[i],
                            focused: false,
                            owner:
                                Accounts.main.isLogin &&
                                Accounts.main.mid == preview[i].author,
                            up: preview[i].author == discussion.upMid,
                            time: DateFormatUtils.dateFormat(preview[i].time),
                            onOpen: null,
                            onPhoto: null,
                            onThread: null,
                          ),
                        )
                      : items.isEmpty
                      ? Center(
                          child: Text(
                            loading ? '正在加载…' : _empty,
                            style: const TextStyle(color: soft),
                          ),
                        )
                      : ListView.builder(
                          controller: scroll,
                          itemExtentBuilder: (i, _) => i < items.length
                              ? TvCommentCard.extentFor(items[i])
                              : null,
                          itemCount: items.length,
                          itemBuilder: (_, i) => _row(i),
                        ),
                ),
                const SizedBox(height: 10),
                Text(
                  error ??
                      (row < 0
                          ? '← → 选择栏目     确认 打开     ↓ 浏览评论     返回 关闭'
                          : thread == null && items[row].opensThread
                          ? '确认 查看楼中楼    长按 操作    ← 栏目    菜单 刷新'
                          : '确认 回复    长按 操作    → ${_rightHint(items[row])}    ← 栏目    菜单 刷新'),
                  style: const TextStyle(color: soft, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _rightHint(TvComment item) {
    if (thread == null && item.opensThread) return '楼中楼';
    if (item.pictures.isNotEmpty) return '查看图片';
    if (!dialogue && item.dialog > 0 && item.root != 0) return '查看对话';
    return '全文';
  }

  Widget _row(int i) {
    final item = items[i];
    return TvCommentCard(
      key: ValueKey(item.id),
      item: item,
      focused: row == i,
      owner: Accounts.main.isLogin && item.author == Accounts.main.mid,
      up: item.author == discussion.upMid,
      time: mine ? '本机记录' : DateFormatUtils.dateFormat(item.time),
      onOpen: pending
          ? null
          : () {
              _select(i);
              _openComment(item);
            },
      onHold: pending
          ? null
          : () {
              _select(i);
              _actions(item);
            },
      onPhoto: pending || item.pictures.isEmpty
          ? null
          : () {
              _select(i);
              showTvPictures(context, item.pictures);
            },
      onThread: pending || thread != null
          ? null
          : () {
              _select(i);
              openTvReply(context, discussion, item);
            },
    );
  }
}

import 'package:PiliPlus/pages/tv/social.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/pages/tv/composer.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/tv/account.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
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
  static const extent = 100.0;
  final scroll = ScrollController();
  final items = <TvComment>[];
  int sort = 1, tab = 1, row = -1, page = 1, generation = 0;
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
      ? ['回复楼主', '对话列表']
      : ['回复楼主', ReplySortType.hot.descShort, ReplySortType.time.descShort];

  @override
  void initState() {
    super.initState();
    _load(first: true);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool first = false}) async {
    if (loading || !more) return;
    final current = generation;
    final login = Accounts.main.isLogin;
    setState(() {
      error = null;
      loading = true;
    });
    try {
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
            if (!mounted || generation != current) return;
            root = data.parent ?? root;
            disabled = data.disabled;
            batch.addAll(data.items);
            more = data.next.isNotEmpty && data.next != offset;
            offset = data.next;
          } catch (_) {
            if (!mounted || generation != current) return;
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
          if (!mounted || generation != current) return;
          disabled = data.control?.inputDisable == true;
          final floor = data.root;
          if (floor != null && floor.rpid == parent.thread) {
            root = TvComment(
              id: parent.thread,
              root: 0,
              author: floor.mid ?? parent.author,
              name: floor.member?.uname ?? parent.name,
              text: floor.content?.message ?? parent.text,
            );
          }
          for (final item in data.replies ?? []) {
            if (TvDiscussion.display(item)) {
              batch.add(TvDiscussion.fromItem(item));
            }
          }
          more = (data.page?.size ?? 20) * page < (data.page?.count ?? 0);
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
        if (!mounted || generation != current) return;
        disabled = data.control?.inputDisable == true;
        final next = data.cursor?.paginationReply?.nextOffset ?? '';
        more = login
            ? (data.replies?.length ?? 0) >= 20
            : data.cursor?.isEnd != true && next.isNotEmpty && next != offset;
        offset = next;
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
      final seen = items.map((e) => e.id).toSet();
      final before = items.length;
      items.addAll(batch.where((item) => seen.add(item.id)));
      more &= items.length > before;
      page++;
      if (first && tab != 0) {
        final position = tvReplyFocus(items, focusId);
        if (position < 0 && focusId != null && !dialogue) {
          SmartDialog.showToast('当前结果中未找到指定回复');
        }
        row = position < 0 && items.isNotEmpty ? 0 : position;
        if (position > 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && generation == current && row == position) {
              revealRow(scroll, row, extent);
            }
          });
        }
      }
      focusId = null;
    } catch (_) {
      if (generation == current) error = '加载失败，按菜单键重试';
    } finally {
      if (mounted && generation == current) setState(() => loading = false);
    }
  }

  void _reload(int next, {bool enter = false}) {
    generation++;
    useHttp = false;
    sort = tab = next;
    items.clear();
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
  }) => showDialog<int>(
    context: context,
    builder: (_) => TvCommentReader(
      title: title,
      content: message,
      actions: actions,
      note: note,
    ),
  );

  Future<void> _open(TvComment item) async {
    final owner = Accounts.main.isLogin && item.author == Accounts.main.mid;
    final sub = thread == null && item.root == 0;
    final account = Accounts.main.mid;
    final canPin =
        sub &&
        !mine &&
        Accounts.main.isLogin &&
        account > 0 &&
        discussion.upMid == account;
    final pin = item.pinned ? '取消置顶' : '置顶评论';
    final negative = item.disliked ? '取消点踩' : '点踩';
    final actions = [
      '回复',
      if (sub) '查看回复',
      if (sub && item.previews.isNotEmpty) '定位回复',
      if (item.root != 0 && (mine || dialogue)) '定位到楼中楼',
      if (!dialogue && item.root != 0 && item.dialog > 0) '查看对话',
      if (item.pictures.isNotEmpty) '查看图片',
      if (owner) '检查评论',
      if (!mine) item.liked ? '取消点赞' : '点赞',
      if (!mine) negative,
      if (canPin) pin,
      if (item.author > 0) '查看主页',
      if (owner) '删除评论',
      if (!owner) '举报评论',
    ];
    final result = await _reader(
      item.name,
      tvReplyText(item),
      actions,
      note:
          '${item.likes} 赞   ·   ${item.children} 回复${item.pictures.isNotEmpty ? "   ·   ${item.pictures.length} 张图片" : ""}',
    );
    if (!mounted || result == null) return;
    if (actions[result] == '举报评论') {
      await tvReport(
        context,
        target: item.text,
        rpid: item.id,
        oid: discussion.oid,
        type: discussion.type,
      );
      return;
    }
    if (result == 0) {
      await _write(item);
    } else if (sub && result == 1) {
      await showDialog<void>(
        context: context,
        builder: (_) => TvComments(discussion: discussion, thread: item),
      );
    } else if (actions[result] == '定位回复') {
      final i = await chooseTv(context, '定位到楼中楼', [
        for (final p in item.previews) '${p.name}  ·  ${tvReplyText(p)}',
      ]);
      if (mounted && i != null) {
        await openTvReply(context, discussion, item.previews[i], root: item);
      }
    } else if (actions[result] == '定位到楼中楼') {
      await openTvReply(context, discussion, item, root: thread);
    } else if (actions[result] == '查看对话') {
      await openTvReply(
        context,
        discussion,
        item,
        root: thread,
        dialog: item.dialog,
      );
    } else if (actions[result] == '查看图片') {
      await showTvPictures(context, item.pictures);
    } else if (actions[result] == '查看主页') {
      await openTvMember(context, item.author);
    } else if (actions[result] == '检查评论' && owner) {
      setState(() => pending = true);
      final result = await discussion.check(item);
      if (!mounted) return;
      setState(() => pending = false);
      await _reader('发评反诈', item.text, ['关闭'], note: result.label);
    } else {
      if (!Accounts.main.isLogin) {
        await _login();
        if (mounted) _reload(sort, enter: true);
        return;
      }
      if (account != Accounts.main.mid) return;
      final disliking = actions[result] == negative;
      final pinning = actions[result] == pin;
      if (pinning &&
          (!canPin ||
              await _reader(pin, item.text, ['返回', '确认$pin']) != 1 ||
              !mounted ||
              Accounts.main.mid != account)) {
        return;
      }
      final deleting = actions[result] == '删除评论';
      if (deleting) {
        if (!owner ||
            await _reader('删除后无法恢复', item.text, ['保留', '确认删除']) != 1 ||
            !mounted ||
            Accounts.main.mid != item.author) {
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
        if (!mounted) return;
        if (!res.isSuccess) {
          await res.toast();
        } else if (deleting || pinning) {
          SmartDialog.showToast(deleting ? '评论已删除' : '$pin完成');
          _reload(sort, enter: true);
        } else {
          final i = items.indexWhere((e) => e.id == item.id);
          if (i >= 0) {
            items[i] = disliking
                ? item.withDislike(!item.disliked)
                : item.withLike(!item.liked);
          }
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
          builder: (_) => TvDraft(
            title: title,
            initial: draft,
            insert: composer.insert,
            limit: 1000 - prefix.length,
          ),
        );
        if (!mounted || text == null) return;
        draft = text;
      }
      final loggedIn = Accounts.main.isLogin;
      final mid = Accounts.main.mid;
      final message = '$prefix$draft';
      final choice = await _reader(
        '预览 · $title',
        message,
        ['继续编辑', loggedIn ? '确认发送' : '登录后发送', '取消'],
        note: loggedIn
            ? '将以 ${Pref.userInfoCache?.uname ?? mid} 的身份公开发布'
            : '尚未登录，登录后需再次确认',
      );
      if (!mounted || choice == null || choice == 2) return;
      edit = choice == 0;
      if (edit) continue;
      if (!loggedIn) {
        await _login();
        continue;
      }
      if (!Accounts.main.isLogin || Accounts.main.mid != mid) continue;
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
      if (!mounted) return;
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
      tab = next;
      row = -1;
    });
    if (next == 0) {
      if (enter) _write(thread);
    } else if (next != sort || error != null) {
      _reload(next, enter: enter);
    } else if (enter && items.isNotEmpty) {
      _select(0);
    } else if (enter && mine && !Accounts.main.isLogin) {
      _login().then((_) {
        if (mounted) _reload(3, enter: true);
      });
    }
  }

  void _select(int index) {
    setState(() {
      row = index;
      tab = sort;
    });
    if (index >= 0) {
      revealRow(scroll, row, extent);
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
      _reload(sort, enter: true);
    } else if (row == -1) {
      if (key == TvKey.left || key == TvKey.right) {
        _tab((tab + (key == TvKey.left ? -1 : 1)).clamp(0, tabs.length - 1));
      } else if (key == TvKey.ok) {
        _tab(tab, enter: true);
      } else if (key == TvKey.down && items.isNotEmpty) {
        _select(0);
      }
    } else if (key == TvKey.up) {
      _select(row - 1);
    } else if (key == TvKey.down) {
      if (row + 1 < items.length) {
        _select(row + 1);
      } else {
        _load();
      }
    } else if (key == TvKey.left) {
      _tab(0);
    } else if (key == TvKey.right || key == TvKey.ok) {
      _open(items[row]);
    }
  }

  String get _empty {
    if (error != null) return error!;
    if (mine) {
      return Accounts.main.isLogin ? '本机暂无此视频的发评记录' : '按确认登录后查看本机发评记录';
    }
    return thread == null ? '还没有评论' : '还没有回复';
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: TvStage(
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: 514,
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
              Row(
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
              const SizedBox(height: 10),
              if (thread case final parent?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    tvReplyText(parent),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: soft, fontSize: 14),
                  ),
                ),
              SizedBox(
                height: 2,
                child: pending || loading
                    ? LinearProgressIndicator(color: tvAccent(context))
                    : null,
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          loading ? '正在加载…' : _empty,
                          style: const TextStyle(color: soft),
                        ),
                      )
                    : ListView.builder(
                        controller: scroll,
                        itemExtent: extent,
                        itemCount: items.length,
                        itemBuilder: (_, i) => _row(i),
                      ),
              ),
              const SizedBox(height: 10),
              Text(
                error ??
                    (row < 0
                        ? '← → 选择     ↓ 浏览评论     确认 打开     返回 关闭'
                        : '↑ ↓ 浏览     左键 发表评论     确认 全文及回复     菜单 刷新'),
                style: const TextStyle(color: soft, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _row(int i) {
    final v = items[i];
    final focused = row == i;
    final owner = Accounts.main.isLogin && v.author == Accounts.main.mid;
    return GestureDetector(
      onTap: pending
          ? null
          : () {
              _select(i);
              _open(v);
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: focused
              ? tvAccent(context)
              : Colors.white.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${v.pinned ? "置顶 · " : ""}${owner ? "我 · " : ""}${v.name}',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: focused ? ink : tvAccent(context),
                    ),
                  ),
                ),
                Text(
                  mine
                      ? '本机记录 · 可复查'
                      : '${v.liked
                            ? "已赞 · "
                            : v.disliked
                            ? "已踩 · "
                            : ""}${v.likes} 赞   ${v.children} 回复',
                  style: TextStyle(color: focused ? ink : soft, fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              '${v.pictures.isNotEmpty && v.text.isNotEmpty ? "[图] " : ""}${tvReplyText(v)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: focused ? ink : Colors.white,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

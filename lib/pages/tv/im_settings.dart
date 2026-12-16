part of 'inbox.dart';

Future<void> tvMsgSettings(
  BuildContext context, [
  im.IMSettingType type = im.IMSettingType.SETTING_TYPE_NEED_ALL,
]) => tvGuard(() async {
  final owner = Accounts.main.mid;
  var focus = 0;
  while (context.mounted && Accounts.main.mid == owner) {
    final data = (await ImGrpc.getImSettings(type: type)).data;
    final items =
        data.settings.entries
            .where(
              (e) =>
                  e.value.hasSwitch_1() ||
                  e.value.hasSelect() ||
                  e.value.hasRedirect(),
            )
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    if (!context.mounted) return;
    if (items.isEmpty) {
      SmartDialog.showToast('暂无可调整的设置');
      return;
    }
    String name(im.Setting s) => s.hasSwitch_1()
        ? '${s.switch_1.title}    ${s.switch_1.switchOn ? "开" : "关"}'
        : s.hasSelect()
        ? s.select.item.where((v) => v.selected).firstOrNull?.text ?? '选择通知方式'
        : '${s.redirect.title}    ${s.redirect.selectedSummary}';
    final idx = await chooseTv(
      context,
      data.pageTitle.isEmpty ? '消息设置' : data.pageTitle,
      [for (final entry in items) name(entry.value)],
      initial: math.min(focus, items.length - 1),
    );
    if (idx == null || !context.mounted) return;
    focus = idx;
    final entry = items[idx], s = entry.value;
    String change;
    if (s.hasSwitch_1()) {
      s.switch_1.switchOn = !s.switch_1.switchOn;
      change = name(s);
    } else if (s.hasRedirect() &&
        s.redirect.settingPage.hasParentSettingType()) {
      final next = s.redirect.settingPage.parentSettingType;
      if (next != type) await tvMsgSettings(context, next);
      continue;
    } else if (s.hasSelect() || s.redirect.hasWindowSelect()) {
      final options = s.hasSelect()
          ? s.select.item
          : s.redirect.windowSelect.item;
      if (options.isEmpty) return;
      final i = await chooseTv(context, name(s), [
        for (final o in options) o.text,
      ], initial: math.max(0, options.indexWhere((e) => e.selected)));
      if (i == null || !context.mounted) continue;
      for (final (j, o) in options.indexed) {
        o.selected = j == i;
      }
      change = options[i].text;
      if (s.hasRedirect()) s.redirect.selectedSummary = change;
    } else if (s.redirect.title == '黑名单') {
      await openTvPeople(context, TvPeople.blocked);
      continue;
    } else if (s.redirect.title == '消息屏蔽词') {
      await _blockedWords(context);
      continue;
    } else {
      SmartDialog.showToast('暂无可修改的选项');
      continue;
    }
    await tvWrite(
      context,
      '修改消息设置',
      change,
      () => ImGrpc.setImSettings(settings: {entry.key: s}),
      owner: owner,
    );
  }
});

Future<void> _blockedWords(BuildContext ctx) async {
  final owner = Accounts.main.mid;
  while (ctx.mounted && owner == Accounts.main.mid) {
    final data = (await ImGrpc.keywordBlockingList()).data;
    if (!ctx.mounted) return;
    final i = await chooseTv(ctx, '消息屏蔽词', [
      '添加屏蔽词',
      for (final e in data.items) '移除    ${e.keyword}',
    ]);
    if (!ctx.mounted || i == null) return;
    final word = i == 0
        ? await tvInput(ctx, '添加屏蔽词')
        : data.items[i - 1].keyword;
    if (word != null && word.isNotEmpty && ctx.mounted) {
      await tvWrite(
        ctx,
        i == 0 ? '添加屏蔽词' : '移除屏蔽词',
        word,
        () => i == 0
            ? ImGrpc.keywordBlockingAdd(word)
            : ImGrpc.keywordBlockingDelete(word),
        owner: owner,
      );
    }
  }
}

ShelfEntry _session(im.Session s) {
  final id = s.id.privateId.talkerUid.toInt();
  final name = s.sessionInfo.sessionName;
  return ShelfEntry(
    name,
    info: '${s.isPinned ? "置顶 · " : ""}${s.msgSummary.rawMsg}',
    verb: '查看对话',
    open: (ctx) => _conversation(ctx, id, name),
    actions: {
      '聊天设置': (ctx) => _chatSettings(ctx, id, name),
      s.isPinned ? '取消置顶' : '置顶私信': (ctx) async {
        await tvWrite(
          ctx,
          s.isPinned ? '取消置顶' : '置顶私信',
          name,
          () => s.isPinned
              ? ImGrpc.unpinSession(sessionId: s.id)
              : ImGrpc.pinSession(sessionId: s.id),
        );
      },
      '删除会话': (ctx) async {
        await tvWrite(
          ctx,
          '删除会话',
          '删除与 $name 的会话。此操作无法撤销。',
          () => MsgHttp.removeMsg(id),
        );
      },
    },
  );
}

Future<void> _chatSettings(BuildContext ctx, int uid, String name) => tvGuard(
  () async {
    final owner = Accounts.main.mid;
    final dnd =
        (await MsgHttp.getMsgDnd(uidsStr: uid)).data?.firstOrNull?.setting == 1;
    final push = (await MsgHttp.getSessionSs(talkerUid: uid))
        .dataOrNull
        ?.pushSetting;
    if (!ctx.mounted) return;
    final options = [
      dnd ? '关闭消息免打扰' : '开启消息免打扰',
      if (push != null) push == 1 ? '关闭消息推送' : '开启消息推送',
    ];
    final i = await chooseTv(ctx, '聊天设置 · $name', options);
    if (i != null && ctx.mounted) {
      await tvWrite(
        ctx,
        options[i],
        name,
        () => i == 0
            ? MsgHttp.setMsgDnd(uid: owner, setting: dnd ? 0 : 1, dndUid: uid)
            : MsgHttp.setPushSs(setting: push == 1 ? 0 : 1, talkerUid: uid),
        owner: owner,
      );
    }
  },
);

Future<void> tvFolded(BuildContext ctx) async {
  const groups = {
    '未关注人消息': im.SessionPageType.SESSION_PAGE_TYPE_UNFOLLOWED,
    '陌生人消息': im.SessionPageType.SESSION_PAGE_TYPE_STRANGER,
    '被拦截的消息': im.SessionPageType.SESSION_PAGE_TYPE_DUSTBIN,
  };
  final i = await chooseTv(ctx, '折叠消息', groups.keys.toList());
  if (i == null || !ctx.mounted) return;
  PbMap<int, im.Offset>? offsets;
  await openShelf(
    ctx,
    TvShelf(
      title: groups.keys.elementAt(i),
      load: (page) async {
        final data = (await ImGrpc.sessionSecondary(
          pageType: groups.values.elementAt(i),
          offset: page == 1 ? null : offsets,
        )).data;
        offsets = data.paginationParams.offsets;
        return ShelfBatch([
          for (final session in data.sessions)
            if (session.id.hasPrivateId()) _session(session),
        ], more: data.paginationParams.hasMore);
      },
    ),
  );
}

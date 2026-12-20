part of 'inbox.dart';

/// Prepare a separate candidate. Cancelled edits must leave the next dialog
/// untouched, including when the server response is read-only.
({im.Setting value, String description})? tvImChange(
  im.Setting source, {
  required String pageTitle,
  int? selected,
}) {
  final candidate = im.Setting.fromBuffer(source.writeToBuffer());
  if (candidate.hasSwitch_1()) {
    final item = candidate.switch_1;
    final value = item.switchOn;
    final title = item.title.trim().isEmpty ? pageTitle : item.title;
    item.switchOn = !value;
    return (
      value: candidate,
      description: '$title\n${value ? "开  →  关" : "关  →  开"}',
    );
  }
  if (!candidate.hasSelect() && !candidate.redirect.hasWindowSelect()) {
    return null;
  }
  final menu = candidate.hasRedirect() ? candidate.redirect : null;
  final options = menu == null ? candidate.select.item : menu.windowSelect.item;
  if (selected == null ||
      selected < 0 ||
      selected >= options.length ||
      options[selected].selected) {
    return null;
  }
  final previous =
      options.where((o) => o.selected).firstOrNull?.text ??
      menu?.selectedSummary;
  final title = [menu?.title, menu?.windowSelect.title, pageTitle]
      .whereType<String>()
      .firstWhere((t) => t.trim().isNotEmpty, orElse: () => '消息设置');
  for (final (index, option) in options.indexed) {
    option.selected = index == selected;
  }
  final change = options[selected].text;
  menu?.selectedSummary = change;
  return (
    value: candidate,
    description:
        '$title\n${previous == null || previous.isEmpty ? "未设置" : previous}  →  $change',
  );
}

Future<void> tvMsgSettings(
  BuildContext context, [
  im.IMSettingType type = im.IMSettingType.SETTING_TYPE_NEED_ALL,
]) => tvGuard(() async {
  await _settingsPage(context, type, const {});
});

Future<bool> _settingsPage(
  BuildContext context,
  im.IMSettingType type,
  Set<im.IMSettingType> ancestors,
) async {
  if (ancestors.contains(type)) return false;
  final owner = Accounts.main;
  int focus = 0;
  bool changed = false;
  im.GetImSettingsReply? cache;
  while (context.mounted && owner.isLogin && identical(owner, Accounts.main)) {
    final data = cache ??= (await ImGrpc.getImSettings(type: type)).data;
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
    if (!context.mounted || !identical(owner, Accounts.main)) break;
    if (items.isEmpty) {
      SmartDialog.showToast('暂无可调整的设置');
      break;
    }
    final title = data.pageTitle.trim().isEmpty ? '消息设置' : data.pageTitle;
    String name(im.Setting s) => s.hasSwitch_1()
        ? '${s.switch_1.title}    ${s.switch_1.switchOn ? "开" : "关"}'
        : s.hasSelect()
        ? s.select.item.where((v) => v.selected).firstOrNull?.text ?? '选择通知方式'
        : '${s.redirect.title}    ${s.redirect.selectedSummary}'.trim();
    final idx = await chooseTv(context, title, [
      for (final entry in items) name(entry.value),
    ], initial: math.min(focus, items.length - 1));
    if (idx == null || !context.mounted || !identical(owner, Accounts.main)) {
      break;
    }
    focus = idx;
    final entry = items[idx], s = entry.value;
    int? selection;
    if (s.hasRedirect() && s.redirect.settingPage.hasParentSettingType()) {
      final next = s.redirect.settingPage.parentSettingType;
      if (next != type &&
          await _settingsPage(context, next, {...ancestors, type})) {
        changed = true;
        cache = null;
      }
      continue;
    }
    if (s.hasSelect() || s.redirect.hasWindowSelect()) {
      final options = s.hasSelect()
          ? s.select.item
          : s.redirect.windowSelect.item;
      if (options.isEmpty) continue;
      selection = await chooseTv(
        context,
        s.hasSelect() ? title : s.redirect.title,
        [
          for (final o in options) o.text,
        ],
        initial: math.max(0, options.indexWhere((e) => e.selected)),
      );
      if (selection == null ||
          !context.mounted ||
          !identical(owner, Accounts.main)) {
        continue;
      }
    } else if (!s.hasSwitch_1()) {
      if (s.redirect.title == '黑名单') {
        await openTvPeople(context, TvPeople.blocked);
      } else if (s.redirect.title == '消息屏蔽词') {
        await _blockedWords(context);
      } else {
        SmartDialog.showToast('暂无可修改的选项');
      }
      continue;
    }
    if (!context.mounted) break;
    final change = tvImChange(s, pageTitle: title, selected: selection);
    if (change == null) continue;
    if (await tvWrite(
      context,
      '修改消息设置',
      change.description,
      () => ImGrpc.setImSettings(settings: {entry.key: change.value}),
      owner: owner.mid,
    )) {
      changed = true;
      cache = null;
    }
  }
  return changed;
}

Future<void> _blockedWords(BuildContext ctx) async {
  final owner = Accounts.main;
  bool valid() =>
      ctx.mounted && owner.isLogin && identical(owner, Accounts.main);
  while (valid()) {
    final data = (await ImGrpc.keywordBlockingList()).data;
    if (!valid() || !ctx.mounted) return;
    final i = await chooseTv(ctx, '消息屏蔽词', [
      '添加屏蔽词',
      for (final e in data.items) '移除    ${e.keyword}',
    ]);
    if (!ctx.mounted || i == null || !valid()) return;
    final word = i == 0
        ? await tvInput(ctx, '添加屏蔽词')
        : data.items[i - 1].keyword;
    if (word != null && word.isNotEmpty && ctx.mounted && valid()) {
      await tvWrite(
        ctx,
        i == 0 ? '添加屏蔽词' : '移除屏蔽词',
        word,
        () => i == 0
            ? ImGrpc.keywordBlockingAdd(word)
            : ImGrpc.keywordBlockingDelete(word),
        owner: owner.mid,
        current: valid,
      );
    }
  }
}

ShelfEntry _session(im.Session s, TvShelfController state) {
  final owner = Accounts.main;
  final id = s.id.privateId.talkerUid.toInt();
  final name = s.sessionInfo.sessionName.trim().isEmpty
      ? 'UID $id'
      : s.sessionInfo.sessionName;
  final unread = s.hasUnread() && s.unread.style != .UNREAD_STYLE_NONE;
  final count = s.unread.number.toInt();
  final details = [
    if (s.isPinned) '置顶',
    if (s.isMuted) '免打扰',
    if (unread) count > 0 ? '$count 条未读' : '未读',
    if (s.msgSummary.rawMsg.isNotEmpty) s.msgSummary.rawMsg,
  ];
  bool active() => owner.isLogin && identical(owner, Accounts.main);
  return ShelfEntry(
    name,
    id: id,
    info: details.join(' · '),
    verb: '查看对话',
    open: (ctx) async {
      if (!active()) return;
      bool changed = false;
      await _conversation(ctx, id, name, onChanged: () => changed = true);
      if (changed && active() && ctx.mounted) await state.refresh();
    },
    actions: {
      '聊天设置': (ctx) async {
        if (!active()) return;
        bool changed = false;
        await _chatSettings(ctx, id, name, onChanged: () => changed = true);
        if (changed && ctx.mounted && active()) await state.refresh();
      },
      if (unread)
        '标为已读': (ctx) async {
          if (active() &&
              await tvWrite(
                ctx,
                '标为已读',
                name,
                () => ImGrpc.clearUnread(sessionId: s.id),
                owner: owner.mid,
              ) &&
              active()) {
            s.clearUnread();
            state.replace(id, _session(s, state));
          }
        },
      s.isPinned ? '取消置顶' : '置顶私信': (ctx) async {
        if (!active()) return;
        final done = await tvWrite(
          ctx,
          s.isPinned ? '取消置顶' : '置顶私信',
          name,
          () => s.isPinned
              ? ImGrpc.unpinSession(sessionId: s.id)
              : ImGrpc.pinSession(sessionId: s.id),
          owner: owner.mid,
        );
        if (done && active()) {
          s.isPinned = !s.isPinned;
          state.replace(id, _session(s, state), top: s.isPinned);
          if (!s.isPinned) await state.refresh();
        }
      },
      '删除会话': (ctx) async {
        if (active() &&
            await tvWrite(
              ctx,
              '删除会话',
              '删除与 $name 的会话。此操作无法撤销。',
              () => MsgHttp.removeMsg(id),
              owner: owner.mid,
            ) &&
            active()) {
          state.remove(id);
        }
      },
    },
  );
}

Future<void> _chatSettings(
  BuildContext ctx,
  int uid,
  String name, {
  required VoidCallback onChanged,
}) => tvGuard(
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
      final done = await tvWrite(
        ctx,
        options[i],
        name,
        () => i == 0
            ? MsgHttp.setMsgDnd(uid: owner, setting: dnd ? 0 : 1, dndUid: uid)
            : MsgHttp.setPushSs(setting: push == 1 ? 0 : 1, talkerUid: uid),
        owner: owner,
      );
      if (done) onChanged();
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
  final state = TvShelfController();
  final owner = Accounts.main;
  PbMap<int, im.Offset>? offsets;
  await openShelf(
    ctx,
    TvShelf(
      title: groups.keys.elementAt(i),
      controller: state,
      load: (page) async {
        if (!owner.isLogin || !identical(owner, Accounts.main)) {
          throw StateError('账号已切换');
        }
        final before = page == 1 ? null : offsets;
        final data = (await ImGrpc.sessionSecondary(
          pageType: groups.values.elementAt(i),
          offset: before,
        )).data;
        if (!identical(owner, Accounts.main)) throw StateError('账号已切换');
        final more =
            data.paginationParams.hasMore &&
            _hasNextOffset(before, data.paginationParams.offsets);
        offsets = data.paginationParams.offsets;
        return ShelfBatch([
          for (final session in data.sessions)
            if (session.id.hasPrivateId() &&
                session.id.privateId.talkerUid > Int64.ZERO)
              _session(session, state),
        ], more: more);
      },
    ),
  );
}

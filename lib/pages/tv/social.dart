import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/models/member/tags.dart';
import 'package:dio/dio.dart' show Options, Headers;
import 'package:PiliPlus/common/widgets/dialog/report.dart' show ReportOptions;
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/http/loading_state.dart' show LoadingState;
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_sign.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

Future<void> tvEditProfile(BuildContext ctx) => tvGuard(() async {
  final owner = Accounts.main;
  bool current() =>
      ctx.mounted && identical(owner, Accounts.main) && owner.isLogin;
  if (!owner.isLogin || owner.accessKey?.isNotEmpty != true) {
    SmartDialog.showToast('此登录方式未提供资料编辑权限，请重新登录');
    return;
  }
  const fields = ['昵称', '签名', '性别', '生日'];
  const names = ['uname', 'sign', 'sex', 'birthday'];
  const gender = ['保密', '男', '女'];
  final common = <String, String>{
    'build': '2001100',
    'c_locale': 'zh_CN',
    'channel': 'master',
    'mobi_app': 'android_hd',
    'platform': 'android',
    's_locale': 'zh_CN',
    'statistics': Constants.statistics,
  };
  final response = await Request().get(
    '${HttpString.appBaseUrl}/x/v2/account/myinfo',
    queryParameters: {...common},
  );
  if (!current()) return;
  if (response.data['code'] != 0) {
    SmartDialog.showToast('无法读取资料');
    return;
  }
  final data = response.data['data'] as Map;
  final values = [
    '${data["name"] ?? ""}',
    '${data["sign"] ?? ""}',
    '${(int.tryParse("${data["sex"]}") ?? 0).clamp(0, 2)}',
    '${data["birthday"] ?? ""}',
  ];
  while (true) {
    if (!ctx.mounted || !current()) return;
    final i = await chooseTv(ctx, '编辑资料 · UID ${owner.mid}', [
      for (int n = 0; n < 4; n++)
        '${fields[n]}    ${n == 2 ? gender[int.parse(values[n])] : values[n]}',
    ]);
    if (!ctx.mounted || !current() || i == null) return;
    final String? value;
    if (i == 2) {
      value = (await chooseTv(
        ctx,
        '性别',
        gender,
        initial: int.parse(values[2]),
      ))?.toString();
    } else {
      value = await tvInput(
        ctx,
        fields[i],
        initial: values[i],
        maxLength: switch (i) {
          0 => 16,
          1 => 70,
          _ => 10,
        },
        validate: (v) {
          if (i == 0 && v.trim().isEmpty) return '昵称不能为空';
          if (i == 3) {
            final date = DateTime.tryParse(v);
            if (date == null ||
                date.isAfter(DateTime.now()) ||
                date.toIso8601String().substring(0, 10) != v) {
              return '请填写有效生日，如 2000-01-01';
            }
          }
          return null;
        },
      );
    }
    if (!ctx.mounted || !current()) return;
    if (value == null || values[i] == value) continue;
    final target = i == 2 ? gender[int.parse(value)] : value;
    if (!await tvConfirm(
          ctx,
          '修改${fields[i]}',
          '${i == 0 ? "修改昵称会消耗 6 枚硬币。\n" : ""}UID ${owner.mid}\n$target',
          accept: '确认保存',
        ) ||
        !current()) {
      continue;
    }
    final body = <String, String>{
      ...common,
      'access_key': owner.accessKey!,
      ['uname', 'user_sign', 'sex', 'birthday'][i]: value,
    };
    AppSign.appSign(body);
    final result = await Request().post(
      '/x/member/app/${names[i]}/update',
      data: body,
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    if (!current()) return;
    if (result.data['code'] != 0) {
      SmartDialog.showToast(result.data['message'] ?? '修改失败');
      continue;
    }
    values[i] = value;
    final cached = Pref.userInfoCache;
    if (i == 0 && cached != null && cached.mid == owner.mid) {
      await GStorage.userInfo.put('userInfoCache', cached..uname = value);
    }
    if (!current()) return;
    SmartDialog.showToast('资料已更新');
  }
});

/// Group membership pages return a bare list, without a total. The number
/// displayed by the group picker can change during browsing.
TvShelf tvGroupMembers(
  MemberTagItemModel group, {
  ValueChanged<int>? onUnfollow,
  VoidCallback? onChanged,
}) {
  final owner = Accounts.main;
  final controller = TvShelfController();
  final id = group.tagid!;
  const pageSize = 20;
  bool active() => identical(owner, Accounts.main) && owner.isLogin;
  void remove(int uid) {
    if (!active()) return;
    controller.remove(uid, numbered: true);
    onChanged?.call();
  }

  void relation(int uid, int act) {
    if (!active() || act != 2) return;
    remove(uid);
    onUnfollow?.call(uid);
  }

  return TvShelf(
    icon: Icons.group_outlined,
    controller: controller,
    title: group.name ?? '关注分组',
    empty: '分组内暂无成员',
    load: (page) async {
      if (!active()) throw StateError('账号已切换');
      final data = (await MemberHttp.followUpGroup(
        mid: owner.mid,
        tagid: id,
        pn: page,
        ps: pageSize,
        orderType: Pref.followOrderType.type,
      )).data;
      if (!active()) throw StateError('账号已切换');
      return ShelfBatch(
        [
          for (final u in data.list ?? [])
            if (u.mid > 0)
              ShelfEntry(
                u.uname ?? 'UID ${u.mid}',
                id: u.mid,
                avatar: true,
                image: u.face,
                info: 'UID ${u.mid}',
                body: u.sign ?? '',
                verb: '查看主页',
                open: (c) => openTvMember(
                  c,
                  u.mid,
                  onRelation: (act) => relation(u.mid, act),
                ),
                actions: {
                  '设置分组': (c) => tvGroups(
                    c,
                    mid: u.mid,
                    onSaved: (tags) {
                      if (id == 0 ? tags.isNotEmpty : !tags.contains(id)) {
                        remove(u.mid);
                      } else {
                        onChanged?.call();
                      }
                    },
                  ),
                  '关注管理': (c) => tvManageRelation(
                    c,
                    u.mid,
                    onChanged: (act) => relation(u.mid, act),
                  ),
                },
              ),
        ],
        more: tvPeopleMore(
          page: page,
          pageSize: pageSize,
          received: data.list?.length ?? 0,
          total: data.total,
        ),
      );
    },
  );
}

Future<void> tvGroups(
  BuildContext ctx, {
  int? mid,
  ValueChanged<Set<int>>? onSaved,
  ValueChanged<int>? onUnfollow,
}) => tvGuard(() async {
  final account = Accounts.main;
  final owner = account.mid;
  bool current() => identical(account, Accounts.main) && account.isLogin;
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  final tags = <int>{};
  if (mid != null) {
    final relation = (await UserHttp.userRelation(mid)).data;
    tags.addAll((relation.tag ?? const <int>[]).where((v) => v != 0));
  }
  final original = Set<int>.of(tags);
  var focus = 0;
  List<MemberTagItemModel>? cache;
  while (ctx.mounted && current()) {
    final groups = cache ??= (await MemberHttp.followUpTags()).data
        .where((v) => v.tagid != null && (mid == null || v.tagid != 0))
        .toList();
    if (!ctx.mounted || !current()) return;
    int size(MemberTagItemModel group) {
      final delta =
          (tags.contains(group.tagid) ? 1 : 0) -
          (original.contains(group.tagid) ? 1 : 0);
      return ((group.count ?? 0) + delta).clamp(0, 1 << 53);
    }

    final i = await chooseTv(ctx, mid == null ? '关注分组管理' : '设置分组 · UID $mid', [
      if (mid != null) '保存分组',
      '新建分组',
      for (final g in groups)
        '${tags.contains(g.tagid) ? "✓  " : ""}${g.name}    ${size(g)}',
    ], initial: focus);
    if (!ctx.mounted || !current() || i == null) return;
    focus = i;
    if (mid != null && i == 0) {
      if (tags.length == original.length && tags.containsAll(original)) return;
      final selected = [
        for (final v in groups)
          if (tags.contains(v.tagid)) v,
      ];
      if (selected.length != tags.length) {
        SmartDialog.showToast('关注分组已变化，请返回后重新打开');
        return;
      }
      final names = selected.map((e) => e.name).join('、');
      if (await tvWrite(
        ctx,
        '设置分组',
        'UID $mid\n${names.isEmpty ? "默认分组" : names}',
        () => MemberHttp.addUsers(
          '$mid',
          selected.isEmpty ? '0' : selected.map((e) => e.tagid).join(','),
        ),
        owner: owner,
      )) {
        if (current()) onSaved?.call(Set.unmodifiable(tags));
        return;
      }
      continue;
    }
    final index = i - (mid == null ? 1 : 2);
    if (index < 0) {
      final name = (await tvInput(ctx, '新建分组', maxLength: 16))?.trim();
      if (ctx.mounted && current() && name != null && name.isNotEmpty) {
        final created = await tvWrite(
          ctx,
          '新建分组',
          name,
          () => MemberHttp.createFollowTag(name),
          owner: owner,
        );
        if (created) cache = null;
      }
      continue;
    }
    final group = groups[index], id = group.tagid!;
    if (mid != null) {
      if (!tags.remove(id)) tags.add(id);
      continue;
    }
    final name = group.name ?? '关注分组';
    final cmd = await chooseTv(ctx, name, [
      '查看成员',
      if (id > 0) ...['重命名', '删除分组'],
    ]);
    if (!ctx.mounted || !current() || cmd == null) continue;
    if (cmd == 0) {
      await openShelf(
        ctx,
        tvGroupMembers(
          group,
          onUnfollow: onUnfollow,
          onChanged: () {
            cache = null;
          },
        ),
      );
    } else if (cmd == 1) {
      final text = (await tvInput(
        ctx,
        '重命名',
        initial: name,
        maxLength: 16,
      ))?.trim();
      if (ctx.mounted &&
          current() &&
          text != null &&
          text.isNotEmpty &&
          text != name) {
        final renamed = await tvWrite(
          ctx,
          '重命名',
          '$name → $text',
          () => MemberHttp.updateFollowTag(id, text),
          owner: owner,
        );
        if (renamed) cache = null;
      }
    } else {
      final deleted = await tvWrite(
        ctx,
        '删除分组',
        '将删除分组「$name」，保留关注关系。',
        () => MemberHttp.delFollowTag(id),
        owner: owner,
      );
      if (deleted) cache = null;
    }
  }
});

Future<void> tvReportMember(BuildContext ctx, int mid) => tvGuard(() async {
  final session = Accounts.mainSession;
  bool current() =>
      ctx.mounted && Accounts.main.isLogin && session == Accounts.mainSession;
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  const fields = ['头像违规', '昵称违规', '签名违规'];
  const reasons = ['色情低俗', '不实信息', '违禁', '人身攻击', '赌博诈骗', '违规引流外链'];
  final field = await chooseTv(ctx, '举报用户 · UID $mid', fields);
  if (!ctx.mounted || !current() || field == null) return;
  final reason = await chooseTv(ctx, '举报理由', reasons);
  if (reason == null || !ctx.mounted || !current()) return;
  if (await tvConfirm(
        ctx,
        '举报用户',
        'UID $mid\n${fields[field]} · ${reasons[reason]}',
        accept: '确认举报',
      ) &&
      current()) {
    await MemberHttp.reportMember(
      mid,
      reason: '${field + 1}',
      reasonV2: reason + 1,
    );
  }
});

Future<void> tvReport(
  BuildContext ctx, {
  required String target,
  required Object oid,
  Object? rpid,
  Object? author,
  int type = 1,
}) async {
  final owner = Accounts.main.mid, session = Accounts.mainSession;
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  final isReply = rpid != null;
  final options =
      (isReply ? ReportOptions.commentReport : ReportOptions.dynamicReport)
          .values
          .expand((v) => v.entries)
          .toList();
  final i = await chooseTv(ctx, '举报${isReply ? "评论" : "动态"}', [
    for (final opt in options) opt.value,
  ]);
  if (!ctx.mounted || i == null || session != Accounts.mainSession) return;
  final opt = options[i];
  String? desc;
  if (opt.value.contains('*')) {
    desc = await tvInput(
      ctx,
      '举报说明',
      maxLength: 200,
      validate: (v) => v.trim().isEmpty ? '请补充举报说明' : null,
    );
    if (desc == null || !ctx.mounted) return;
  }
  Future<LoadingState> send() => isReply
      ? ReplyHttp.report(
          rpid: rpid,
          oid: oid,
          reasonType: opt.key,
          reasonDesc: desc,
          banUid: false,
          type: type,
        )
      : UserHttp.dynamicReport(
          mid: author!,
          dynId: oid,
          reasonType: opt.key,
          reasonDesc: desc,
        );
  await tvWrite(
    ctx,
    '举报',
    '${opt.value}  ${desc ?? ""}\n\n$target',
    send,
    owner: owner,
    current: () => session == Accounts.mainSession,
  );
}

Future<void> tvReportVideo(BuildContext context, Object aid) => tvQrDialog(
  context,
  '举报视频',
  'https://www.bilibili.com/appeal/?avid=$aid',
  '扫码进入哔哩哔哩官方举报页 · av$aid',
);

Future<void> tvQrDialog(
  BuildContext context,
  String title,
  String url,
  String caption,
) => showDialog<void>(
  context: context,
  builder: (ctx) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
    child: SizedBox(
      width: 510,
      height: 264,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ColoredBox(
                    color: Colors.white,
                    child: FractionallySizedBox(
                      widthFactor: .78,
                      heightFactor: .78,
                      child: PrettyQrView.data(
                        data: url,
                        decoration: const PrettyQrDecoration(
                          shape: PrettyQrSquaresSymbol(color: Colors.black),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: Theme.of(ctx).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 10),
                            Text(caption),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      autofocus: true,
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('返回'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

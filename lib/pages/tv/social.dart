import 'package:PiliPlus/common/constants.dart';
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
  if (owner.accessKey?.isNotEmpty != true) {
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
    if (!ctx.mounted || owner != Accounts.main) return;
    final i = await chooseTv(ctx, '编辑资料 · UID ${owner.mid}', [
      for (int n = 0; n < 4; n++)
        '${fields[n]}    ${n == 2 ? gender[int.parse(values[n])] : values[n]}',
    ]);
    if (!ctx.mounted || i == null) return;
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
    if (value == null || !ctx.mounted || values[i] == value) continue;
    final target = i == 2 ? gender[int.parse(value)] : value;
    if (!await tvConfirm(
          ctx,
          '修改${fields[i]}',
          '${i == 0 ? "修改昵称会消耗 6 枚硬币。\n" : ""}UID ${owner.mid}\n$target',
          accept: '确认保存',
        ) ||
        owner != Accounts.main ||
        !ctx.mounted) {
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
    if (result.data['code'] != 0) {
      SmartDialog.showToast(result.data['message'] ?? '修改失败');
      continue;
    }
    values[i] = value;
    if (i == 0 && Accounts.main == owner && Pref.userInfoCache != null) {
      await GStorage.userInfo.put(
        'userInfoCache',
        Pref.userInfoCache!..uname = value,
      );
    }
    SmartDialog.showToast('资料已更新');
  }
});

Future<void> tvGroups(BuildContext ctx, {int? mid}) => tvGuard(() async {
  final owner = Accounts.main.mid;
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  final tags = <int>{};
  if (mid != null) {
    final relation = (await UserHttp.userRelation(mid)).data;
    tags.addAll((relation.tag ?? []).whereType<int>().where((v) => v != 0));
  }
  while (ctx.mounted && owner == Accounts.main.mid) {
    final groups = (await MemberHttp.followUpTags()).data
        .where((v) => v.tagid != null && (mid == null || v.tagid != 0))
        .toList();
    if (!ctx.mounted) return;
    final i = await chooseTv(ctx, mid == null ? '关注分组管理' : '设置分组 · UID $mid', [
      if (mid != null) '保存分组',
      '新建分组',
      for (final g in groups)
        '${tags.contains(g.tagid) ? "✓  " : ""}${g.name}    ${g.count ?? 0}',
    ]);
    if (!ctx.mounted || i == null) return;
    if (mid != null && i == 0) {
      final selected = [
        for (final v in groups)
          if (tags.contains(v.tagid)) v,
      ];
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
        return;
      }
      continue;
    }
    final index = i - (mid == null ? 1 : 2);
    if (index < 0) {
      final name = await tvInput(ctx, '新建分组', maxLength: 16);
      if (ctx.mounted && name != null && name.trim().isNotEmpty) {
        await tvWrite(
          ctx,
          '新建分组',
          name,
          () => MemberHttp.createFollowTag(name),
          owner: owner,
        );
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
    if (!ctx.mounted || cmd == null) continue;
    if (cmd == 0) {
      await openShelf(
        ctx,
        TvShelf(
          title: name,
          load: (page) async {
            final data = (await MemberHttp.followUpGroup(
              mid: owner,
              tagid: id,
              pn: page,
            )).data;
            return ShelfBatch([
              for (final u in data.list ?? [])
                ShelfEntry(
                  u.uname ?? 'UID ${u.mid}',
                  avatar: true,
                  image: u.face,
                  info: u.sign ?? '',
                  verb: '查看主页',
                  open: (c) => openTvMember(c, u.mid),
                  actions: {'设置分组': (c) => tvGroups(c, mid: u.mid)},
                ),
            ], more: page * 20 < (data.total ?? 0));
          },
        ),
      );
    } else if (cmd == 1) {
      final text = await tvInput(ctx, '重命名', initial: name, maxLength: 16);
      if (ctx.mounted &&
          text != null &&
          text.trim().isNotEmpty &&
          text != name) {
        await tvWrite(
          ctx,
          '重命名',
          '$name → $text',
          () => MemberHttp.updateFollowTag(id, text),
          owner: owner,
        );
      }
    } else {
      await tvWrite(
        ctx,
        '删除分组',
        '将删除分组「$name」，保留关注关系。',
        () => MemberHttp.delFollowTag(id),
        owner: owner,
      );
    }
  }
});

Future<void> tvReportMember(BuildContext ctx, int mid) => tvGuard(() async {
  final owner = Accounts.main.mid;
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  const fields = ['头像违规', '昵称违规', '签名违规'];
  const reasons = ['色情低俗', '不实信息', '违禁', '人身攻击', '赌博诈骗', '违规引流外链'];
  final field = await chooseTv(ctx, '举报用户 · UID $mid', fields);
  if (!ctx.mounted || field == null) return;
  final reason = await chooseTv(ctx, '举报理由', reasons);
  if (reason == null || !ctx.mounted) return;
  if (await tvConfirm(
        ctx,
        '举报用户',
        'UID $mid\n${fields[field]} · ${reasons[reason]}',
        accept: '确认举报',
      ) &&
      owner == Accounts.main.mid) {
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
  final owner = Accounts.main.mid;
  final isReply = rpid != null;
  final options =
      (isReply ? ReportOptions.commentReport : ReportOptions.dynamicReport)
          .values
          .expand((v) => v.entries)
          .toList();
  final i = await chooseTv(ctx, '举报${isReply ? "评论" : "动态"}', [
    for (final opt in options) opt.value,
  ]);
  if (!ctx.mounted || i == null) return;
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

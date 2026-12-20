import 'dart:convert';

import 'package:PiliPlus/http/danmaku_block.dart';
import 'package:PiliPlus/models/common/dm_block_type.dart';
import 'package:PiliPlus/models/user/danmaku_rule.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> editTvDmRules(BuildContext context) async {
  final account = Accounts.main;
  if (!account.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  bool current() => identical(Accounts.main, account) && account.isLogin;
  final response = await DanmakuFilterHttp.danmakuFilter();
  if (!context.mounted || !current()) return;
  if (!response.isSuccess) {
    await response.toast();
    return;
  }
  final data = response.data;
  final groups = [data.rule, data.rule1, data.rule2];
  Future<void> save() => GStorage.localCache.put(
    RuleFilter.cacheKey(account.mid),
    RuleFilter.fromRuleTypeEntries(groups),
  );
  await save();
  var selected = 0;
  while (true) {
    if (!context.mounted || !current()) return;
    final type = await chooseTv(context, '弹幕屏蔽', [
      for (final t in DmBlockType.values)
        '${t.label}    ${groups[t.index].length} 条',
    ], initial: selected);
    if (type == null || !context.mounted || !current()) return;
    selected = type;
    final name = DmBlockType.values[type].label, list = groups[type];
    var row = 0;
    while (true) {
      if (!context.mounted || !current()) return;
      final i = await chooseTv(context, '屏蔽$name', [
        '添加$name',
        for (final r in list) r.filter,
      ], initial: row);
      if (i == null || !context.mounted || !current()) break;
      if (i == 0) {
        final value = await tvInput(
          context,
          '新增$name屏蔽规则',
          maxLength: 100,
          validate: (s) {
            if (s.isEmpty) return '请输入$name';
            if (type == 2 && !RegExp(r'^[1-9][0-9]*$').hasMatch(s)) {
              return '请输入数字 UID';
            }
            if (type == 1 && RuleFilter.parsePattern(s) == null) {
              return '正则表达式无效';
            }
            return null;
          },
        );
        if (value == null || !context.mounted || !current()) continue;
        if (await chooseTv(context, '同步到当前账号？', ['取消', '确认添加']) != 1) continue;
        if (!context.mounted || !current()) return;
        final filter = type == 2
            ? getCrc32(ascii.encode(value), 0).toRadixString(16)
            : value;
        if (list.any((rule) => rule.filter == filter)) {
          SmartDialog.showToast('该屏蔽规则已存在');
          continue;
        }
        final result = await DanmakuFilterHttp.danmakuFilterAdd(
          filter: filter,
          type: type,
        );
        if (!current()) return;
        if (!result.isSuccess) {
          await result.toast();
          continue;
        }
        list.add(result.data);
        row = list.length;
      } else {
        if (await chooseTv(context, '从账号移除此规则？', ['取消', '确认移除']) != 1) continue;
        if (!context.mounted || !current()) return;
        final result = await DanmakuFilterHttp.danmakuFilterDel(
          ids: list[i - 1].id,
        );
        if (!current()) return;
        if (!result.isSuccess) {
          await result.toast();
          continue;
        }
        list.removeAt(i - 1);
        row = i.clamp(0, list.length);
      }
      await save();
      if (context.mounted && current()) SmartDialog.showToast('屏蔽规则已更新');
    }
  }
}

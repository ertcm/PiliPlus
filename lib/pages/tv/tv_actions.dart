import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/http/loading_state.dart' show LoadingState;
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<bool> tvConfirm(
  BuildContext context,
  String title,
  String body, {
  String accept = '确认',
  String? note,
}) async =>
    await showDialog<int>(
      context: context,
      builder: (_) => TvCommentReader(
        title: title,
        content: body,
        note: note,
        actions: ['取消', accept],
      ),
    ) ==
    1;

Future<bool> tvResult(
  Future<LoadingState> Function() submit, {
  String done = '操作成功',
}) async {
  try {
    final res = await submit();
    if (!res.isSuccess) {
      await res.toast();
      return false;
    }
    SmartDialog.showToast(done);
    return true;
  } catch (_) {
    SmartDialog.showToast('结果未确认，请刷新后核对');
    return false;
  }
}

Future<bool> tvWrite(
  BuildContext context,
  String title,
  String body,
  Future<LoadingState> Function() submit, {
  int? owner,
  String? account,
}) async {
  final id = owner ?? Accounts.main.mid;
  if (id <= 0 || !Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return false;
  }
  if (!await tvConfirm(
        context,
        title,
        body,
        accept: '确认$title',
        note: account ?? 'UID $id',
      ) ||
      !context.mounted ||
      id != Accounts.main.mid) {
    return false;
  }
  return tvResult(submit);
}

Future<void> tvGuard(Future<void> Function() run) async {
  try {
    await run();
  } catch (_) {
    SmartDialog.showToast('操作未完成，请检查网络后重试');
  }
}

Future<void> editTvSpeeds(BuildContext context) async {
  while (true) {
    if (!context.mounted) return;
    final values = Pref.speedList;
    final i = await chooseTv(context, '自定义倍速', [
      '添加倍速',
      for (final v in values) '$v ×    ${v == 1 ? "标准倍速" : "移除"}',
      '恢复默认',
    ]);
    if (!context.mounted || i == null) return;
    if (i == 0) {
      final raw = await tvInput(
        context,
        '添加倍速',
        hint: '0.1 到 8，例如 1.35',
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        validate: (s) {
          final v = double.tryParse(s);
          return v == null || !v.isFinite || v < 0.1 || v > 8
              ? '范围为 0.1 到 8'
              : values.contains(v)
              ? '该倍速已存在'
              : null;
        },
      );
      if (raw == null) continue;
      values
        ..add(double.parse(raw))
        ..sort();
    } else if (i == values.length + 1) {
      if (await tvConfirm(context, '恢复默认倍速列表', '将移除自行添加的倍速。')) {
        await GStorage.video.delete(VideoBoxKey.speedsList);
      }
      continue;
    } else {
      if (values[i - 1] == 1) continue;
      if (!await tvConfirm(context, '移除倍速', '${values[i - 1]} ×')) continue;
      values.removeAt(i - 1);
    }
    await GStorage.video.put(VideoBoxKey.speedsList, values);
  }
}

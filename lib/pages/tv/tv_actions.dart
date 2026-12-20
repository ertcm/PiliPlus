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
  bool Function()? current,
}) async {
  try {
    if (current?.call() == false) return false;
    final res = await submit();
    if (current?.call() == false) return false;
    if (!res.isSuccess) {
      await res.toast();
      return false;
    }
    SmartDialog.showToast(done);
    return true;
  } catch (_) {
    if (current?.call() != false) SmartDialog.showToast('结果未确认，请刷新后核对');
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
  bool Function()? current,
}) async {
  final id = owner ?? Accounts.main.mid, session = Accounts.mainSession;
  if (id <= 0 || id != Accounts.main.mid || !Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return false;
  }
  bool valid() =>
      context.mounted &&
      Accounts.main.isLogin &&
      session == Accounts.mainSession &&
      id == Accounts.main.mid &&
      (current?.call() ?? true);
  if (!valid() ||
      !await tvConfirm(
        context,
        title,
        body,
        accept: '确认$title',
        note: account ?? 'UID $id',
      )) {
    return false;
  }
  return tvResult(submit, current: valid);
}

Future<void> tvGuard(Future<void> Function() run) async {
  try {
    await run();
  } catch (_) {
    SmartDialog.showToast('操作未完成，请检查网络后重试');
  }
}

/// The saved default may come from an older version or a partial backup.
List<double> get tvSpeedOptions =>
    <double>{1, Pref.playSpeedDefault, ...Pref.speedList}.toList()..sort();

Future<void> saveTvSpeeds(Iterable<double> speeds) async {
  final next = <double>{
    1,
    for (final v in speeds)
      if (v >= .1 && v <= 8) v,
  }.toList()..sort();
  await GStorage.video.putAll({
    VideoBoxKey.speedsList: next,
    if (!next.contains(Pref.playSpeedDefault))
      VideoBoxKey.playSpeedDefault: 1.0,
  });
}

Future<void> editTvSpeeds(BuildContext context) async {
  int focus = 0;
  const reset = '默认倍速将恢复为 1.0 ×，当前播放速度不变。';
  while (true) {
    if (!context.mounted) return;
    final values = tvSpeedOptions;
    final current = Pref.playSpeedDefault;
    final i = await chooseTv(context, '自定义倍速', [
      '添加倍速',
      for (final v in values)
        '$v ×    ${v == 1
            ? "标准倍速"
            : v == current
            ? "当前默认 · 移除"
            : "移除"}',
      '恢复默认',
    ], initial: focus.clamp(0, values.length + 1));
    if (!context.mounted || i == null) return;
    focus = i;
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
      focus = values.indexOf(double.parse(raw)) + 1;
    } else if (i == values.length + 1) {
      final note = Pref.defaultSpeeds.contains(current) ? '' : '\n$reset';
      if (await tvConfirm(context, '恢复默认倍速列表', '将移除自行添加的倍速。$note') &&
          context.mounted) {
        await saveTvSpeeds(Pref.defaultSpeeds);
        focus = 0;
      }
      continue;
    } else {
      if (values[i - 1] == 1) continue;
      final note = values[i - 1] == current ? '\n$reset' : '';
      if (!await tvConfirm(context, '移除倍速', '${values[i - 1]} ×$note')) {
        continue;
      }
      values.removeAt(i - 1);
    }
    if (!context.mounted) return;
    await saveTvSpeeds(values);
  }
}

import 'package:PiliPlus/http/user.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Membership that was actually returned by a list or confirmed by a write.
/// Lives only for the current login. A missing page is not evidence of removal.
class TvLater {
  static final _states = Expando<TvLater>();
  static TvLater get current => _states[Accounts.mainSession] ??= TvLater();

  final _entries = <int, bool>{};
  final _pending = <int>{};
  int revision = 0, lastAddition = 0;

  bool? operator [](int? aid) => _entries[aid];

  void _remember(int aid, bool present) {
    if (aid <= 0) return;
    _entries.remove(aid);
    _entries[aid] = present;
    if (_entries.length > 2048) _entries.remove(_entries.keys.first);
  }

  void observe(
    Iterable<int?> aids, {
    required int started,
    bool complete = false,
  }) {
    if (started != revision) return;
    if (complete) _entries.clear();
    for (final id in aids) {
      if (id != null) _remember(id, true);
    }
  }

  void committed(Iterable<int> ids, {required bool added}) {
    for (final aid in ids) {
      if (aid <= 0) continue;
      _remember(aid, added);
      revision++;
      if (added) lastAddition = revision;
    }
  }

  Future<bool> change({
    required int aid,
    required bool remove,
    required Future<bool> Function() write,
  }) async {
    if (aid <= 0 || !_pending.add(aid)) return false;
    try {
      if (!await write()) return false;
      committed([aid], added: !remove);
      return true;
    } finally {
      _pending.remove(aid);
    }
  }
}

Future<bool> tvChangeLater(
  BuildContext context, {
  required int aid,
  required String title,
  required bool remove,
  bool confirm = false,
  bool Function()? current,
}) async {
  final account = Accounts.main;
  if (!account.isLogin) {
    SmartDialog.showToast('请先登录');
    return false;
  }
  if (aid <= 0) {
    SmartDialog.showToast('暂时无法获取视频信息');
    return false;
  }
  final state = TvLater.current;
  final before = state[aid];
  final label = remove ? '移出稍后再看' : '加入稍后再看';
  bool valid() =>
      context.mounted &&
      identical(account, Accounts.main) &&
      account.isLogin &&
      (current == null || current());
  if ((remove || confirm) &&
      !await tvConfirm(context, label, title, accept: '确认$label')) {
    return false;
  }
  if (!valid() || before != state[aid]) return false;
  if (before == true && !remove) {
    SmartDialog.showToast('已在稍后再看中');
    return false;
  }
  return state.change(
    aid: aid,
    remove: remove,
    write: () async {
      try {
        final response = await (remove
            ? UserHttp.toViewDel(aids: aid, notify: false)
            : UserHttp.toViewLater(aid: aid, notify: false));
        if (valid()) {
          if (response.isSuccess) {
            SmartDialog.showToast(remove ? '已移出稍后再看' : '已加入稍后再看');
          } else {
            await response.toast();
          }
        }
        return response.isSuccess;
      } catch (_) {
        if (valid()) SmartDialog.showToast('结果未确认，请刷新稍后再看后核对');
        return false;
      }
    },
  );
}

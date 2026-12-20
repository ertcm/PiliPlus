import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/tv/series_logic.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Use an explicit confirmation before updating the current user's library.
Future<TvSeriesChange?> manageTvSeries(
  BuildContext context,
  int season,
  String title,
  String type,
) async {
  final owner = Accounts.mainSession;
  bool active() =>
      context.mounted &&
      ModalRoute.isCurrentOf(context) == true &&
      Accounts.main.isLogin &&
      owner == Accounts.mainSession;
  if (season <= 0 || !active()) return null;
  try {
    final info = await PgcHttp.seasonStatus(season);
    if (!context.mounted || !active()) return null;
    if (!info.isSuccess) {
      await info.toast();
      return null;
    }
    final state = TvSeriesStatus.fromMap(info.data);
    if (state == null) {
      SmartDialog.showToast('暂时无法读取$type状态');
      return null;
    }
    final changes = state.actions;
    final i = !state.followed
        ? 0
        : await chooseTv(context, '已$type · $title', [
            for (final action in changes)
              action.title(type) +
                  (state.isCurrent(action) ? '    ·    当前' : ''),
          ], initial: state.status > 0 ? state.status - 1 : 0);
    if (!context.mounted || !active() || i == null) return null;
    final action = changes[i];
    if (state.isCurrent(action)) return null;
    final verb = switch (action) {
      TvSeriesChange.remove || TvSeriesChange.follow => action.title(type),
      _ => '标为「${action.title(type)}」',
    };
    if (await chooseTv(context, '《$title》', ['返回', '确认$verb']) != 1 ||
        !active()) {
      return null;
    }
    final result = await switch (action) {
      TvSeriesChange.follow => VideoHttp.pgcAdd(seasonId: season),
      TvSeriesChange.remove => VideoHttp.pgcDel(seasonId: season),
      _ => VideoHttp.pgcUpdate(
        seasonId: season.toString(),
        status: action.status,
      ),
    };
    if (!active()) return null;
    await result.toast();
    return result.isSuccess && active() ? action : null;
  } catch (_) {
    if (context.mounted) SmartDialog.showToast('暂时无法更新$type状态，请稍后重试');
    return null;
  }
}

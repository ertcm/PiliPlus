import 'package:PiliPlus/http/fav.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/data.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openTvTag(BuildContext context, String tag) async {
  final feed = TvFeed(Channel.search, 1, keyword: tag);
  await openShelf(
    context,
    TvShelf(
      title: '视频 TAG  /  $tag',
      load: (page) async {
        final start = feed.items.length;
        await feed.load();
        if (feed.error != null) throw StateError(feed.error!);
        return ShelfBatch([
          for (final v in feed.items.skip(start))
            if (v.bvid != null) tvVideoShelfEntry(v),
        ], more: feed.more);
      },
    ),
  );
}

Future<void> tvChooseVideoFolders(
  BuildContext context, {
  required (Object, int) target,
  required Future<LoadingState<FavFolderData>> Function() load,
  required bool Function() current,
  required ValueChanged<bool> onSaved,
}) async {
  final user = Accounts.mainSession;
  if (!Accounts.main.isLogin) {
    SmartDialog.showToast('请先登录');
    return;
  }
  bool valid() =>
      context.mounted &&
      user == Accounts.mainSession &&
      Accounts.main.isLogin &&
      current();
  try {
    final response = await load();
    if (!valid()) return;
    if (!response.isSuccess) {
      await response.toast();
      return;
    }
    final list = [...?response.data.list];
    final before = {
      for (final f in list)
        if (f.favState == 1) f.id,
    };
    final checked = before.toSet();
    var cursor = 0;
    while (valid()) {
      if (!context.mounted || !valid()) return;
      final selected = await chooseTv(context, '选择收藏夹 · 可多选', [
        '保存选择    ${checked.length} 个',
        for (final f in list)
          '${checked.contains(f.id) ? '已选  ·  ' : '未选  ·  '}${f.title}',
        '新建收藏夹',
      ], initial: cursor);
      if (selected == null || !valid()) return;
      if (selected == 0) {
        final add = checked.difference(before),
            del = before.difference(checked);
        if (add.isEmpty && del.isEmpty) return;
        if (!context.mounted || !valid()) return;
        if (await chooseTv(
                  context,
                  '添加到 ${add.length} 个，移出 ${del.length} 个',
                  ['取消', '保存收藏变更'],
                ) !=
                1 ||
            !valid()) {
          return;
        }
        final result = await FavHttp.favVideo(
          resources: '${target.$1}:${target.$2}',
          addIds: add.join(','),
          delIds: del.join(','),
        );
        if (!result.isSuccess) {
          await result.toast();
          return;
        }
        if (valid()) onSaved(checked.isNotEmpty);
        SmartDialog.showToast('收藏已更新');
        return;
      }
      cursor = selected;
      if (selected <= list.length) {
        final id = list[selected - 1].id;
        if (!checked.remove(id)) checked.add(id);
        continue;
      }
      if (!context.mounted || !valid()) return;
      final name = await tvInput(
        context,
        '新建收藏夹',
        maxLength: 20,
        validate: (s) => s.trim().isEmpty ? '请输入名称' : null,
      );
      if (!context.mounted || !valid()) return;
      if (name == null) continue;
      final privacy = await chooseTv(context, '创建「$name」', [
        '取消',
        '创建私密收藏夹',
        '创建公开收藏夹',
      ]);
      if (privacy == null || privacy == 0 || !valid()) continue;
      final created = await FavHttp.addOrEditFolder(
        isAdd: true,
        title: name.trim(),
        privacy: privacy == 1 ? 1 : 0,
        cover: '',
        intro: '',
      );
      if (!created.isSuccess) {
        await created.toast();
        continue;
      }
      list.add(created.data);
      checked.add(created.data.id);
      cursor = 0;
    }
  } catch (_) {
    SmartDialog.showToast('未能更新收藏夹，请稍后重试');
  }
}

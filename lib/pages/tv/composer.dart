import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/search_filters.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class TvComposer {
  final Map<String, int> names = {};
  Future<String?> insert(BuildContext ctx, bool mention) async {
    try {
      if (mention) {
        final keyword = await tvInput(ctx, '@用户', hint: '输入昵称搜索');
        if (keyword == null || keyword.trim().isEmpty) return null;
        final feed = TvFeed(
          Channel.search,
          TvSearchTab.user.index,
          keyword: keyword.trim(),
        );
        await feed.load();
        if (!ctx.mounted) return null;
        if (feed.items.isEmpty) {
          SmartDialog.showToast('没有匹配的用户');
          return null;
        }
        final i = await chooseTv(ctx, '@用户', [
          for (final v in feed.items) '${v.title}    UID ${v.profile}',
        ]);
        if (i == null) return null;
        final v = feed.items[i];
        names[v.title] = v.profile!;
        return '@${v.title} ';
      }
      final packs = (await ReplyHttp.getEmoteList()).data;
      if (!ctx.mounted) return null;
      final values = {
        for (final pack in packs ?? [])
          for (final e in pack.emote ?? [])
            if (e.text?.isNotEmpty == true) e.text as String,
      }.toList();
      if (values.isEmpty) {
        SmartDialog.showToast('没有可用的表情包');
        return null;
      }
      final i = await chooseTv(ctx, '表情', values);
      if (i != null) return values[i];
    } catch (_) {
      SmartDialog.showToast('加载失败，请重试');
    }
    return null;
  }

  Map<String, int> mentions(String text) => {
    for (final e in names.entries)
      if (text.contains('@${e.key} ') || text.endsWith('@${e.key}'))
        e.key: e.value,
  };
  List<Map<String, dynamic>>? contents(String text) {
    final known = mentions(text);
    if (known.isEmpty) return null;
    final pattern = RegExp(
      '@(${known.keys.map(RegExp.escape).join("|")})(?=\\s|\$)',
    );
    final output = <Map<String, dynamic>>[];
    int start = 0;
    void add(String value, [int? id]) {
      if (value.isNotEmpty) {
        output.add({
          'raw_text': value,
          'type': id == null ? 1 : 2,
          'biz_id': id?.toString() ?? '',
        });
      }
    }

    for (final m in pattern.allMatches(text)) {
      add(text.substring(start, m.start));
      add(m.group(0)!, known[m.group(1)]);
      start = m.end;
    }
    add(text.substring(start));
    return output;
  }
}

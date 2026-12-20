import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/models_new/emote/emote.dart';
import 'package:PiliPlus/models_new/emote/package.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/search_filters.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

class TvComposer {
  final emotes = <String, TvEmote>{};
  final _packs = <TvEmotePack>[];
  int _group = 0;
  bool _loading = false;
  final Map<String, int> names = {};
  Future<String?> insert(BuildContext ctx, bool mention) async {
    final session = Accounts.mainSession;
    bool active() =>
        ctx.mounted &&
        ModalRoute.isCurrentOf(ctx) != false &&
        session == Accounts.mainSession;
    try {
      if (mention) {
        final keyword = await tvInput(ctx, '@用户', hint: '输入昵称搜索');
        if (!active() || keyword == null || keyword.trim().isEmpty) return null;
        final feed = TvFeed(
          Channel.search,
          TvSearchTab.user.index,
          keyword: keyword.trim(),
        );
        await feed.load();
        if (!ctx.mounted || !active()) return null;
        if (feed.items.isEmpty) {
          SmartDialog.showToast(feed.error ?? '没有匹配的用户');
          return null;
        }
        final i = await chooseTv(ctx, '@用户', [
          for (final v in feed.items) '${v.title}    UID ${v.profile}',
        ]);
        if (i == null || !active()) return null;
        final v = feed.items[i];
        names[v.title] = v.profile!;
        return '@${v.title} ';
      }
      if (_loading) return null;
      if (_packs.isEmpty) {
        _loading = true;
        try {
          var packs = (await ReplyHttp.getEmoteList(business: 'reply'))
              .dataOrNull;
          // The guest panel can return code 0 with packages: null.
          if (active() &&
              !(packs?.any((pack) => pack.emote?.isNotEmpty == true) ??
                  false)) {
            packs = (await ReplyHttp.getEmoteList(basicPacks: true)).data;
          }
          if (!active()) {
            return null;
          }
          for (final pack in packs ?? const <Package>[]) {
            final items = <TvEmote>[];
            for (final e in pack.emote ?? const <Emote>[]) {
              final text = e.text;
              if (text == null || text.isEmpty) continue;
              final item = TvEmote(
                text,
                pack.type == 4 ? const [] : [e.webpUrl, e.gifUrl, e.url],
                large: e.meta?.size == 2,
              );
              items.add(item);
              if (item.sources.isNotEmpty) emotes.putIfAbsent(text, () => item);
            }
            if (items.isEmpty) continue;
            final name = pack.name?.trim();
            final title = name == null || name.isEmpty
                ? (pack.type == 4 ? '颜文字' : '表情包 ${_packs.length + 1}')
                : name;
            _packs.add(
              TvEmotePack(
                title,
                TvEmote(title, [pack.url]),
                items,
                textOnly: pack.type == 4,
              ),
            );
          }
        } finally {
          _loading = false;
        }
      }
      if (_packs.isEmpty) {
        SmartDialog.showToast('没有可用的表情包');
        return null;
      }
      if (!ctx.mounted) return null;
      final choice = await showDialog<(int, TvEmote)>(
        context: ctx,
        builder: (_) => TvEmotePicker(_packs, initialPack: _group),
      );
      if (choice != null && active()) {
        _group = choice.$1;
        final item = choice.$2;
        if (item.sources.isNotEmpty) emotes[item.text] = item;
        return item.text;
      }
    } catch (_) {
      if (active()) SmartDialog.showToast('加载失败，请重试');
    }
    return null;
  }

  Map<String, int> mentions(String text) => {
    for (final e in names.entries)
      if (RegExp('@${RegExp.escape(e.key)}(?=\\s|\$)').hasMatch(text))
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

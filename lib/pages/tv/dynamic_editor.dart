import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

typedef TvDynAccount = ({int mid, String name, Object session});
typedef TvDynDraft = ({
  String text,
  bool private,
  int reply,
  int owner,
  Object session,
  String? source,
});

bool tvAutoCheckDynamic({required bool enabled, required bool private}) =>
    enabled && !private;

enum TvDynLookup { visible, missing, unknown }

enum TvDynVisibility {
  public('游客可以打开这条动态'),
  accountOnly('当前账号可以打开，游客暂时无法打开，可能仍在审核'),
  unknown('暂时无法确认，请稍后在自己的动态中复查');

  const TvDynVisibility(this.label);
  final String label;
}

Future<TvDynVisibility> tvCheckDynamic(
  Future<TvDynLookup> Function(bool guest) lookup,
) async {
  try {
    final guest = await lookup(true);
    if (guest == TvDynLookup.visible) return TvDynVisibility.public;
    if (guest == TvDynLookup.missing &&
        await lookup(false) == TvDynLookup.visible) {
      return TvDynVisibility.accountOnly;
    }
  } catch (_) {
    return TvDynVisibility.unknown;
  }
  return TvDynVisibility.unknown;
}

/// A text input never publishes. Account changes invalidate the preview.
Future<TvDynDraft?> tvComposeDraft(
  BuildContext context, {
  required TvDynAccount? Function() account,
  required Future<void> Function() login,
  required List<String> replyLabels,
  Future<String?> Function(BuildContext, bool)? insert,
  Map<String, TvEmote> emotes = const {},
  String? source,
  String? original,
}) async {
  final repost = source != null;
  final title = repost ? '转发动态' : '发布动态';
  String text = '';
  bool edit = true, private = false;
  int reply = 0;
  while (context.mounted) {
    if (edit) {
      final content = await showDialog<String>(
        context: context,
        builder: (_) => TvDraft(
          title: repost ? '转发动态 · 添加附言' : title,
          initial: text,
          insert: insert,
          emotes: emotes,
          limit: 1000,
          allowEmpty: repost,
          emptyError: '请输入动态内容',
        ),
      );
      if (!context.mounted || content == null) return null;
      text = content;
      edit = false;
    }
    final user = account();
    final visibility = private ? '仅自己可见' : '公开';
    final action = repost ? '转发' : '发布';
    final options = [
      '继续编辑',
      if (!repost) ...[visibility, replyLabels[reply]],
      user == null ? '登录后$action' : '确认$action',
      '取消',
    ];
    final preview = [
      if (text.isNotEmpty) text,
      if (repost) '转发内容\n${original ?? ""}',
    ].join('\n\n');
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => TvCommentReader(
        title: '预览 · $title',
        content: preview,
        emotes: emotes,
        actions: options,
        note: user == null
            ? '尚未登录，登录后需要再次确认'
            : '账号  ${user.name}    ·    $visibility',
      ),
    );
    if (!context.mounted ||
        selected == null ||
        selected == options.length - 1) {
      return null;
    }
    if (selected == 0) {
      edit = true;
      continue;
    }
    if (!repost && selected == 1) {
      final which = await chooseTv(context, '谁可以看', [
        '公开',
        '仅自己可见',
      ], initial: private ? 1 : 0);
      if (which != null) private = which == 1;
      continue;
    }
    if (!repost && selected == 2) {
      reply =
          await chooseTv(context, '评论设置', replyLabels, initial: reply) ?? reply;
      continue;
    }
    if (user == null) {
      await login();
      continue;
    }
    final latest = account();
    if (latest == null ||
        latest.mid != user.mid ||
        latest.session != user.session) {
      continue;
    }
    return (
      owner: user.mid,
      session: user.session,
      text: text,
      private: private,
      reply: reply,
      source: source,
    );
  }
  return null;
}

import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/http/loading_state.dart' as api;
import 'package:PiliPlus/models/common/reply/reply_option_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/tv/account.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/dynamic_editor.dart';
import 'package:PiliPlus/pages/tv/dynamic_content.dart';
import 'package:PiliPlus/pages/tv/composer.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

TvDynAccount? _account() => Accounts.main.isLogin
    ? (
        mid: Accounts.main.mid,
        name: Pref.userInfoCache?.mid == Accounts.main.mid
            ? Pref.userInfoCache?.uname ?? Accounts.main.mid.toString()
            : Accounts.main.mid.toString(),
        session: Accounts.mainSession,
      )
    : null;
Future<void> _login(BuildContext context) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const TvLogin()));

Future<TvDynVisibility> _check(String id, int owner, Object session) =>
    tvCheckDynamic((
      guest,
    ) async {
      if (Accounts.mainSession != session || _account()?.mid != owner) {
        return TvDynLookup.unknown;
      }
      final res = await DynamicsHttp.dynamicDetail(
        id: id,
        clearCookie: guest,
        asAuthor: !guest,
      );
      if (res case api.Error(:final code)) {
        return code == -404 ? TvDynLookup.missing : TvDynLookup.unknown;
      }
      final post = res.data;
      if (post.idStr?.toString() != id ||
          post.modules.moduleAuthor?.mid != owner) {
        return TvDynLookup.unknown;
      }
      return post.visible == false ? TvDynLookup.missing : TvDynLookup.visible;
    });

Future<bool> publishTvDynamic(
  BuildContext context, {
  String? source,
  String? original,
}) async {
  final composer = TvComposer();
  final draft = await tvComposeDraft(
    context,
    account: _account,
    insert: composer.insert,
    emotes: composer.emotes,
    login: () => _login(context),
    source: source,
    original: original,
    replyLabels: [for (final v in ReplyOptionType.values) v.title],
  );
  if (draft == null || !context.mounted) return false;
  bool active() =>
      _account()?.mid == draft.owner && Accounts.mainSession == draft.session;
  if (!active()) return false;
  final action = source == null ? '发布' : '转发';
  final verify = tvAutoCheckDynamic(
    enabled: Pref.enableCreateDynAntifraud,
    private: draft.private,
  );
  try {
    final result = await DynamicsHttp.createDynamic(
      mid: draft.owner,
      dynIdStr: draft.source,
      rawText: composer.mentions(draft.text).isEmpty ? draft.text : null,
      extraContent: composer.contents(draft.text),
      privatePub: draft.private ? 1 : null,
      replyOption: source == null ? ReplyOptionType.values[draft.reply] : null,
    );
    if (!result.isSuccess) {
      await result.toast();
      return false;
    }
    if (!active()) return true;
    final id = result.data?['dyn_id']?.toString();
    if (!verify || id == null || id.isEmpty) {
      SmartDialog.showToast(verify ? '已$action，未返回动态编号，暂时无法检查' : '已$action');
      return true;
    }
    SmartDialog.showToast('已$action，5 秒后检查动态可见性');
    Future<void>.delayed(const Duration(seconds: 5), () async {
      if (!active()) return;
      final visibility = await _check(id, draft.owner, draft.session);
      if (active()) {
        SmartDialog.showToast(
          '发布/转发动态反诈 · ${visibility.label}',
          displayTime: const Duration(seconds: 5),
        );
      }
    });
    return true;
  } catch (_) {
    SmartDialog.showToast('提交结果未知，请先查看自己的动态，避免重复提交');
    return false;
  }
}

Map<String, ShelfAction> tvDynamicActions(
  DynamicItemModel post,
  String text,
  VoidCallback? refresh,
) {
  final id = TvDynamicContent.postId(post);
  if (id == null) return {};
  final author = post.modules.moduleAuthor;
  final owner = _account()?.mid;
  final session = Accounts.mainSession;
  final mine = owner != null && author?.mid == owner;
  final top = author?.isTop == true || post.modules.moduleTag?.text == '置顶';
  final like = post.modules.moduleStat?.like;
  final liked = like?.status == true;
  final label = top ? '取消置顶' : '置顶动态';
  bool active() =>
      owner != null &&
      Accounts.mainSession == session &&
      _account()?.mid == owner;
  Future<void> manage(BuildContext context, bool remove) async {
    if (!mine || !active()) return;
    final title = remove ? '删除动态' : label;
    final i = await showDialog<int>(
      context: context,
      builder: (_) => TvCommentReader(
        title: title,
        content: text,
        note: remove ? '删除后无法恢复' : '将更新你个人空间中的置顶动态',
        actions: ['返回', '确认$title'],
      ),
    );
    if (i != 1 || !context.mounted || !active() || author?.mid != owner) return;
    final result = remove
        ? await MsgHttp.removeDynamic(dynIdStr: id)
        : top
        ? await DynamicsHttp.rmTop(dynamicId: id)
        : await DynamicsHttp.setTop(dynamicId: id);
    if (!result.isSuccess) {
      await result.toast();
      return;
    }
    if (!active()) return;
    SmartDialog.showToast('已完成 · $title');
    refresh?.call();
  }

  return {
    if (like != null)
      liked ? '取消点赞' : '点赞': (ctx) async {
        if (owner == null) {
          await _login(ctx);
          return;
        }
        if (!active()) return;
        final result = await DynamicsHttp.thumbDynamic(
          dynamicId: id,
          up: liked ? 2 : 1,
        );
        if (!result.isSuccess) {
          await result.toast();
          return;
        }
        if (!active()) return;
        like.status = !liked;
        like.count = ((like.count ?? 0) + (liked ? -1 : 1)).clamp(0, 1 << 53);
        SmartDialog.showToast(liked ? '已取消点赞' : '已点赞');
      },
    '转发动态': (ctx) async {
      if (await publishTvDynamic(
        ctx,
        source: id,
        original: '@${author?.name ?? "用户"}\n$text',
      )) {
        refresh?.call();
      }
    },
    if (mine) ...{
      '检查动态': (ctx) async {
        if (!active()) return;
        final result = await _check(id, owner, session);
        if (ctx.mounted && active()) {
          await readOnTv(ctx, '发布/转发动态反诈', text, note: result.label);
        }
      },
      label: (ctx) => manage(ctx, false),
      '删除动态': (ctx) => manage(ctx, true),
    },
  };
}

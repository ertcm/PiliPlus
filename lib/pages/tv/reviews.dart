import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/models/common/pgc_review_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_review/list.dart';
import 'package:PiliPlus/pages/tv/article.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/social.dart' show tvQrDialog;
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> tvReviews(
  BuildContext context,
  int mediaId,
  String title,
  double? score,
) async {
  final reload = ValueNotifier(0);
  var kind = PgcReviewType.short;
  int order = 0;
  String? cursor;
  void refresh(BuildContext ctx) {
    if (ctx.mounted && ModalRoute.isCurrentOf(ctx) == true) reload.value++;
  }

  Future<void> write(BuildContext ctx, [PgcReviewItemModel? existing]) async {
    final owner = Accounts.main.mid;
    if (!Accounts.main.isLogin || owner <= 0) {
      SmartDialog.showToast('请先登录');
      return;
    }
    if (existing != null &&
        (existing.author?.mid != owner || (existing.reviewId ?? 0) <= 0)) {
      return;
    }
    final stars = await chooseTv(ctx, '评分', [
      for (int i = 1; i <= 5; i++) '$i 星',
    ], initial: existing == null ? 0 : (existing.score - 1).clamp(0, 4));
    if (stars == null || !ctx.mounted) return;
    final text = await tvInput(
      ctx,
      existing == null ? '写短评' : '编辑短评',
      initial: existing?.content ?? '',
      maxLength: 100,
      validate: (s) => s.trim().isEmpty ? '请填写短评' : null,
    );
    if (text == null || !ctx.mounted) return;
    final ok = await tvWrite(
      ctx,
      existing == null ? '发布短评' : '修改短评',
      '$title    ${stars + 1} 星\n\n$text',
      () => existing == null
          ? PgcHttp.pgcReviewPost(
              mediaId: mediaId,
              score: (stars + 1) * 2,
              content: text,
            )
          : PgcHttp.pgcReviewMod(
              mediaId: mediaId,
              reviewId: existing.reviewId!,
              score: (stars + 1) * 2,
              content: text,
            ),
      owner: owner,
    );
    if (!ok || !ctx.mounted) return;
    if (existing == null) {
      kind = PgcReviewType.short;
      order = 1;
    }
    refresh(ctx);
  }

  ShelfEntry entry(PgcReviewItemModel item, PgcReviewType type) {
    final content = item.content?.trim() ?? '';
    final name = item.author?.uname ?? '用户';
    final mid = item.author?.mid ?? 0,
        article = item.articleId ?? 0,
        id = item.reviewId ?? 0;
    final long = type == PgcReviewType.long;
    final hasArticle = long && article > 0;
    final label = item.title?.trim() ?? '';
    final summary = label.isNotEmpty
        ? label
        : content.isNotEmpty
        ? content.replaceAll(RegExp(r'\s+'), ' ')
        : '暂无文字点评';
    final like = item.stat?.liked == 1, dislike = item.stat?.disliked == 1;
    final owner = Accounts.main.mid;
    final mine = owner > 0 && owner == mid;
    final info = [
      item.score > 0 ? '${item.score} 星' : '未评分',
      name,
      if (item.pushTimeStr?.isNotEmpty == true) item.pushTimeStr!,
      if ((item.stat?.likes ?? 0) > 0) '${item.stat!.likes} 赞',
    ].join('   ');
    return ShelfEntry(
      summary,
      id: id > 0 ? (type, id) : null,
      image: item.author?.avatar,
      avatar: true,
      info: info,
      body: content,
      verb: hasArticle ? '阅读全文' : '阅读',
      open: (ctx) => hasArticle
          ? openTvArticle(ctx, article, summary, mid)
          : readOnTv(ctx, info, content.isEmpty ? summary : content),
      actions: {
        if (mid > 0) '查看主页': (ctx) => openTvMember(ctx, mid),
        if (!long && id > 0) ...{
          if (mine) ...{
            '编辑短评': (ctx) => write(ctx, item),
            '删除短评': (ctx) async {
              if (await tvWrite(
                    ctx,
                    '删除短评',
                    '同时删除对《$title》的评分。\n\n$content',
                    () => PgcHttp.pgcReviewDel(mediaId: mediaId, reviewId: id),
                    owner: owner,
                  ) &&
                  ctx.mounted) {
                refresh(ctx);
              }
            },
          } else ...{
            if (Accounts.main.isLogin)
              for (final positive in [true, false])
                (positive
                    ? (like ? '取消点赞' : '点赞')
                    : (dislike ? '取消点踩' : '点踩')): (ctx) async {
                  final action = positive
                      ? (like ? '取消点赞' : '点赞')
                      : (dislike ? '取消点踩' : '点踩');
                  if (await tvWrite(
                        ctx,
                        action,
                        '$name\n\n$content',
                        () => positive
                            ? PgcHttp.pgcReviewLike(
                                mediaId: mediaId,
                                reviewId: id,
                              )
                            : PgcHttp.pgcReviewDislike(
                                mediaId: mediaId,
                                reviewId: id,
                              ),
                        owner: owner,
                      ) &&
                      ctx.mounted) {
                    refresh(ctx);
                  }
                },
            '举报短评': (ctx) => tvQrDialog(
              ctx,
              '举报短评',
              'https://www.bilibili.com/appeal/?reviewId=$id&type=shortComment&mediaId=$mediaId',
              '扫码进入哔哩哔哩官方举报页',
            ),
          },
        },
      },
    );
  }

  await openShelf(
    context,
    TvShelf(
      title: '评分点评   /   $title',
      reload: reload,
      tools: {
        '切换短评 / 长评': (_) async {
          kind = kind == PgcReviewType.short
              ? PgcReviewType.long
              : PgcReviewType.short;
          reload.value++;
        },
        '默认 / 最新': (_) async {
          order = 1 - order;
          reload.value++;
        },
        '写短评': write,
      },
      load: (page) async {
        final requested = (kind, order);
        final nextCursor = page == 1 ? null : cursor;
        final data = (await PgcHttp.pgcReview(
          type: kind,
          mediaId: mediaId,
          sort: order,
          next: nextCursor,
        )).data;
        if (requested != (kind, order)) return const ShelfBatch([]);
        final more =
            (data.list?.isNotEmpty ?? false) &&
            data.next?.isNotEmpty == true &&
            nextCursor != data.next;
        cursor = data.next;
        return ShelfBatch(
          [
            for (final v in data.list ?? const <PgcReviewItemModel>[])
              entry(v, kind),
          ],
          more: more,
          heading:
              '$title   /   ${score == null ? "暂无评分" : "$score 分"}   /   ${kind.label}   ·   ${order == 0 ? "默认" : "最新"}',
          summary: '菜单键切换长短评和排序    长按确认查看更多操作',
        );
      },
    ),
  );
  reload.dispose();
}

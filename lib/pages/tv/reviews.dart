import 'package:PiliPlus/http/pgc.dart';
import 'package:PiliPlus/models/common/pgc_review_type.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/utils/accounts.dart';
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
        '写短评': (ctx) async {
          final owner = Accounts.main.mid;
          final stars = await chooseTv(ctx, '评分', [
            '1 星',
            '2 星',
            '3 星',
            '4 星',
            '5 星',
          ]);
          if (stars == null || !ctx.mounted) return;
          final text = await tvInput(
            ctx,
            '写短评',
            maxLength: 100,
            validate: (s) => s.trim().isEmpty ? '请填写短评' : null,
          );
          if (text == null || !ctx.mounted) return;
          if (await tvWrite(
            ctx,
            '发布短评',
            '$title    ${stars + 1} 星\n\n$text',
            () => PgcHttp.pgcReviewPost(
              mediaId: mediaId,
              score: (stars + 1) * 2,
              content: text,
            ),
            owner: owner,
          )) {
            kind = PgcReviewType.short;
            order = 1;
            reload.value++;
          }
        },
      },
      load: (page) async {
        if (page == 1) cursor = null;
        final data = (await PgcHttp.pgcReview(
          type: kind,
          mediaId: mediaId,
          sort: order,
          next: cursor,
        )).data;
        final more =
            (data.list?.isNotEmpty ?? false) &&
            data.next?.isNotEmpty == true &&
            cursor != data.next;
        cursor = data.next;
        return ShelfBatch(
          [
            for (final v in data.list ?? [])
              ShelfEntry(
                v.title ?? v.author?.uname ?? '用户',
                image: v.author?.avatar,
                avatar: true,
                info:
                    '${v.score} 分   ${v.author?.uname ?? ""}   ${v.pushTimeStr ?? ""}',
                body: v.content ?? '',
              ),
          ],
          more: more,
          heading:
              '${score ?? "暂无评分"}   /   ${kind.label}   ·   ${order == 0 ? "默认" : "最新"}',
          summary: '按菜单键切换排序、查看长评或写短评',
        );
      },
    ),
  );
  reload.dispose();
}

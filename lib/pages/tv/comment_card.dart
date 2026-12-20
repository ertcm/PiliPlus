import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

class TvCommentCard extends StatelessWidget {
  const TvCommentCard({
    super.key,
    required this.item,
    required this.focused,
    required this.owner,
    required this.up,
    required this.time,
    required this.onOpen,
    this.onHold,
    required this.onPhoto,
    required this.onThread,
  });

  final TvComment item;
  final bool focused, owner, up;
  final String time;
  final VoidCallback? onOpen, onPhoto, onThread, onHold;
  static double get extent => 36 + 102 * TvLook.font;

  static double extentFor(TvComment item) {
    if (item.hasReplies || item.pictures.isNotEmpty) return extent;
    final text = item.text.trim();
    final short =
        text.length <= 18 &&
        !text.contains('\n') &&
        !text.contains('\r') &&
        item.emotes.isEmpty;
    return 38 + (short ? 50 : 74) * TvLook.font;
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    final photos = item.pictures;
    final name = [
      if (item.pinned) '置顶',
      if (up) 'UP 主',
      if (owner) '我',
      item.name,
    ].join('  ·  ');
    final count = item.children > 0 ? '${item.children} 条回复' : '查看回复';
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onHold,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: focused
              ? accent.withValues(alpha: .14)
              : Colors.white.withValues(alpha: .045),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            width: 2,
            color: focused ? accent : Colors.transparent,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (item.avatar?.isNotEmpty == true) ...[
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 22 * TvLook.font,
                      child: TvCover(item.avatar, avatar: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Text(time, style: const TextStyle(fontSize: 12, color: soft)),
                const SizedBox(width: 12),
                if (item.upLiked)
                  Text(
                    'UP 赞过   ',
                    style: TextStyle(color: accent, fontSize: 12),
                  ),
                Icon(
                  item.disliked
                      ? Icons.thumb_down
                      : item.liked
                      ? Icons.thumb_up
                      : Icons.thumb_up_outlined,
                  color: item.liked || item.disliked ? accent : soft,
                  size: 14,
                ),
                const SizedBox(width: 5),
                Text(
                  '${item.likes}',
                  style: TextStyle(
                    color: item.liked ? accent : soft,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TvEmoteText(
                            item.text.trim().isEmpty && photos.isNotEmpty
                                ? '图片评论'
                                : item.text.trim(),
                            maxLines: 2,
                            emotes: item.emotes,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (item.hasReplies || photos.isNotEmpty)
                          GestureDetector(
                            onTap: item.hasReplies ? onThread : onPhoto,
                            child: Row(
                              children: [
                                if (item.hasReplies)
                                  Text(
                                    '$count  ›',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: accent,
                                    ),
                                  )
                                else
                                  Text(
                                    '查看图片  ›',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: accent,
                                    ),
                                  ),
                                if (item.previewText.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TvEmoteText(
                                      item.previewText,
                                      maxLines: 1,
                                      emotes: item.previews.first.emotes,
                                      style: const TextStyle(
                                        color: soft,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (photos.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: onPhoto,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: AspectRatio(
                          aspectRatio: 1.3,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              TvPicture(photos.first, thumbnail: true),
                              if (photos.length > 1)
                                Positioned(
                                  bottom: 3,
                                  right: 3,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.black87,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        '${photos.length} 图',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TvPictureStrip extends StatelessWidget {
  const TvPictureStrip(this.pictures, {super.key});
  final List<String> pictures;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (index, url) in pictures.indexed)
        GestureDetector(
          onTap: () => showTvPictures(context, pictures, initial: index),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: pictures.length == 1 ? 310 : 102,
              height: pictures.length == 1 ? 175 : 102,
              child: TvPicture(url, thumbnail: pictures.length > 1),
            ),
          ),
        ),
    ],
  );
}

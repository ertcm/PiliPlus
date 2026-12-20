import 'package:PiliPlus/pages/tv/emotes.dart';

// The HTTP comment list escapes punctuation. gRPC replies and editor text
// are already plain text. Decode exactly one layer and never parse markup.
final _entity = RegExp(
  r'&(#(?:[0-9]{1,7}|[xX][0-9a-fA-F]{1,6})|quot|apos|amp|lt|gt|nbsp);',
);

String tvHttpComment(String text) {
  if (!text.contains('&')) return text;
  const symbols = {
    'quot': '"',
    'apos': "'",
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'nbsp': '\u00a0',
  };
  return text.replaceAllMapped(_entity, (match) {
    final token = match[1]!;
    if (symbols[token] case final symbol?) return symbol;
    final hex = token[1] == 'x' || token[1] == 'X';
    final n = int.tryParse(token.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
    if (n == null ||
        (n < 32 && n != 9 && n != 10 && n != 13) ||
        n > 0x10ffff ||
        n >= 0xd800 && n <= 0xdfff) {
      return match[0]!;
    }
    return String.fromCharCode(n);
  });
}

class TvComment {
  const TvComment({
    required this.id,
    required this.root,
    required this.author,
    required this.name,
    required this.text,
    this.emotes = const {},
    this.avatar,
    this.time,
    this.upLiked = false,
    this.children = 0,
    this.likes = 0,
    this.liked = false,
    this.disliked = false,
    this.parent = 0,
    this.dialog = 0,
    this.pinned = false,
    this.pictures = const [],
    this.previews = const [],
  });
  final int id, root, author, children, likes;
  final String name, text;
  final Map<String, TvEmote> emotes;
  final String? avatar;
  final int? time;
  final bool upLiked;
  final bool liked, disliked, pinned;
  final int parent, dialog;
  final List<String> pictures;
  final List<TvComment> previews;
  TvComment withLike(bool value) => _copy(value, value ? false : disliked);
  TvComment withDislike(bool value) => _copy(value ? false : liked, value);
  TvComment withoutReply(int replyId) => _copy(
    liked,
    disliked,
    remaining: children > 0 ? children - 1 : 0,
    replies: previews.where((item) => item.id != replyId).toList(),
  );
  TvComment _copy(
    bool value,
    bool negative, {
    int? remaining,
    List<TvComment>? replies,
  }) => TvComment(
    avatar: avatar,
    time: time,
    upLiked: upLiked,
    parent: parent,
    dialog: dialog,
    pinned: pinned,
    pictures: pictures,
    previews: replies ?? previews,
    disliked: negative,
    id: id,
    root: root,
    author: author,
    name: name,
    text: text,
    emotes: emotes,
    children: remaining ?? children,
    liked: value,
    likes: value == liked
        ? likes
        : value
        ? likes + 1
        : likes > 0
        ? likes - 1
        : 0,
  );

  int get thread => root == 0 ? id : root;
  bool get hasReplies => children > 0 || previews.isNotEmpty;
  String get previewText {
    final item = previews.firstOrNull;
    if (item == null) return '';
    return '${item.name}  ${tvReplyText(item).trim().replaceAll(RegExp(r'\s+'), ' ')}';
  }

  String get prefix => root == 0 ? '' : ' 回复 @$name : ';

  bool get opensThread => root == 0 && hasReplies;

  List<String> actions({
    required int account,
    required bool history,
    required bool inThread,
    required bool dialogue,
    required int? upMid,
  }) {
    final self = account > 0 && author == account;
    return [
      if (pictures.isNotEmpty) '查看图片',
      '查看全文',
      if (self) '检查评论可见性',
      if (!history) liked ? '取消点赞' : '点赞',
      if (!history) disliked ? '取消点踩' : '点踩',
      if (!inThread && opensThread) '进入楼中楼',
      if (!inThread && root == 0 && previews.isNotEmpty) '定位回复',
      if (!dialogue && root != 0 && dialog > 0) '查看对话',
      if (root != 0 && (history || dialogue)) '定位到楼中楼',
      if (author > 0) '查看主页',
      if (root == 0 && !history && !inThread && account > 0 && upMid == account)
        pinned ? '取消置顶' : '置顶评论',
      if (self) '删除评论' else '举报评论',
    ];
  }
}

bool tvGoodsComment(String text, Map? links, String goodsPrefix) {
  if (text.contains(goodsPrefix)) return true;
  if (links == null) return false;
  for (final entry in links.entries) {
    if (entry.key.toString().startsWith(goodsPrefix)) return true;
    final link = entry.value;
    if (link is! Map) continue;
    final extra = link['extra'];
    if (extra is Map &&
        (extra['goods_cm_control']?.toString() == '1' ||
            extra['goods_item_id'] != null ||
            extra['goods_prefetched_cache'] != null)) {
      return true;
    }
  }
  return false;
}

int tvReplyFocus(List<TvComment> comments, int? id) {
  if (comments.isEmpty) return -1;
  if (id == null) return 0;
  return comments.indexWhere((reply) => reply.id == id);
}

String tvReplyText(TvComment item) {
  if (item.text.trim().isEmpty && item.pictures.isNotEmpty) return '[图片]';
  return item.text;
}

enum VisibilityResult {
  public('游客可以看到这条评论'),
  detailOnly('游客能打开评论详情，最新列表首页未找到'),
  accountOnly('登录后可见，游客暂未看到，可能仍在审核'),
  missing('两个视角都未找到，请稍后复查'),
  incomplete('回复太多，当前检查范围内没有找到'),
  unknown('暂时无法确认，请检查网络或稍后复查');

  const VisibilityResult(this.label);
  final String label;
}

/// A failed request is not evidence that a comment has been hidden.
enum CommentLookup { found, absent, more, unknown }

Future<VisibilityResult> checkCommentVisibility({
  required Future<CommentLookup> Function(bool signedIn, int page) lookup,
  Future<bool> Function()? onLatestPage,
}) async {
  try {
    if (onLatestPage != null && await onLatestPage()) {
      return VisibilityResult.public;
    }
    for (final signedIn in [false, true]) {
      for (int page = 1; ; page++) {
        switch (await lookup(signedIn, page)) {
          case CommentLookup.found:
            if (signedIn) return VisibilityResult.accountOnly;
            return onLatestPage == null
                ? VisibilityResult.public
                : VisibilityResult.detailOnly;
          case CommentLookup.unknown:
            return VisibilityResult.unknown;
          case CommentLookup.more:
            if (page >= 5) return VisibilityResult.incomplete;
            continue;
          case CommentLookup.absent:
            break;
        }
        break;
      }
    }
    return VisibilityResult.missing;
  } catch (_) {
    return VisibilityResult.unknown;
  }
}

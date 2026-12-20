import 'dart:convert';

import 'package:PiliPlus/grpc/bilibili/im/type.pb.dart' show MsgType;
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/utils/id_utils.dart';

String tvMessageDate(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  if (seconds > 99999999999999) {
    seconds ~/= 1000000;
  } else if (seconds > 99999999999) {
    seconds ~/= 1000;
  }
  if (seconds <= 0 || seconds > 253402300799) return '';
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
      .toString()
      .substring(0, 16);
}

/// Only let image cards load Bilibili's media hosts automatically. A URL
/// inside a user-authored message is text, not an image request.
String? tvMessageImage(Object? raw) {
  if (raw is! String) return null;
  final url = tvMediaUrl(raw);
  if (url == null) return null;
  final uri = Uri.parse(url);
  if (uri.port != 443 ||
      !const [
        'hdslb.com',
        'biliimg.com',
      ].any((domain) => uri.host == domain || uri.host.endsWith('.$domain'))) {
    return null;
  }
  return url;
}

class TvMessage {
  const TvMessage(
    this.text, {
    this.photo,
    this.cover,
    this.bvid,
    this.article,
    this.live,
    this.ep,
  });
  final String text;
  final String? photo, cover, bvid;
  final int? article, live, ep;

  static TvMessage parse(int type, String raw, {bool withdrawn = false}) {
    if (withdrawn || type == MsgType.EN_MSG_TYPE_DRAW_BACK.value) {
      return const TvMessage('已撤回消息');
    }
    const unsupported = TvMessage('[暂不支持的消息类型]');
    try {
      final kind = MsgType.valueOf(type);
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return unsupported;
      String? field(String key) {
        final value = decoded[key];
        return value is String && value.trim().isNotEmpty ? value : null;
      }

      int? id(String key) {
        final value = int.tryParse('${decoded[key]}');
        return value != null && value > 0 && value <= 0x1fffffffffffff
            ? value
            : null;
      }

      if (kind == MsgType.EN_MSG_TYPE_PIC ||
          kind == MsgType.EN_MSG_TYPE_CUSTOM_FACE) {
        return TvMessage(
          kind == MsgType.EN_MSG_TYPE_PIC ? '[图片]' : '[表情]',
          photo: tvMessageImage(decoded['url']),
        );
      }
      if (kind == MsgType.EN_MSG_TYPE_TEXT) {
        return TvMessage(field('content') ?? '[空消息]');
      }
      if (kind == MsgType.EN_MSG_TYPE_TIP_MESSAGE && field('content') != null) {
        try {
          final parts = jsonDecode(field('content')!);
          if (parts is List) {
            final text = parts
                .whereType<Map>()
                .map((it) => it['text'])
                .whereType<String>()
                .join('\n');
            if (text.isNotEmpty) return TvMessage(text);
          }
        } catch (_) {}
      }
      final share = kind == MsgType.EN_MSG_TYPE_SHARE_V2;
      final video =
          kind == MsgType.EN_MSG_TYPE_VIDEO_CARD ||
          (share && decoded['source'] == 5);
      final article =
          kind == MsgType.EN_MSG_TYPE_ARTICLE_CARD ||
          (share && decoded['source'] == 6);
      final live =
          kind == MsgType.EN_MSG_TYPE_COMMON_SHARE_CARD &&
          decoded['source'] == '直播';
      final ep = share && decoded['source'] == 16;
      final text = <String>{
        ?field('title'),
        ?field('main_title'),
        ?field('text'),
        ?field('content'),
        ?field('summary'),
        ?field('description'),
        ?field('headline'),
        if (decoded['sub_cards'] case final List cards)
          for (final card in cards)
            if (card case {'title': String title}) title,
        if (decoded['attach_msg'] case {'content': String caption}) caption,
      }.join('\n');
      final bv = field('bvid');
      final aid = id('id') ?? id('aid');
      if (video && decoded['times'] == 0) return const TvMessage('内容已失效');
      final bvid = video ? IdUtils.videoId(bv, aid: aid) : null;
      final images = decoded['image_urls'];
      return TvMessage(
        text.isEmpty
            ? (kind == MsgType.EN_MSG_TYPE_PICTURE_CARD
                  ? '[图片]'
                  : video
                  ? '[视频]'
                  : live
                  ? '[直播]'
                  : article
                  ? '[专栏]'
                  : ep
                  ? '[番剧]'
                  : unsupported.text)
            : text,
        cover: video || article || live || ep
            ? tvMessageImage(
                decoded['cover'] ??
                    decoded['thumb'] ??
                    (images is List ? images.firstOrNull : null),
              )
            : null,
        photo: kind == MsgType.EN_MSG_TYPE_PICTURE_CARD
            ? tvMessageImage(decoded['pic_url'])
            : null,
        article: article ? (id('rid') ?? id('id')) : null,
        bvid: bvid,
        live: live ? id('sourceID') : null,
        ep: ep ? id('id') : null,
      );
    } catch (_) {
      return unsupported;
    }
  }
}

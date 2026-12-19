import 'package:PiliPlus/models_new/emote/meta.dart';

class Emote {
  String? webpUrl, gifUrl;
  String? text;
  String? url;
  Meta? meta;

  Emote({
    this.webpUrl,
    this.gifUrl,
    this.text,
    this.url,
    this.meta,
  });

  factory Emote.fromJson(Map<String, dynamic> json) => Emote(
    webpUrl: json['webp_url'] as String?,
    gifUrl: json['gif_url'] as String?,
    text: json['text'] as String?,
    url: json['url'] as String?,
    meta: json['meta'] == null
        ? null
        : Meta.fromJson(json['meta'] as Map<String, dynamic>),
  );
}

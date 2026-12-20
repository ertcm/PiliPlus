import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicItemModel;
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/models/dynamics/article_content_model.dart' as opus;
import 'package:PiliPlus/models_new/article/article_view/ops.dart' as delta;
import 'package:PiliPlus/pages/tv/article_content.dart';
import 'package:PiliPlus/pages/tv/live_photo.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/url_utils.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openTvArticle(
  BuildContext context,
  int id,
  String title,
  int? mid,
) => Navigator.of(context)
    .push<void>(MaterialPageRoute(builder: (_) => _TvArticle(id, title, mid)));

String _text(List<opus.Node>? nodes) =>
    nodes
        ?.map(
          (n) =>
              n.word?.words ??
              n.link?.showText ??
              n.rich?.text ??
              n.formula?.latexContent ??
              '',
        )
        .join()
        .trim() ??
    '';

Color _articleColor(opus.Node node, Color fallback, Color accent, bool panel) {
  if (node.link != null || node.rich != null) return accent;
  final value = node.word?.adaptiveColor(
    TvLook.light ? Brightness.light : Brightness.dark,
  );
  if (value == null) return fallback;
  final color = Color(value);
  final bg = panel ? TvLook.card : TvLook.base;
  final fg = Color.alphaBlend(color, bg).computeLuminance() + .05;
  final base = bg.computeLuminance() + .05;
  return (fg > base ? fg / base : base / fg) >= 4.5 ? color : fallback;
}

typedef TvArticleLink = ({
  String label,
  String? bvid,
  int? mid,
  String? opusId,
  int? room,
});

TvArticleLink? _reference(String? raw, String title) {
  if (raw == null || raw.isEmpty) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  final scheme = uri.scheme == 'bilibili';
  if (!scheme &&
      (!{'', 'http', 'https'}.contains(uri.scheme) ||
          (uri.host != 'bilibili.com' &&
              !uri.host.endsWith('.bilibili.com')))) {
    return null;
  }
  final first = uri.pathSegments.firstOrNull ?? '';
  final id = int.tryParse(first);
  int? uid, room;
  String? bvid, opusId;
  if (uri.host == 'space.bilibili.com' || scheme && uri.host == 'space') {
    uid = id;
  } else if (uri.host == 'live.bilibili.com' || scheme && uri.host == 'live') {
    room = id;
  } else if (first == 'opus' && uri.pathSegments.length > 1) {
    final value = int.tryParse(uri.pathSegments[1]);
    if (value != null && value > 0) opusId = value.toString();
  } else if (scheme && uri.host == 'video') {
    bvid = IdUtils.videoId(first, aid: id);
  } else if (first == 'video') {
    bvid = IdUtils.videoLink(uri.path);
  }
  if (bvid == null && opusId == null && (uid ?? 0) <= 0 && (room ?? 0) <= 0) {
    return null;
  }
  return (label: title, bvid: bvid, mid: uid, opusId: opusId, room: room);
}

TvArticleBlock? _card(opus.Card card) {
  final video = card.eva3Video?.info;
  final other = card.eva3Opus?.info;
  final member = card.eva3User?.info?.user;
  final title =
      video?.title ??
      card.ugc?.title ??
      card.opus?.title ??
      other?.title ??
      other?.content ??
      card.live?.title ??
      member?.name ??
      card.itemNull?.text ??
      card.common?.title ??
      card.vote?.desc ??
      card.music?.title;
  if (title == null || title.trim().isEmpty) return null;
  final bv = IdUtils.videoId(
    video?.bvid,
    aid: int.tryParse(video?.avid ?? card.ugc?.idStr ?? ''),
  );
  final mid = int.tryParse(member?.mid ?? '');
  TvArticleLink? link;
  if (bv != null ||
      (mid ?? 0) > 0 ||
      (card.live?.id ?? 0) > 0 ||
      (int.tryParse(other?.opusId ?? '') ?? 0) > 0) {
    link = (
      label: title,
      bvid: bv,
      mid: mid,
      opusId: other?.opusId,
      room: card.live?.id,
    );
  } else {
    link = _reference(
      video?.jumpUrl ??
          card.ugc?.jumpUrl ??
          card.opus?.jumpUrl ??
          other?.jumpUrl ??
          card.live?.jumpUrl ??
          card.common?.jumpUrl,
      title,
    );
  }
  final kind = link?.bvid != null
      ? '视频'
      : link?.opusId != null
      ? '图文'
      : link?.room != null
      ? '直播'
      : link?.mid != null
      ? 'UP 主'
      : null;
  return TvArticleBlock(
    kind == null ? title : '$kind    $title',
    quote: true,
    link: link,
  );
}

class TvArticleBlock {
  const TvArticleBlock(
    this.text, {
    this.heading = false,
    this.quote = false,
    this.code = false,
    this.bullet = false,
    this.image,
    this.aspect,
    this.live,
    this.link,
    this.byline = false,
    this.nodes,
    this.align,
  });
  final String text;
  final String? image, live;
  final TvArticleLink? link;
  final bool byline;
  final double? aspect;
  final bool heading, quote, code, bullet;
  final int? align;
  final List<opus.Node>? nodes;
  Widget render(BuildContext ctx) {
    final accent = tvLabelAccent(ctx);
    final color = heading
        ? accent
        : quote || byline
        ? TvLook.hint
        : TvLook.text;
    return Container(
      padding: quote || code ? const EdgeInsets.all(13) : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: code || quote ? TvLook.card : null,
        border: quote
            ? Border(left: BorderSide(color: accent, width: 3))
            : null,
      ),
      child: _richText(ctx, color, accent),
    );
  }

  Widget _richText(BuildContext ctx, Color color, Color accent) => Text.rich(
    TextSpan(
      text: nodes == null
          ? text
          : bullet
          ? '•   '
          : null,
      children: [
        for (final n in nodes ?? const <opus.Node>[])
          if (tvArticleImage(n.rich?.emoji?.url) case final String url)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Image(
                image: ResizeImage(
                  TvCover.provider(url),
                  width: 64,
                  height: 64,
                  policy: ResizeImagePolicy.fit,
                ),
                width: 27,
                height: 27,
                errorBuilder: (_, _, _) => Text(n.rich?.text ?? ''),
              ),
            )
          else
            TextSpan(
              text:
                  n.word?.words ??
                  n.rich?.text ??
                  n.link?.showText ??
                  n.formula?.latexContent,
              style: TextStyle(
                color: _articleColor(n, color, accent, quote || code),
                fontSize: heading
                    ? 23
                    : n.word == null
                    ? null
                    : (n.word!.effectiveFontSize * 1.18).clamp(14.0, 32.0),
                fontWeight:
                    n.word?.style?.bold == true || n.rich?.style?.bold == true
                    ? FontWeight.bold
                    : null,
                fontStyle:
                    n.word?.style?.italic == true ||
                        n.rich?.style?.italic == true
                    ? FontStyle.italic
                    : null,
                decoration: n.link != null
                    ? TextDecoration.underline
                    : n.word?.style?.strikethrough == true ||
                          n.rich?.style?.strikethrough == true
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
      ],
    ),
    textAlign: switch (align) {
      2 => TextAlign.center,
      3 => TextAlign.right,
      _ => TextAlign.left,
    },
    style: TextStyle(
      height: 1.65,
      fontFamily: code ? 'monospace' : null,
      fontSize: heading
          ? 23
          : byline
          ? 15
          : 19,
      fontWeight: heading ? FontWeight.bold : FontWeight.normal,
      color: color,
    ),
  );
}

Iterable<TvArticleBlock> _pictures(Iterable<opus.Pic> photos) sync* {
  for (final pic in photos) {
    final src = tvArticleImage(pic.url);
    if (src == null) continue;
    final w = pic.width ?? 0, h = pic.height ?? 0;
    final aspect = w / h;
    yield TvArticleBlock(
      pic.comment ?? '',
      image: src,
      live: pic.liveUrl != null && Pref.enableLivePhoto
          ? tvMediaUrl(pic.liveUrl)
          : null,
      aspect: w > 0 && h > 0 && aspect.isFinite && aspect >= .02
          ? aspect
          : null,
    );
  }
}

/// Short posts use the top album, long posts place images in paragraphs.
/// Keep the author's inline order and add only missing album pictures.
List<TvArticleBlock> tvOpusBlocks(DynamicItemModel doc, {String? title}) {
  final modules = doc.modules;
  final heading = modules.moduleTag?.text?.trim();
  final author = modules.moduleAuthor;
  final byline = [
    ?author?.name,
    ?(tvPublishedDate(author?.pubTs) ?? author?.pubTime),
  ].join('   ·   ');
  final blocked = modules.moduleBlocked;
  final body = _body(modules.moduleContent).toList();
  String key(String url) {
    final uri = Uri.parse(url);
    return uri.path.startsWith('/bfs/') ? uri.path.split('@').first : url;
  }

  final seen = {
    for (final row in body)
      if (row.image case final url?) key(url),
  };
  if (blocked == null) {
    final photos = modules.moduleTop?.display?.album?.pics;
    if (photos != null) {
      for (final row in _pictures(photos)) {
        if (seen.add(key(row.image!))) body.add(row);
      }
    }
  } else {
    final reason = [?blocked.title, ?blocked.hintMessage].join('\n');
    body.add(TvArticleBlock(reason.isEmpty ? '该内容暂不可见' : reason, quote: true));
  }
  if (body.isEmpty) return const [];
  return [
    if (heading != null &&
        heading.isNotEmpty &&
        heading != title &&
        body.first.text != heading)
      TvArticleBlock(heading, heading: true),
    if (byline.isNotEmpty) TvArticleBlock(byline, byline: true),
    ...body,
  ];
}

Iterable<TvArticleBlock> _body(
  List<opus.ArticleContentModel>? paragraphs, {
  bool quote = false,
}) sync* {
  if (paragraphs == null) return;
  for (final p in paragraphs) {
    final text = p.code?.content ?? _text(p.heading?.nodes ?? p.text?.nodes);
    if (text.isNotEmpty ||
        p.text?.nodes?.any((n) => tvArticleImage(n.rich?.emoji?.url) != null) ==
            true) {
      yield TvArticleBlock(
        text,
        heading: p.heading != null,
        quote: quote,
        code: p.code != null,
        nodes: p.heading?.nodes ?? p.text?.nodes,
        align: p.align ?? p.format?.align,
      );
    }
    final pictures = p.pic?.pics;
    yield* _pictures(
      pictures != null && pictures.isNotEmpty ? pictures : [?p.pic],
    );
    if (p.linkCard?.card case final card?) {
      final block = _card(card);
      if (block != null) yield block;
    }
    yield* _body(p.blockquote?.children, quote: true);
    for (final item in p.list?.items ?? const <opus.Item>[]) {
      final value = _text(item.nodes);
      if (value.isNotEmpty) {
        yield TvArticleBlock(value, nodes: item.nodes, bullet: true);
      }
    }
    for (final child in p.list?.children ?? const <opus.Child>[]) {
      yield* _body(child.children);
    }
  }
}

Future<void> openTvOpus(BuildContext context, String opusId, int mid) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _TvArticle(0, '图文', mid, opusId)),
    );
Future<List<TvArticleBlock>> _article(
  int id,
  String? direct,
  String title,
) async {
  if (direct != null) {
    final doc = (await DynamicsHttp.opusDetail(opusId: direct)).data;
    return tvOpusBlocks(doc, title: title);
  }
  final redirect = await UrlUtils.parseRedirectUrl(
    'https://www.bilibili.com/read/cv$id/',
  );
  final opusId = RegExp(r'/opus/(\d+)').firstMatch(redirect ?? '')?.group(1);
  if (opusId != null) {
    try {
      final doc = (await DynamicsHttp.opusDetail(opusId: opusId)).dataOrNull;
      if (doc != null) {
        final paragraphs = tvOpusBlocks(doc, title: title);
        if (paragraphs.isNotEmpty) return paragraphs;
      }
    } catch (_) {
      // Old articles can still be read through the article endpoint.
    }
  }
  final data = (await DynamicsHttp.articleView(cvId: id)).data;
  final paragraphs = _body(data.opus?.content).toList();
  if (paragraphs.isNotEmpty) return paragraphs;
  if (data.type == 3 && data.ops?.isNotEmpty == true) {
    final out = StringBuffer();
    void flush() {
      for (final line in out.toString().split('\n')) {
        if (line.trim().isNotEmpty) paragraphs.add(TvArticleBlock(line));
      }
      out.clear();
    }

    for (final op in data.ops!) {
      if (op.insert case final String text) {
        out.write(text);
      } else if (op.insert case final delta.Insert insert) {
        final card = insert.card;
        final url = tvArticleImage(card?.url);
        final label = card?.alt;
        if (url != null) {
          flush();
          paragraphs.add(
            TvArticleBlock(label is String ? label : '', image: url),
          );
        } else if (label is String) {
          out.write(label);
        }
      }
    }
    flush();
    if (paragraphs.isNotEmpty) return paragraphs;
  }
  return [
    for (final v in tvArticleHtml(data.content ?? ''))
      TvArticleBlock(v.text, image: v.image, heading: v.heading),
  ];
}

class _TvArticle extends StatefulWidget {
  const _TvArticle(this.id, this.title, this.mid, [this.opusId]);
  final String? opusId;
  final String title;
  final int id;
  final int? mid;
  @override
  State<_TvArticle> createState() => _TvArticleState();
}

class _TvArticleState extends State<_TvArticle> {
  final scroll = ScrollController();
  final _viewport = GlobalKey();
  final _images = <int, GlobalKey>{};
  List<TvArticleBlock>? parts;
  List<String> live = const [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<TvArticleBlock> result;
    try {
      result = await _article(widget.id, widget.opusId, widget.title);
    } catch (_) {
      result = const [];
    }
    if (!mounted) return;
    setState(() {
      parts = result;
      _images.clear();
      _links.clear();
      for (final (i, part) in result.indexed) {
        if (part.image != null) _images[i] = GlobalKey();
        if (part.link case final link?) _links.add(link);
        for (final node in part.nodes ?? const <opus.Node>[]) {
          final link = _reference(
            node.link?.link ?? node.rich?.jumpUrl,
            node.link?.showText ?? node.rich?.text ?? '相关内容',
          );
          if (link != null) _links.add(link);
        }
      }
      _links.removeWhere((v) => v.opusId != null && v.opusId == widget.opusId);
      live = {for (final p in result) ?p.live}.toList();
    });
  }

  // Pick the picture nearest the center of the visible page, not the first
  // image in a long article. Both coordinates include the TV stage scaling.
  int _nearest() {
    final box = _viewport.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return 0;
    final y = box.localToGlobal(box.size.center(Offset.zero)).dy;
    int index = 0;
    double distance = double.infinity;
    for (final (i, key) in _images.values.indexed) {
      final node = key.currentContext?.findRenderObject();
      if (node is! RenderBox || !node.hasSize) continue;
      final top = node.localToGlobal(Offset.zero).dy;
      final bottom = node.localToGlobal(Offset(0, node.size.height)).dy;
      final d = y < top
          ? top - y
          : y > bottom
          ? y - bottom
          : 0.0;
      if (d < distance) {
        distance = d;
        index = i;
      }
    }
    return index;
  }

  final _links = <TvArticleLink>{};

  Future<void> _related() async {
    final links = _links.toList();
    final member = (widget.mid ?? 0) > 0;
    if (links.isEmpty) {
      if (member) await openTvMember(context, widget.mid!);
      return;
    }
    final i = await chooseTv(context, '图文 · 相关内容', [
      if (member) '作者主页',
      for (final link in links)
        '${link.bvid != null
            ? '视频'
            : link.mid != null
            ? 'UP 主'
            : link.room != null
            ? '直播'
            : '图文'}    ${link.label}',
    ]);
    if (!mounted || i == null) return;
    if (member && i == 0) {
      await openTvMember(context, widget.mid!);
      return;
    }
    final link = links[member ? i - 1 : i];
    if (link.bvid case final bv?) {
      await playTvVideo(context, bv, title: link.label);
    } else if ((link.mid ?? 0) > 0) {
      await openTvMember(context, link.mid!);
    } else if ((link.room ?? 0) > 0) {
      PageUtils.toLiveRoom(link.room!);
    } else if (link.opusId != null && link.opusId != widget.opusId) {
      await openTvOpus(context, link.opusId!, 0);
    }
  }

  void _live() {
    if (live.isEmpty || _images.isEmpty) return;
    final picture = _images.keys.elementAt(_nearest());
    final index = live.indexOf(parts![picture].live ?? '');
    tvLivePhoto(context, live, initial: index < 0 ? 0 : index);
  }

  void _gallery([int? block]) {
    if (_images.isEmpty || parts == null) return;
    showTvPictures(
      context,
      [for (final i in _images.keys) parts![i].image!],
      initial: block == null
          ? _nearest()
          : _images.keys.toList().indexOf(block),
    );
  }

  Widget _picture(int index, TvArticleBlock block) {
    Widget image = TvPicture(block.image!, inline: true);
    if (block.aspect case final aspect?) {
      image = AspectRatio(aspectRatio: aspect, child: image);
    }
    return GestureDetector(
      key: _images[index],
      onTap: () => _gallery(index),
      onLongPress: block.live == null
          ? null
          : () => tvLivePhoto(context, [block.live!]),
      child: block.live == null
          ? image
          : Stack(
              children: [
                image,
                const Positioned(
                  top: 12,
                  left: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        '实况',
                        style: TextStyle(color: Colors.white, fontSize: 14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _key(TvKey key) {
    if (key == TvKey.back) {
      Navigator.of(context).pop();
    } else if (key == TvKey.ok && _images.isNotEmpty) {
      _gallery();
    } else if ((key == TvKey.menu || key == TvKey.ok && scroll.hasClients) &&
        (_links.isNotEmpty || (widget.mid ?? 0) > 0)) {
      _related();
    } else if (key == TvKey.play && live.isNotEmpty) {
      _live();
    } else if (!scroll.hasClients) {
      if (key == TvKey.ok && parts?.isEmpty == true) {
        setState(() => parts = null);
        _load();
      }
    } else {
      final offset = switch (key) {
        TvKey.down => 105.0,
        TvKey.up => -105.0,
        TvKey.left ||
        TvKey.previous => -scroll.position.viewportDimension * .87,
        TvKey.right || TvKey.next => scroll.position.viewportDimension * .87,
        _ => 0.0,
      };
      if (offset != 0) {
        scroll.animateTo(
          (scroll.offset + offset).clamp(0.0, scroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 142),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    onHold: live.isEmpty ? null : _live,
    child: TvBackdrop(
      child: TvStage(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 60),
          child: Column(
            children: [
              SizedBox(
                height: 68,
                child: Row(
                  children: [
                    Icon(Icons.article_outlined, color: tvLabelAccent(context)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    Text(
                      [
                        '上下滚动',
                        '左右翻页',
                        if (_images.isNotEmpty) '确认 看图',
                        if (live.isNotEmpty) '长按 实况',
                        if (_links.isNotEmpty)
                          '菜单 相关内容'
                        else if ((widget.mid ?? 0) > 0)
                          '菜单 查看主页',
                      ].join('    '),
                      style: TextStyle(fontSize: 14, color: TvLook.hint),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Builder(
                  builder: (_) {
                    final parts = this.parts;
                    if (parts == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (parts.isEmpty) {
                      return const Center(
                        child: Text('暂时无法读取正文    确认重试    返回退出'),
                      );
                    }
                    return Scrollbar(
                      key: _viewport,
                      controller: scroll,
                      thumbVisibility: true,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(36, 5, 36, 42),
                        controller: scroll,
                        itemCount: parts.length,
                        itemBuilder: (_, i) {
                          final p = parts[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 15),
                            child: p.image == null
                                ? p.render(context)
                                : Column(
                                    children: [
                                      _picture(i, p),
                                      if (p.text.isNotEmpty)
                                        Text(
                                          p.text,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: TvLook.hint,
                                          ),
                                        ),
                                    ],
                                  ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

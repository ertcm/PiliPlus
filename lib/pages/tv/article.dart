import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/models/dynamics/article_content_model.dart' as opus;
import 'package:PiliPlus/pages/tv/article_content.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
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

class _ArticleBlock {
  const _ArticleBlock(
    this.text, {
    this.heading = false,
    this.quote = false,
    this.code = false,
    this.bullet = false,
    this.image,
    this.nodes,
    this.align,
  });
  final String text;
  final String? image;
  final bool heading, quote, code, bullet;
  final int? align;
  final List<opus.Node>? nodes;
  Widget render(BuildContext ctx) {
    final accent = TvLook.light ? ColorScheme.of(ctx).primary : tvAccent(ctx);
    final color = heading
        ? accent
        : quote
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
              child: Image.network(
                url,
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
                color: n.link != null || n.rich != null
                    ? accent
                    : n.word?.adaptiveColor(
                            TvLook.light ? Brightness.light : Brightness.dark,
                          ) !=
                          null
                    ? Color(
                        n.word!.adaptiveColor(
                          TvLook.light ? Brightness.light : Brightness.dark,
                        )!,
                      )
                    : color,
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
                decoration: n.link != null ? TextDecoration.underline : null,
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
      fontSize: heading ? 23 : 19,
      fontWeight: heading ? FontWeight.bold : FontWeight.normal,
      color: color,
    ),
  );
}

Iterable<_ArticleBlock> _body(
  List<opus.ArticleContentModel>? paragraphs, {
  bool quote = false,
}) sync* {
  if (paragraphs == null) return;
  for (final p in paragraphs) {
    final text = p.code?.content ?? _text(p.heading?.nodes ?? p.text?.nodes);
    if (text.isNotEmpty) {
      yield _ArticleBlock(
        text,
        heading: p.heading != null,
        quote: quote,
        code: p.code != null,
        nodes: p.heading?.nodes ?? p.text?.nodes,
        align: p.align,
      );
    }
    for (final pic in p.pic?.pics ?? const <opus.Pic>[]) {
      final src = tvArticleImage(pic.url);
      if (src != null) {
        yield _ArticleBlock(pic.comment ?? '', image: src);
      }
    }
    yield* _body(p.blockquote?.children, quote: true);
    for (final item in p.list?.items ?? const <opus.Item>[]) {
      final value = _text(item.nodes);
      if (value.isNotEmpty) {
        yield _ArticleBlock(value, nodes: item.nodes, bullet: true);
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
Future<List<_ArticleBlock>> _article(int id, String? direct) async {
  if (direct != null) {
    final doc = (await DynamicsHttp.opusDetail(opusId: direct)).data;
    return _body(doc.modules.moduleContent).toList();
  }
  final redirect = await UrlUtils.parseRedirectUrl(
    'https://www.bilibili.com/read/cv$id/',
  );
  final opusId = RegExp(r'/opus/(\d+)').firstMatch(redirect ?? '')?.group(1);
  if (opusId != null) {
    final doc = (await DynamicsHttp.opusDetail(opusId: opusId)).dataOrNull;
    final paragraphs = _body(doc?.modules.moduleContent).toList();
    if (paragraphs.isNotEmpty) return paragraphs;
  }
  final data = (await DynamicsHttp.articleView(cvId: id)).data;
  final paragraphs = _body(data.opus?.content).toList();
  if (paragraphs.isNotEmpty) return paragraphs;
  if (data.type == 3 && data.ops?.isNotEmpty == true) {
    final out = StringBuffer();
    for (final op in data.ops!) {
      if (op.insert case final String text) out.write(text);
    }
    for (final line in out.toString().split('\n')) {
      if (line.trim().isNotEmpty) {
        paragraphs.add(_ArticleBlock(line));
      }
    }
    if (paragraphs.isNotEmpty) return paragraphs;
  }
  return [
    for (final v in tvArticleHtml(data.content ?? ''))
      _ArticleBlock(v.text, image: v.image, heading: v.heading),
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
  late Future<List<_ArticleBlock>> content = _article(widget.id, widget.opusId);
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _key(TvKey key) {
    if (key == TvKey.back) {
      Navigator.of(context).pop();
    } else if ((key == TvKey.menu || key == TvKey.ok && scroll.hasClients) &&
        (widget.mid ?? 0) > 0) {
      openTvMember(context, widget.mid!);
    } else if (!scroll.hasClients) {
      if (key == TvKey.ok) {
        setState(() => content = _article(widget.id, widget.opusId));
      }
    } else {
      final offset = switch (key) {
        TvKey.down => 105.0,
        TvKey.up => -105.0,
        TvKey.left => -scroll.position.viewportDimension * .87,
        TvKey.right => scroll.position.viewportDimension * .87,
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
                    Icon(Icons.article_outlined, color: tvAccent(context)),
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
                      '上下滚动    左右翻页${(widget.mid ?? 0) > 0 ? "    菜单 查看主页" : ""}',
                      style: const TextStyle(fontSize: 14, color: soft),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: FutureBuilder<List<_ArticleBlock>>(
                  future: content,
                  builder: (_, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final parts = snapshot.data;
                    if (parts == null || parts.isEmpty) {
                      return const Center(
                        child: Text('暂时无法读取正文    确认重试    返回退出'),
                      );
                    }
                    return Scrollbar(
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
                                      Image.network(
                                        p.image!,
                                        cacheWidth: 1080,
                                        fit: BoxFit.contain,
                                        headers: const {
                                          'referer':
                                              'https://www.bilibili.com/',
                                        },
                                        errorBuilder: (_, _, _) => const Text(
                                          '图片加载失败',
                                          style: TextStyle(color: soft),
                                        ),
                                      ),
                                      if (p.text.isNotEmpty)
                                        Text(
                                          p.text,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            color: soft,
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

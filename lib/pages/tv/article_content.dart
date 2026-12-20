import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

typedef TvArticlePart = ({String text, String? image, bool heading});

String? tvArticleCover(List<String>? urls) {
  for (final url in urls ?? const <String>[]) {
    final image = tvArticleImage(url);
    if (image != null) return image;
  }
  return null;
}

String? tvArticleImage(String? url) {
  final path = url?.trim() ?? '';
  if (path.isEmpty) return null;
  final src = path.startsWith('//')
      ? 'https:$path'
      : path.replaceFirst('http://', 'https://');
  final uri = Uri.tryParse(src);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443 ||
      !(uri.host.endsWith('.hdslb.com') || uri.host.endsWith('.biliimg.com'))) {
    return null;
  }
  return src;
}

/// Read legacy HTML as text and images. Never open the embedded web page.
List<TvArticlePart> tvArticleHtml(String source) {
  final parts = <TvArticlePart>[];
  final buffer = StringBuffer();
  bool heading = false;
  void flush() {
    final text = buffer.toString().trim();
    if (text.isNotEmpty) parts.add((text: text, image: null, heading: heading));
    buffer.clear();
  }

  void visit(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(node.data);
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName;
    if (const {
      'style',
      'script',
      'noscript',
      'iframe',
      'video',
      'audio',
    }.contains(tag)) {
      return;
    }
    if (tag == 'br') {
      buffer.writeln();
      return;
    }
    if (tag == 'img') {
      final image = tvArticleCover([
        for (final key in ['data-src', 'data-original', 'src'])
          ?node.attributes[key],
      ]);
      if (image != null) {
        flush();
        parts.add((
          text: node.attributes['alt'] ?? '',
          image: image,
          heading: false,
        ));
      } else {
        buffer.write(node.attributes['alt'] ?? '');
      }
      return;
    }
    final title = const {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'}.contains(tag);
    final block =
        title ||
        const {
          'p',
          'div',
          'li',
          'blockquote',
          'pre',
          'figure',
          'figcaption',
          'tr',
        }.contains(tag);
    if (block) flush();
    if ((tag == 'td' || tag == 'th') && buffer.isNotEmpty) buffer.write('    ');
    if (tag == 'li') buffer.write('•  ');
    final old = heading;
    if (title) heading = true;
    for (final child in node.nodes) {
      visit(child);
    }
    if (block) flush();
    heading = old;
  }

  for (final node in html.parseFragment(source).nodes) {
    visit(node);
  }
  flush();
  return parts;
}

import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/buffering.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

String? tvMediaUrl(String? raw) {
  var value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('//')) value = 'https:$value';
  if (RegExp(r'^i\d+\.hdslb\.com/', caseSensitive: false).hasMatch(value)) {
    value = 'https://$value';
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !const {'http', 'https'}.contains(uri.scheme)) {
    return null;
  }
  return uri.scheme == 'http' ? uri.replace(scheme: 'https').toString() : value;
}

List<String> tvLivePhotoSources(Iterable<String> urls) => {
  for (final url in urls) ?tvMediaUrl(url),
}.toList();

/// Only apply the Bilibili image service's suffixes to public, unsigned URLs.
/// Some older pictures work only at the original path, others only as WebP.
List<String> tvPictureSources(String raw, {required bool thumbnail}) {
  final url = tvMediaUrl(raw);
  if (url == null) return const [];
  final uri = Uri.parse(url);
  if (!uri.host.endsWith('.hdslb.com') || uri.hasQuery || uri.hasFragment) {
    return [url];
  }
  final original = url.replaceFirst(
    RegExp(r'@(?:\d+[a-z]_?)+\.(?:webp|jpg|png|avif)$', caseSensitive: false),
    '',
  );
  final preview = thumbnail ? '@240w_240h_1c.webp' : '@1600w_85q.webp';
  return <String>{
    '$original$preview',
    original,
    url,
    if (!thumbnail) '$original@85q.webp',
  }.toList();
}

/// Panning is limited to the visible image, not the surrounding letterbox.
Offset tvPhotoOffset(
  Size viewport,
  Size decoded,
  double zoom,
  Alignment focus,
) {
  final fit = applyBoxFit(BoxFit.contain, decoded, viewport).destination;
  final dx = math.max(0.0, fit.width * zoom - viewport.width);
  final dy = math.max(0.0, fit.height * zoom - viewport.height);
  return Offset(-focus.x * dx / 2, -focus.y * dy / 2);
}

class TvPicture extends StatelessWidget {
  const TvPicture(
    this.url, {
    super.key,
    this.thumbnail = false,
    this.inline = false,
    this.onRetry,
    this.zoom = 1,
    this.origin = Alignment.center,
  });
  final String url;
  final bool thumbnail, inline;
  final VoidCallback? onRetry;
  final double zoom;
  final Alignment origin;

  Widget _frame(BuildContext context, Widget image, int? frame, bool sync) {
    if (frame == null) {
      if (inline) {
        return const SizedBox(height: 96, child: TvBuffering(busy: true));
      }
      return thumbnail
          ? const ColoredBox(color: surface)
          : const TvBuffering(busy: true);
    }
    if (zoom <= 1 || image is! RawImage || image.image == null) return image;
    final size = Size(
      image.image!.width.toDouble(),
      image.image!.height.toDouble(),
    );
    return LayoutBuilder(
      builder: (_, bounds) => Transform.translate(
        offset: tvPhotoOffset(bounds.biggest, size, zoom, origin),
        child: Transform.scale(scale: zoom, child: image),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sources = tvPictureSources(url, thumbnail: thumbnail);
    Widget attempt(int i) {
      if (i == sources.length) {
        if (inline) {
          return SizedBox(
            height: 72,
            child: Center(
              child: Text(
                '图片暂时无法加载，按确认查看原图',
                style: TextStyle(color: TvLook.hint),
              ),
            ),
          );
        }
        if (thumbnail) {
          return const ColoredBox(
            color: surface,
            child: Icon(Icons.broken_image_outlined, color: soft),
          );
        }
        return Center(
          child: GestureDetector(
            onTap: onRetry,
            child: const Text(
              '图片加载失败，按菜单键重试',
              style: TextStyle(color: Colors.white),
            ),
          ),
        );
      }
      final src = sources[i];
      return Image(
        key: ValueKey(src),
        image: ResizeImage(
          TvCover.provider(src),
          width: thumbnail
              ? 240
              : inline
              ? 1280
              : 2160,
          height: thumbnail
              ? 240
              : inline
              ? 2400
              : 3200,
          policy: ResizeImagePolicy.fit,
        ),
        fit: thumbnail ? BoxFit.cover : BoxFit.contain,
        excludeFromSemantics: zoom > 1,
        frameBuilder: _frame,
        errorBuilder: (_, _, _) => attempt(i + 1),
      );
    }

    return attempt(0);
  }
}

Future<void> showTvPictures(
  BuildContext context,
  List<String> urls, {
  int initial = 0,
}) {
  if (urls.isEmpty) return Future.value();
  return showDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (_) => TvGallery(urls: urls, initial: initial),
  );
}

class TvGallery extends StatefulWidget {
  const TvGallery({super.key, required this.urls, this.initial = 0})
    : assert(urls.length > 0);
  final List<String> urls;
  final int initial;
  @override
  State<TvGallery> createState() => _TvGalleryState();
}

class _TvGalleryState extends State<TvGallery> {
  late int index = widget.initial.clamp(0, widget.urls.length - 1);
  int zoom = 1, retries = 0;
  Alignment origin = Alignment.center;

  void _retry() => setState(() {
    retries++;
    zoom = 1;
    origin = Alignment.center;
  });

  void _key(TvKey key) {
    if (key == TvKey.back && zoom == 1) {
      Navigator.of(context).pop();
      return;
    }
    if (key == TvKey.menu) return _retry();
    setState(() {
      if (key == TvKey.ok || key == TvKey.back) {
        zoom = key == TvKey.back || zoom == 4 ? 1 : zoom * 2;
        if (zoom == 1) origin = Alignment.center;
        return;
      }
      final dx = key == TvKey.left
          ? -1
          : key == TvKey.right
          ? 1
          : 0;
      final dy = key == TvKey.up
          ? -1
          : key == TvKey.down
          ? 1
          : 0;
      if (zoom == 1) {
        index = (index + dx + dy).clamp(0, widget.urls.length - 1);
      } else {
        origin = Alignment(
          (origin.x + dx / zoom).clamp(-1.0, 1.0),
          (origin.y + dy / zoom).clamp(-1.0, 1.0),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: Material(
      color: Colors.black,
      child: GestureDetector(
        onDoubleTap: () => _key(.ok),
        onHorizontalDragEnd: (event) {
          if ((event.primaryVelocity ?? 0).abs() > 70) {
            _key(event.primaryVelocity! < 0 ? .right : .left);
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: TvPicture(
                widget.urls[index],
                key: ValueKey((index, retries)),
                onRetry: _retry,
                zoom: zoom.toDouble(),
                origin: origin,
              ),
            ),
            TvStage(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Text(
                    '${index + 1} / ${widget.urls.length}     ${zoom == 1 ? '← → 切换图片     确认 放大     返回 关闭' : '$zoom×     方向键移动     确认 ${zoom == 2 ? '放大' : '还原'}     返回 还原'}',
                    style: const TextStyle(
                      backgroundColor: Colors.black54,
                      color: Colors.white,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

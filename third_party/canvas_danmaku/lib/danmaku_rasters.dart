part of 'danmaku_screen.dart';

// The screen clears the cache when font metrics, stroke or pixel ratio change.
// Keep visual data only. Never retain IDs, authors or timing in the cache.
typedef _TextKey = (String, Color, int?, bool);
typedef _Raster = ({ui.Image image, double width, double height});

class _DanmakuRasters {
  final _entries = <_TextKey, _Raster>{};
  static const _maxPixels = 1024 * 1024;
  int _pixels = 0;

  _TextKey? keyFor(DanmakuContentItem item) =>
      item.selfSend || item.text.length > 256
      ? null
      : (item.text, item.color, item.count, item.isColorful);

  _Raster? lookup(_TextKey? key) {
    if (key == null) return null;
    final entry = _entries.remove(key);
    if (entry != null) _entries[key] = entry;
    return entry;
  }

  void remember(_TextKey key, _Raster entry) {
    final image = entry.image;
    final pixels = image.width * image.height;
    // Avoid evicting a screenful of common short phrases for one long line.
    if (pixels > _maxPixels ~/ 8) return;
    while (_pixels + pixels > _maxPixels || _entries.length >= 128) {
      final oldest = _entries.remove(_entries.keys.first)!.image;
      _pixels -= oldest.width * oldest.height;
      oldest.dispose();
    }
    _entries[key] = (
      image: image.clone(),
      width: entry.width,
      height: entry.height,
    );
    _pixels += pixels;
  }

  void clear() {
    for (final entry in _entries.values) {
      entry.image.dispose();
    }
    _entries.clear();
    _pixels = 0;
  }
}

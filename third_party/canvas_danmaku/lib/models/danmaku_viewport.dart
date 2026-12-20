import 'dart:ui' show Rect, Offset;

/// Three disjoint horizontal strips. Empty strips are allowed.
/// A record gives painters value equality across unrelated HUD rebuilds.
typedef DanmakuViewport = ({Rect top, Rect middle, Rect bottom});

extension DanmakuRegions on DanmakuViewport {
  DanmakuViewport shift(Offset by) =>
      (top: top.shift(by), middle: middle.shift(by), bottom: bottom.shift(by));

  bool contains(Offset point) =>
      middle.contains(point) || top.contains(point) || bottom.contains(point);

  bool encloses(Rect rect) =>
      _inside(middle, rect) || _inside(top, rect) || _inside(bottom, rect);

  static bool _inside(Rect band, Rect rect) =>
      rect.top >= band.top &&
      rect.bottom <= band.bottom &&
      rect.left >= band.left &&
      rect.right <= band.right;
}

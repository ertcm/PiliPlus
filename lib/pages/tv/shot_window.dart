import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Bound the decoded contact sheet to roughly 1.5 megapixels, even for
/// tall portrait grids. Scale both axes together.
({int width, int height}) tvShotDecodeSize({
  required int columns,
  required int rows,
  required double aspect,
}) {
  final ratio = aspect.isFinite ? aspect.clamp(.5, 2.5) : 16 / 9;
  final width = columns.clamp(1, 128) * 150;
  final height = rows.clamp(1, 128) * 150 / ratio;
  final scale = math.min(
    1.0,
    math.min(
      1600 / math.max(width, height),
      math.sqrt(1500000 / (width * height)),
    ),
  );
  return (
    width: math.max(1, (width * scale).round()),
    height: math.max(1, (height * scale).round()),
  );
}

/// Discard full sheets as soon as they leave the short look-back window.
/// The normal image cache is shared with cover art, avatars and emoji.
class TvShotSheets {
  final _recent = <ImageProvider>{};

  ImageProvider track(ImageProvider sheet) {
    _recent
      ..remove(sheet)
      ..add(sheet);
    if (_recent.length > 3) {
      final old = _recent.first;
      _recent.remove(old);
      unawaited(_evict(old));
    }
    return sheet;
  }

  Future<void> _evict(ImageProvider sheet) async {
    try {
      final key = await sheet.obtainKey(ImageConfiguration.empty);
      // A short back-and-forth may have made the sheet current again.
      if (!_recent.contains(sheet)) {
        PaintingBinding.instance.imageCache.evict(key, includeLive: false);
      }
    } catch (_) {
      // Missing preview data must not interrupt a seek.
    }
  }

  void clear() {
    final previous = _recent.toList(growable: false);
    _recent.clear();
    for (final sheet in previous) {
      unawaited(_evict(sheet));
    }
  }
}

/// A thumbnail sheet can be several megapixels. Skip sheets that the user
/// crosses in a single accelerated step. A released key always loads the
/// current sheet immediately, without waiting for an earlier download.
class TvShotWindow extends StatefulWidget {
  const TvShotWindow({
    super.key,
    required this.sheet,
    required this.width,
    required this.height,
    required this.fast,
    required this.forward,
    required this.frame,
    this.isCached,
    this.distance,
    this.position,
  });
  final Object sheet;
  final double width, height;
  final bool fast, forward;
  final String? distance;
  final int? position;
  final WidgetBuilder frame;
  final Future<bool> Function()? isCached;
  @override
  State<TvShotWindow> createState() => _TvShotWindowState();
}

class _TvShotWindowState extends State<TvShotWindow> {
  Timer? _delay;
  @override
  void initState() {
    super.initState();
    if (widget.fast) _wait();
  }

  void _wait() {
    _delay?.cancel();
    final pending = _delay = Timer(const Duration(milliseconds: 320), () {
      if (mounted) setState(() => _delay = null);
    });
    if (widget.isCached case final cached?) _checkCache(pending, cached);
  }

  Future<void> _checkCache(
    Timer pending,
    Future<bool> Function() cached,
  ) async {
    try {
      if (await cached() && mounted && identical(pending, _delay)) {
        pending.cancel();
        setState(() => _delay = null);
      }
    } catch (_) {
      // Fall back to the ordinary delayed image request.
    }
  }

  @override
  void didUpdateWidget(TvShotWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.fast) {
      _delay?.cancel();
      _delay = null;
    } else if (oldWidget.sheet != widget.sheet ||
        _delay != null && widget.position != oldWidget.position) {
      _wait();
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.forward
                        ? Icons.fast_forward_rounded
                        : Icons.fast_rewind_rounded,
                    size: 32,
                    color: Colors.white70,
                  ),
                  if (widget.distance case final label?)
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_delay == null) widget.frame(context),
      ],
    ),
  );
}

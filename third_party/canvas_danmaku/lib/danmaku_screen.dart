import 'dart:math';
import 'dart:ui' as ui show Image;

import 'package:canvas_danmaku/danmaku_controller.dart';
import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:canvas_danmaku/models/danmaku_item.dart';
import 'package:canvas_danmaku/models/danmaku_option.dart';
import 'package:canvas_danmaku/models/danmaku_viewport.dart';
import 'package:canvas_danmaku/scroll_danmaku_painter.dart';
import 'package:canvas_danmaku/special_danmaku_painter.dart';
import 'package:canvas_danmaku/static_danmaku_painter.dart';
import 'package:canvas_danmaku/utils/utils.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:piliplus_share/video_box_constraints.dart';

part 'custom_paint.dart';
part 'danmaku_rasters.dart';

class DanmakuScreen<T> extends StatefulWidget {
  const DanmakuScreen({
    super.key,
    required this.createdController,
    required this.option,
    this.viewport,
    this.opacity = 1,
  });

  // 创建Screen后返回控制器
  final ValueChanged<DanmakuController<T>> createdController;
  final DanmakuOption option;
  final double opacity;

  /// Optional visible regions in screen coordinates. Changing them never
  /// rebuilds the controller or resets the positions of existing items.
  final DanmakuViewport? viewport;

  /// Used by the track allocator and the TV control bar. Keep both aligned
  /// to the actual rounded font metrics, even at a fractional line height.
  static double measureRowHeight(DanmakuOption option) {
    final painter = TextPainter(
      text: TextSpan(
        text: '弹幕',
        style: TextStyle(fontSize: option.fontSize, height: option.lineHeight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  State<DanmakuScreen<T>> createState() => _DanmakuScreenState<T>();
}

class _DanmakuScreenState<T> extends State<DanmakuScreen<T>>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _rasters = _DanmakuRasters();
  String? _family;

  @override
  void didHaveMemoryPressure() => _rasters.clear();

  /// 视图宽度
  double _viewWidth = 0;
  double _viewHeight = 0;
  double devicePixelRatio = 1;

  /// 弹幕配置
  late DanmakuOption _option;

  /// 滚动弹幕
  final _scrollDanmakuItems = <List<DanmakuItem<T>>>[];

  /// 静态弹幕
  final _staticDanmakuItems = ListValueNotifier(<DanmakuItem<T>?>[]);

  /// 高级弹幕
  final _specialDanmakuItems = <DanmakuItem<T>>[];

  bool get _isEmpty =>
      _scrollDanmakuItems.every((list) => list.isEmpty) &&
      _staticDanmakuItems.value.nonNulls.isEmpty &&
      _specialDanmakuItems.isEmpty;

  /// 弹幕高度
  double _danmakuHeight = 0;

  /// 弹幕轨道数
  int _trackCount = 0;

  late final _random = Random();

  late final Ticker _ticker;
  // A frame changes only the image positions. Notify the render objects
  // directly, keeping layout and the widget tree out of the animation loop.
  final _scrollClock = ValueNotifier<int>(0);
  final _specialClock = ValueNotifier<int>(0);
  int _nowUs = 0;
  int _lastTickUs = 0;
  int get _now => _nowUs ~/ Duration.microsecondsPerMillisecond;

  /// 运行状态
  bool _running = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _option = widget.option;
    DmUtils.updateSelfSendPaint(_option.strokeWidth);

    _danmakuHeight = DanmakuScreen.measureRowHeight(_option);

    _ticker = createTicker(_tick);

    widget.createdController(
      DanmakuController<T>(
        addDanmaku: _addDanmaku,
        updateOption: _updateOption,
        pause: _pause,
        resume: _resume,
        clear: _clear,
        getOption: () => _option,
        isRunning: () => _running,
        findDanmaku: findDanmaku,
        findSingleDanmaku: findSingleDanmaku,
        getTrackCount: () => _trackCount,
        scrollDanmaku: _scrollDanmakuItems,
        staticDanmaku: _staticDanmakuItems.value,
        specialDanmaku: _specialDanmakuItems,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    DmUtils.fontFamily = DefaultTextStyle.of(context).style.fontFamily;

    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    DmUtils.devicePixelRatio = devicePixelRatio;
    if (devicePixelRatio != this.devicePixelRatio ||
        _family != DmUtils.fontFamily) {
      _family = DmUtils.fontFamily;
      _rasters.clear();
      for (var i in _scrollDanmakuItems) {
        for (var e in i) {
          e.dispose();
        }
      }
      for (var e in _staticDanmakuItems.value) {
        e?.dispose();
      }
      for (var item in _specialDanmakuItems) {
        item.dispose();
      }
      this.devicePixelRatio = devicePixelRatio;
    }
  }

  int _time = 0;
  void _tick(Duration elapsed) {
    _nowUs = elapsed.inMicroseconds + _lastTickUs;
    if (_scrollDanmakuItems.any((lane) => lane.isNotEmpty)) {
      _scrollClock.value = _now;
    }
    if (_specialDanmakuItems.isNotEmpty) _specialClock.value = _now;
    if (_time++ > 10) {
      _time = 0;
      _lazyTick(_now);
    }
  }

  @override
  void dispose() {
    _running = false;
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _clearDanmakus();
    _scrollClock.dispose();
    _specialClock.dispose();
    _staticDanmakuItems.dispose();
    super.dispose();
  }

  bool _handleNormalDanmaku(
    DanmakuContentItem<T> content,
    bool Function(int, double) canAdd, {
    bool scroll = false,
  }) {
    final moving = scroll || content.type == DanmakuItemType.scroll;
    final key = _rasters.keyFor(content);
    final cached = _rasters.lookup(key);
    final paragraph = cached == null
        ? DmUtils.generateParagraph(
            content: content,
            fontSize: _option.fontSize,
            fontWeight: _option.fontWeight,
          )
        : null;
    try {
      final width =
          cached?.width ??
          paragraph!.maxIntrinsicWidth +
              (content.selfSend ? 4 : 0) +
              _option.strokeWidth;
      final height = cached?.height ?? paragraph!.height + _option.strokeWidth;
      if (width <= 0 ||
          height <= 0 ||
          (!moving && _option.static2Scroll && width > _viewWidth)) {
        return false;
      }

      int? lane;
      for (var i = 0; i < _trackCount; i++) {
        final index = content.type == DanmakuItemType.bottom
            ? _trackCount - 1 - i
            : i;
        if (canAdd(index, width)) {
          lane = index;
          break;
        }
      }
      if (lane == null) {
        if (!moving) return false;
        if (content.selfSend) {
          lane = 0;
        } else if (_option.massiveMode) {
          lane = _random.nextInt(_trackCount);
        } else {
          return false;
        }
      }

      // Placement uses the real width even on a cache hit. Clone a handle
      // only after acceptance so rejected messages allocate no GPU resources.
      final image =
          cached?.image.clone() ??
          DmUtils.recordDanmakuImage(
            contentParagraph: paragraph!,
            content: content,
            fontSize: _option.fontSize,
            fontWeight: _option.fontWeight,
            strokeWidth: _option.strokeWidth,
          );
      if (key != null && cached == null) {
        _rasters.remember(key, (image: image, width: width, height: height));
      }
      final item = DanmakuItem<T>(
        xPosition: _viewWidth,
        width: width,
        height: height,
        content: content,
        image: image,
      );
      if (moving) {
        _scrollDanmakuItems[lane].add(item);
      } else {
        _staticDanmakuItems.value[lane] = item;
        if (_running) _staticDanmakuItems.refresh();
      }
      if (_running && !_ticker.isActive) _ticker.start();
      return true;
    } finally {
      paragraph?.dispose();
    }
  }

  /// 添加弹幕
  bool _addDanmaku(DanmakuContentItem<T> content) {
    if (!mounted ||
        content.text.isEmpty ||
        (content.type != DanmakuItemType.special && _trackCount == 0)) {
      return false;
    }

    bool added;
    switch (content.type) {
      case DanmakuItemType.scroll:
        if (_option.hideScroll) return false;
        added = _handleNormalDanmaku(content, _scrollCanAddToTrack);
        break;
      case DanmakuItemType.top:
      case DanmakuItemType.bottom:
        if (_option.hideWhat(content.type)) return false;
        added = _handleNormalDanmaku(content, _staticCanAddToTrack);
        if (!added && _option.static2Scroll && !_option.hideScroll) {
          added = _handleNormalDanmaku(
            content,
            _scrollCanAddToTrack,
            scroll: true,
          );
        }
        break;
      case DanmakuItemType.special:
        if (_option.hideSpecial ||
            content is! SpecialDanmakuContentItem<T> ||
            !content.rotateZ.isFinite ||
            content.matrix?.storage.any((v) => !v.isFinite) == true ||
            content.duration <= 0 ||
            !content.fontSize.isFinite ||
            content.fontSize <= 0) {
          return false;
        }
        added = true;
        _specialClock.value = _now;
        _specialDanmakuItems.add(
          DanmakuItem<T>(
            width: 0,
            height: 0,
            content: content,
            image: DmUtils.recordSpecialDanmakuImg(
              content: content,
              fontWeight: _option.fontWeight,
              strokeWidth: _option.strokeWidth,
            ),
          ),
        );
        if (_running && !_ticker.isActive) {
          _ticker.start();
        }
        break;
    }
    return added;
  }

  /// 暂停
  void _pause() {
    if (!mounted) return;
    _running = false;
    if (_ticker.isActive) {
      _lastTickUs = _nowUs;
      _ticker.stop();
    }
  }

  /// 恢复
  void _resume() {
    if (!mounted) return;
    _running = true;
    if (!_isEmpty && !_ticker.isActive) {
      _ticker.start();
    }
    _staticDanmakuItems.refresh();
  }

  /// 清空弹幕
  void _clear() {
    if (!mounted) return;
    _clearDanmakus();
    if (_ticker.isActive) {
      _lastTickUs = _nowUs;
      _ticker.stop();
    }
    _scrollClock.refresh();
    _specialClock.refresh();
  }

  /// 更新弹幕设置
  void _updateOption(DanmakuOption option) {
    if (!mounted) return;
    final lineHeightChanged = option.lineHeight != _option.lineHeight;
    final fontSizeChanged = option.fontSize != _option.fontSize;

    final clearScroll = option.hideScroll && !_option.hideScroll;

    final clearParagraph =
        fontSizeChanged ||
        option.fontWeight != _option.fontWeight ||
        option.strokeWidth != _option.strokeWidth;

    /// 需要隐藏弹幕时清理已有弹幕
    if (clearScroll) {
      for (var i in _scrollDanmakuItems) {
        for (var e in i) {
          e.dispose();
        }
        i.clear();
      }
    }

    final clearTop = option.hideTop && !_option.hideTop;
    final clearBottom = option.hideBottom && !_option.hideBottom;
    if (clearTop || clearBottom) {
      _staticDanmakuItems.removeWhere(
        (e) => e.needRemove(
          (clearTop && e.content.type == DanmakuItemType.top) ||
              (clearBottom && e.content.type == DanmakuItemType.bottom),
        ),
      );
    }
    if (option.hideSpecial && !_option.hideSpecial) {
      for (var e in _specialDanmakuItems) {
        e.dispose();
      }
      _specialDanmakuItems.clear();
    }

    /// 清理已经存在的 Paragraph 缓存
    if (clearParagraph) {
      _rasters.clear();
      DmUtils.updateSelfSendPaint(option.strokeWidth);
      for (var i in _scrollDanmakuItems) {
        for (var e in i) {
          e.dispose();
        }
      }
      for (var e in _staticDanmakuItems.value) {
        e?.dispose();
      }
      for (var item in _specialDanmakuItems) {
        item.dispose();
      }
    }

    final areaChanged = option.area != _option.area;
    final safeAreaChanged = option.safeArea != _option.safeArea;
    _option = option;
    if (lineHeightChanged || fontSizeChanged) {
      _danmakuHeight = DanmakuScreen.measureRowHeight(_option);
    }
    if (lineHeightChanged ||
        fontSizeChanged ||
        areaChanged ||
        safeAreaChanged) {
      _calcTracks();
    }

    // In particular, a hide toggle must erase the last painted image while
    // paused, even if no animation frame will be scheduled.
    _scrollClock.refresh();
    _specialClock.refresh();
    setState(() {});
  }

  void _clearDanmakus() {
    _rasters.clear();
    for (var i in _scrollDanmakuItems) {
      for (var e in i) {
        e.dispose();
      }
      i.clear();
    }
    for (int i = 0; i < _trackCount; i++) {
      final item = _staticDanmakuItems[i];
      if (item != null) {
        item.dispose();
        _staticDanmakuItems[i] = null;
      }
    }
    _staticDanmakuItems.refresh();
    for (var e in _specialDanmakuItems) {
      e.dispose();
    }
    _specialDanmakuItems.clear();
  }

  /// 确定滚动弹幕是否可以添加
  bool _scrollCanAddToTrack(int index, double newDanmakuWidth) {
    final item = _scrollDanmakuItems[index].lastOrNull;
    if (item == null) return true;
    // 首先保证进入屏幕时不发生重叠
    final right = item.xPosition + item.width;
    if (_viewWidth < right) {
      return false;
    }
    // 其次保证知道移出屏幕前不与速度慢的弹幕(弹幕宽度较小)发生重叠
    if (!_option.scrollFixedVelocity && item.width < newDanmakuWidth) {
      // (1 - ((_viewWidth - item.xPosition) / (item.width + _viewWidth))) > ((_viewWidth) / (_viewWidth + newDanmakuWidth))
      if (right * newDanmakuWidth >
          _viewWidth * (_viewWidth - item.xPosition)) {
        return false;
      }
    }
    return true;
  }

  /// 确定静态弹幕是否可以添加
  bool _staticCanAddToTrack(int index, double _) {
    return _staticDanmakuItems[index] == null;
  }

  // If painting is skipped, check the remaining distance. A long
  // fixed-speed message can be visible for several nominal durations.
  bool _scrollFinished(DanmakuItem<T> item) {
    if (item.expired) return true;
    final last = item.drawTick;
    if (item.suspend || last == null || _viewWidth <= 0) return false;
    final ms = _option.durationInMilliseconds;
    final elapsedUs = _nowUs - (item.lastScrollUs ?? last * 1000);
    if (elapsedUs <= 0 || elapsedUs < ms * 1000) return false;
    final remaining = item.xPosition + item.width;
    if (ms < 0) return elapsedUs * -ms >= remaining * 1000;
    final distance = _option.scrollFixedVelocity
        ? _viewWidth
        : _viewWidth + item.width;
    return elapsedUs * distance >= remaining * ms * 1000;
  }

  @pragma("vm:prefer-inline")
  void _lazyTick(int tick) {
    // 移除屏幕外滚动弹幕
    for (final lane in _scrollDanmakuItems) {
      lane.removeWhereUnsafe((item) => item.needRemove(_scrollFinished(item)));
    }
    // 移除静态弹幕
    _staticDanmakuItems.removeWhere(
      (item) => item.needRemove(
        !item.suspend &&
            item.drawTick != null &&
            (tick - item.drawTick!) >= _option.staticDurationInMilliseconds,
      ),
    );
    // 移除高级弹幕
    _specialDanmakuItems.removeWhereUnsafe(
      (item) => item.needRemove(
        item.expired ||
            (item.drawTick != null &&
                (tick - item.drawTick!) >=
                    (item.content as SpecialDanmakuContentItem).duration),
      ),
    );
    // 暂停动画
    if (_isEmpty && _ticker.isActive) {
      _lastTickUs = _nowUs;
      _ticker.stop();
    }
  }

  void _calcTracks() {
    final area = _viewHeight * _option.area;
    final reserved = _option.safeArea && _option.area == 1 ? 1 : 0;
    final newTrackCount = area.isFinite && _danmakuHeight > 0
        ? max(0, area ~/ _danmakuHeight - reserved)
        : 0;
    if (newTrackCount != _trackCount) {
      for (var i = newTrackCount; i < _trackCount; i++) {
        _staticDanmakuItems[i]?.dispose();
        for (final item in _scrollDanmakuItems[i]) {
          item.dispose();
        }
      }
      _staticDanmakuItems.value.length = newTrackCount;
      _scrollDanmakuItems.changeLength(newTrackCount);
      _trackCount = newTrackCount;
    }
  }

  Size? _size;
  void _initIfNeeded(Size size) {
    if (_size == size) return;
    _size = size;

    final viewWidth = size.width;
    final viewHeight = size.height;
    if (viewWidth != _viewWidth && _viewWidth > 0 && viewWidth > 0) {
      for (final lane in _scrollDanmakuItems) {
        for (final item in lane) {
          final remaining =
              (item.xPosition + item.width) / (_viewWidth + item.width);
          item.xPosition = remaining * (viewWidth + item.width) - item.width;
        }
      }
    }
    _viewWidth = viewWidth;
    if (_viewHeight != viewHeight) {
      _viewHeight = viewHeight;
      _calcTracks();
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewport = widget.viewport?.shift(-_paintOrigin);
    return Stack(
      fit: .passthrough,
      children: [
        RepaintBoundary.wrap(
          _CustomPaint(
            willChange: _running,
            painter: ScrollDanmakuPainter(
              length: _scrollDanmakuItems.fold<int>(0, (p, n) => p + n.length),
              trackHeight: _danmakuHeight,
              danmakuItems: _scrollDanmakuItems,
              durationInMilliseconds: _option.durationInMilliseconds,
              fixedVelocity: _option.scrollFixedVelocity,
              fontSize: _option.fontSize,
              fontWeight: _option.fontWeight,
              strokeWidth: _option.strokeWidth,
              viewport: viewport,
              opacity: widget.opacity,
              running: _running,
              tick: _now,
              clock: _scrollClock,
              currentTimeUs: () => _nowUs,
            ),
            layoutCallback: _initIfNeeded,
          ),
          0,
        ),
        RepaintBoundary.wrap(
          // A seek can clear a fixed line and fill it again in one frame.
          // Notify the painter even if the new count equals the old count.
          _CustomPaint(
            painter: StaticDanmakuPainter(
              count: _staticDanmakuItems.value.nonNulls.length,
              trackHeight: _danmakuHeight,
              danmakuItems: _staticDanmakuItems.value,
              staticDurationInMilliseconds:
                  _option.staticDurationInMilliseconds,
              fontSize: _option.fontSize,
              fontWeight: _option.fontWeight,
              strokeWidth: _option.strokeWidth,
              viewport: viewport,
              opacity: widget.opacity,
              tick: _now,
              currentTick: () => _now,
              changes: _staticDanmakuItems,
            ),
            layoutCallback: _initIfNeeded,
          ),
          1,
        ),
        RepaintBoundary.wrap(
          _CustomPaint(
            willChange: _running,
            painter: SpecialDanmakuPainter(
              length: _specialDanmakuItems.length,
              danmakuItems: _specialDanmakuItems,
              fontSize: _option.fontSize,
              fontWeight: _option.fontWeight,
              strokeWidth: _option.strokeWidth,
              viewport: viewport,
              opacity: widget.opacity,
              running: _running,
              tick: _now,
              clock: _specialClock,
            ),
            layoutCallback: _initIfNeeded,
          ),
          2,
        ),
      ],
    );
  }

  int _trackAt(Offset position) {
    if (!mounted ||
        !position.isFinite ||
        _danmakuHeight <= 0 ||
        position.dy < 0 ||
        position.dx < 0 ||
        position.dx >= _viewWidth ||
        widget.viewport?.contains(position) == false) {
      return -1;
    }
    return position.dy ~/ _danmakuHeight;
  }

  Iterable<(double, DanmakuItem<T>)> findDanmaku(Offset position) sync* {
    final index = _trackAt(position);

    if (index < 0 || index >= _trackCount) {
      return;
    }

    late final trackHeight = index * _danmakuHeight;

    final dx = position.dx;
    final item = _staticDanmakuItems[index];
    if (item != null &&
        item.xPosition <= dx &&
        dx <= item.xPosition + item.width) {
      yield (trackHeight, item);
    }

    for (var i in _scrollDanmakuItems[index].reversed) {
      if (i.xPosition <= dx && dx <= i.xPosition + i.width) {
        yield (trackHeight, i);
      }
    }
  }

  (double, DanmakuItem<T>)? findSingleDanmaku(Offset position) {
    final index = _trackAt(position);

    if (index < 0 || index >= _trackCount) {
      return null;
    }

    late final trackHeight = index * _danmakuHeight;

    final dx = position.dx;
    final item = _staticDanmakuItems[index];
    if (item != null &&
        item.xPosition <= dx &&
        dx <= item.xPosition + item.width) {
      return (trackHeight, item);
    }

    for (var i in _scrollDanmakuItems[index].reversed) {
      if (i.xPosition <= dx && dx <= i.xPosition + i.width) {
        return (trackHeight, i);
      }
    }
    return null;
  }
}

typedef ListValueNotifier<T extends Object> = ValueNotifier<List<T?>>;

extension<T extends Object> on ListValueNotifier<T> {
  @pragma("vm:prefer-inline")
  T? operator [](int index) {
    return value[index];
  }

  @pragma("vm:prefer-inline")
  void operator []=(int index, T? item) {
    value[index] = item;
  }

  void removeWhere(bool Function(T element) test) {
    bool remove = false;
    for (int i = 0; i < value.length; i++) {
      final item = value[i];
      if (item != null && test(item)) {
        value[i] = null;
        remove = true;
      }
    }
    if (remove) {
      refresh();
    }
  }
}

extension ValueNotifierExt<T> on ValueNotifier<T> {
  @pragma("vm:prefer-inline")
  void refresh() {
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    notifyListeners();
  }
}

extension<E> on List<E> {
  bool removeWhereUnsafe(bool Function(E) test) {
    int write = 0;
    final length = this.length;
    for (int read = 0; read < length; read++) {
      final element = this[read];
      if (!test(element)) {
        if (write < read) this[write] = element;
        write++;
      }
    }
    if (length != write) {
      this.length = write;
      return true;
    }
    return false;
  }
}

extension<T> on List<List<T>> {
  @pragma("vm:prefer-inline")
  void changeLength(int length) {
    if (length > this.length) {
      addAll(Iterable.generate(length - this.length, (_) => <T>[]));
    } else {
      this.length = length;
    }
  }
}

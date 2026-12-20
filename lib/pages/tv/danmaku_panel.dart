import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Numeric controls use integer ticks (percent, tenths of a line, etc.) so
/// repeated arrow presses can return to exactly the starting value.
class TvDmControl {
  TvDmControl(
    this.title,
    this.value,
    this.min,
    this.max,
    this.reset,
    this.apply, {
    this.unit = '',
    this.step = 1,
    this.divisor = 1,
  }) : toggle = false;

  TvDmControl.flag(
    this.title,
    bool enabled,
    ValueChanged<bool> change, {
    bool initial = false,
  }) : value = enabled ? 1 : 0,
       min = 0,
       max = 1,
       step = 1,
       divisor = 1,
       unit = '',
       toggle = true,
       reset = initial ? 1 : 0,
       apply = ((v) => change(v != 0));

  final String title, unit;
  final int min, max, step, divisor, reset;
  int value;
  final bool toggle;
  final ValueChanged<int> apply;

  String get label => toggle
      ? value == 1
            ? '开'
            : '关'
      : '${divisor == 1 ? value : (value / divisor).toStringAsFixed(1)}$unit';

  bool set(int next) {
    final target = next.clamp(min, max);
    if (target == value) return false;
    value = target;
    apply(value);
    return true;
  }
}

class TvDanmakuPanel extends StatefulWidget {
  static const double panelWidth = 378;
  const TvDanmakuPanel({
    super.key,
    required this.controls,
    required this.global,
    required this.onChanged,
  });

  final List<TvDmControl> controls;
  final bool global;
  final ValueChanged<TvDmControl> onChanged;

  @override
  State<TvDanmakuPanel> createState() => _TvDanmakuPanelState();
}

class _TvDanmakuPanelState extends State<TvDanmakuPanel> {
  final scroll = ScrollController();
  static const extent = 58.0;
  int cursor = 0;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _change(int index, int value) {
    final control = widget.controls[index];
    if (control.set(value)) widget.onChanged(control);
    setState(() => cursor = index);
  }

  void _key(TvKey key) {
    final control = widget.controls[cursor];
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.up || TvKey.down:
        setState(() {
          cursor = (cursor + (key == TvKey.up ? -1 : 1)).clamp(
            0,
            widget.controls.length - 1,
          );
        });
        revealRow(scroll, cursor, extent);
      case TvKey.left || TvKey.right:
        _change(
          cursor,
          control.value + (key == TvKey.left ? -control.step : control.step),
        );
      case TvKey.menu:
        _change(cursor, control.reset);
      case TvKey.ok:
        if (control.toggle) {
          _change(cursor, 1 - control.value);
        } else {
          Navigator.pop(context);
        }
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: TvStage(
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: TvDanmakuPanel.panelWidth,
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 15),
          decoration: tvPanel(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '弹幕设置',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  Text(
                    widget.global ? '保存为默认' : '仅本次播放',
                    style: TextStyle(color: tvAccent(context), fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  itemExtent: extent,
                  itemCount: widget.controls.length,
                  itemBuilder: (_, i) => _row(i),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                '↑ ↓ 选择     ← → 调整     菜单 重置当前项\n确认 切换开关或收起面板     返回 关闭',
                style: TextStyle(fontSize: 12, height: 1.55, color: soft),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _row(int index) {
    final control = widget.controls[index];
    final focused = index == cursor;
    final accent = tvAccent(context);
    void setFromX(double x, double width) {
      final fraction = ((x - 14) / (width - 28)).clamp(0.0, 1.0);
      final ticks = (fraction * (control.max - control.min) / control.step)
          .round();
      _change(index, control.min + ticks * control.step);
    }

    return LayoutBuilder(
      builder: (_, size) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (point) => control.toggle
            ? _change(index, 1 - control.value)
            : setFromX(point.localPosition.dx, size.maxWidth),
        onHorizontalDragUpdate: control.toggle
            ? null
            : (point) => setFromX(point.localPosition.dx, size.maxWidth),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          margin: const EdgeInsets.symmetric(vertical: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: focused ? accent : Colors.white.withValues(alpha: .05),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      control.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: focused ? ink : Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    control.label,
                    style: TextStyle(
                      color: focused ? ink : accent,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              if (!control.toggle) ...[
                const SizedBox(height: 7),
                LinearProgressIndicator(
                  minHeight: 3,
                  value:
                      ((control.value - control.min) /
                              (control.max - control.min))
                          .clamp(0.0, 1.0),
                  color: focused ? ink : accent,
                  backgroundColor: focused ? Colors.black12 : Colors.white12,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

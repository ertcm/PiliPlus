import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Media initialization, decoder readiness and buffering can each change
/// independently. Don't restart the animation for those brief transitions.
class TvBuffering extends StatefulWidget {
  const TvBuffering({super.key, required this.busy});
  final bool busy;
  @override
  State<TvBuffering> createState() => _TvBufferingState();
}

class _TvBufferingState extends State<TvBuffering>
    with SingleTickerProviderStateMixin {
  late final rotation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 880),
  );
  Timer? pending;
  bool visible = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(TvBuffering oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.busy != widget.busy) _schedule();
  }

  void _schedule() {
    pending?.cancel();
    if (visible == widget.busy) return;
    pending = Timer(Duration(milliseconds: widget.busy ? 180 : 75), () {
      setState(() => visible = widget.busy);
      if (visible) {
        rotation.repeat();
      } else {
        rotation.stop();
      }
    });
  }

  @override
  void dispose() {
    pending?.cancel();
    rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    return IgnorePointer(
      child: TvStage(
        child: Center(
          child: Semantics(
            label: '视频加载中',
            child: RepaintBoundary(
              child: RotationTransition(
                turns: rotation,
                child: SizedBox.square(
                  dimension: 36,
                  child: CircularProgressIndicator(
                    value: .72,
                    strokeWidth: 3.5,
                    strokeCap: StrokeCap.round,
                    backgroundColor: Colors.white24,
                    color: tvAccent(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

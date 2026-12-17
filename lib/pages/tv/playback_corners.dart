import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Keep the count mounted across OSD transitions so that opening the controls
/// does not initiate another online-count request.
class TvPlaybackCorners extends StatelessWidget {
  const TvPlaybackCorners({
    super.key,
    this.audience,
    required this.clock,
    required this.controls,
    required this.timeline,
  });

  final Widget? audience;
  final bool clock, controls, timeline;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TvStage(
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Color(0xF2FFFFFF),
          fontSize: 12,
          height: 1.2,
          fontWeight: FontWeight.w500,
          fontFeatures: [FontFeature.tabularFigures()],
          shadows: [
            Shadow(color: Colors.black, blurRadius: 3),
            Shadow(color: Colors.black87, offset: Offset(0, 1), blurRadius: 2),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (audience case final count?)
              Positioned(
                left: 24,
                bottom: controls
                    ? 7
                    : timeline
                    ? 23
                    : 15,
                child: count,
              ),
            if (clock)
              const Positioned(top: 15, right: 24, child: _SystemClock()),
          ],
        ),
      ),
    ),
  );
}

class _SystemClock extends StatefulWidget {
  const _SystemClock();

  @override
  State<_SystemClock> createState() => _SystemClockState();
}

class _SystemClockState extends State<_SystemClock>
    with WidgetsBindingObserver {
  Timer? tick;
  late DateTime now;

  void _read() {
    tick?.cancel();
    now = DateTime.now();
    tick = Timer(
      Duration(milliseconds: 60000 - now.second * 1000 - now.millisecond),
      () {
        if (mounted) setState(_read);
      },
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(_read);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
  );
}

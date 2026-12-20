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
              const Positioned(top: 15, right: 24, child: TvSystemClock()),
          ],
        ),
      ),
    ),
  );
}

/// Poll once per interval while the playback route is on screen. If a poll
/// falls due behind the menu or in the background, run it when visible again.
/// The key identifies the video and part, so late replies cannot follow a skip.
class TvVideoAudience extends StatefulWidget {
  const TvVideoAudience({required Key key, required this.load})
    : super(key: key);
  final Future<String?> Function() load;

  @override
  State<TvVideoAudience> createState() => _TvVideoAudienceState();
}

class _TvVideoAudienceState extends State<TvVideoAudience>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _visible = false, _busy = false;
  String? _text;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = ModalRoute.isCurrentOf(context) != false;
    _read();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _read();
  }

  Future<void> _read() async {
    if (!mounted ||
        !_visible ||
        _busy ||
        _timer != null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _busy = true;
    String? text;
    try {
      text = await Future<String?>.sync(widget.load);
    } catch (_) {
      // The audience service is optional. Retry at the normal cadence.
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    if (text != _text) setState(() => _text = text);
    _timer = Timer(const Duration(seconds: 45), () {
      _timer = null;
      _read();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _text == null || _text!.isEmpty
      ? const SizedBox.shrink()
      : Text(_text!, maxLines: 1);
}

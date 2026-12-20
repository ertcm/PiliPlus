import 'dart:async';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/pages/tv/buffering.dart';
import 'package:PiliPlus/pages/tv/media3.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/simple_video_texture.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> tvLivePhoto(
  BuildContext ctx,
  List<String> urls, {
  int initial = 0,
}) async {
  final sources = tvLivePhotoSources(urls);
  if (sources.isEmpty) {
    await chooseTv(ctx, 'Live Photo', ['没有可播放的实况图片']);
    return;
  }
  final selected = sources.indexOf(
    tvMediaUrl(urls[initial.clamp(0, urls.length - 1)]) ?? '',
  );
  await Navigator.push<void>(
    ctx,
    MaterialPageRoute(
      builder: (_) => _Photo(
        sources,
        selected < 0 ? initial.clamp(0, sources.length - 1) : selected,
      ),
    ),
  );
}

class _Photo extends StatefulWidget {
  const _Photo(this.urls, this.initial);
  final int initial;
  final List<String> urls;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> with WidgetsBindingObserver {
  late int index = widget.initial;
  PlatformPlayer? player;
  VideoController? controller;
  final _changes = TvSourceChanges();
  StreamSubscription<String>? _errors;
  bool _foreground = true, _requested = true, _opening = true, _closing = false;
  String? _failure;
  bool _syncAfterOpen = false;

  bool get _ended => !_opening && player?.state.completed == true;

  Future<void> _sync() async {
    final p = player;
    final revision = _changes.revision;
    if (p == null || _failure != null || _ended) return;
    if (_opening) _syncAfterOpen = true;
    try {
      if (_foreground && _requested && !_closing) {
        if (!_opening) await p.play();
      } else {
        await p.pause();
      }
    } catch (_) {
      if (mounted && !_closing && revision == _changes.revision) _fail();
    }
  }

  void _fail([String? reason]) {
    setState(() {
      _failure = reason ?? 'Live Photo 播放失败，按确认重试或返回退出';
      _opening = false;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closing || state == AppLifecycleState.inactive) return;
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    // HOME never changes an explicit pause or replays a completed clip.
    if (_requested) unawaited(_sync());
  }

  Future<void> _open([int delta = 0]) {
    setState(() {
      index = (index + delta) % widget.urls.length;
      _failure = null;
      _requested = _opening = true;
    });
    return _changes.replace((current) async {
      if (!mounted || _closing) return;
      final url = widget.urls[index];
      PlatformPlayer? created;
      try {
        if (player == null) {
          // A full-screen player may still own the only platform surface when
          // the user opens the UP's feed from its menu. Never displace it.
          VideoController? view;
          if (tvMpv.selectExo() && !TvMedia3.hasOwner) {
            created = TvMedia3(BrowserUa.pc);
          } else {
            if (tvActiveNetwork.ipv4 ||
                tvActiveNetwork.media ||
                !tvMpv.ensureLoaded()) {
              _fail('当前播放器正在使用中，请退出正在播放的视频后再查看 Live Photo');
              return;
            }
            final native = await Player.create();
            created = native;
            native.setMediaHeader(
              userAgent: BrowserUa.pc,
              referer: HttpString.baseUrl,
            );
            view = tvMpv.forceSoftware
                ? await VideoController.create(
                    native,
                    configuration: const VideoControllerConfiguration(
                      enableHardwareAcceleration: false,
                      hwdec: null,
                    ),
                  )
                : await VideoController.create(native);
          }
          if (!mounted || _closing) {
            await created.dispose();
            return;
          }
          setState(() {
            player = created;
            controller = view;
          });
        }
        if (!current()) return;
        final p = player!;
        // A cancelled broadcast listener receives no new events. Its cleanup
        // need not block opening the next URL. Late events also check revision.
        unawaited(_errors?.cancel());
        _errors = p.stream.error.listen((event) {
          if (mounted &&
              current() &&
              (p is! TvMedia3 || p.lastFailure == event)) {
            _fail();
          }
        });
        _syncAfterOpen = false;
        final play = _foreground && _requested;
        await p.open(Media(url), play: play);
        if (!current() || _failure != null) return;
        setState(() => _opening = false);
        // A lifecycle transition or media key can arrive before open completes.
        if (_syncAfterOpen || play != (_foreground && _requested)) {
          await _sync();
        }
      } catch (_) {
        if (player == null) await created?.dispose();
        if (mounted && current()) _fail();
      }
    });
  }

  void _key(TvKey key) {
    if (_closing) return;
    switch (key) {
      case .back:
        _closing = true;
        _changes.close();
        unawaited(_sync());
        Navigator.pop(context);
      case .ok:
        _open();
      case .previous || .left:
        if (widget.urls.length > 1) _open(-1);
      case .next || .right:
        if (widget.urls.length > 1) _open(1);
      case .play || .pause || .toggle:
        if (_ended || _failure != null) {
          if (key != .pause) _open();
          return;
        }
        final play = key == .play || (key == .toggle && !_requested);
        if (play != _requested) {
          setState(() => _requested = play);
          unawaited(_sync());
        }
      default:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.close();
    _errors?.cancel();
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (player case final TvMedia3 media)
            TvMediaView(media, .contain)
          else if (controller != null)
            Center(child: simpleVideo(controller: controller!)),
          if (_failure case final message?)
            ColoredBox(
              color: Colors.black,
              child: TvStage(
                child: Center(
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ),
            )
          else if (_requested)
            StreamBuilder<bool>(
              stream: player?.stream.buffering,
              builder: (_, _) => TvBuffering(
                busy: _opening || player?.state.buffering == true,
              ),
            ),
          TvStage(
            child: Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'Live Photo   ${index + 1} / ${widget.urls.length}'
                  '${widget.urls.length > 1 ? '    左右切换' : ''}'
                  '${_requested ? '' : '    已暂停'}    ${_failure == null ? '确认重播' : '确认重试'}',
                  style: const TextStyle(
                    color: Colors.white,
                    backgroundColor: Colors.black54,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

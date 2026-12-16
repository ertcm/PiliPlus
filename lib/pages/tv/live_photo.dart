import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/simple_video_texture.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> tvLivePhoto(BuildContext ctx, List<String> urls) =>
    Navigator.push<void>(ctx, MaterialPageRoute(builder: (_) => _Photo(urls)));

class _Photo extends StatefulWidget {
  const _Photo(this.urls);
  final List<String> urls;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  int index = 0;
  Player? player;
  VideoController? controller;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    Player? p;
    try {
      p = await Player.create();
      final c = await VideoController.create(p);
      if (!mounted) {
        await p.dispose();
        return;
      }
      player = p;
      p.stream.error.listen((_) {
        if (mounted) setState(() => failed = true);
      });
      setState(() => controller = c);
      await _open();
    } catch (_) {
      if (player == null) await p?.dispose();
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> _open() async {
    if (player == null) return;
    setState(() => failed = false);
    final raw = widget.urls[index];
    final uri = Uri.tryParse(raw.startsWith('//') ? 'https:$raw' : raw);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) {
      setState(() => failed = true);
      return;
    }
    await player!.open(
      Media(
        uri.replace(scheme: 'https').toString(),
      ),
    );
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: (key) {
      if (key == TvKey.back) {
        Navigator.pop(context);
      } else if (key == TvKey.ok || key == TvKey.play) {
        _open();
      } else if (key == TvKey.left || key == TvKey.right) {
        setState(
          () => index =
              (index + (key == TvKey.left ? -1 : 1)) % widget.urls.length,
        );
        _open();
      }
    },
    child: Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: failed
                ? const Text('播放失败，请按确认键重试')
                : controller == null
                ? const CircularProgressIndicator()
                : simpleVideo(controller: controller!),
          ),
          Positioned(
            bottom: 18,
            right: 18,
            child: Text(
              'Live Photo   ${index + 1} / ${widget.urls.length}     左右切换    确认重播',
              style: const TextStyle(
                color: Colors.white,
                backgroundColor: Colors.black54,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

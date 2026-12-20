import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:audio_session/audio_session.dart';
import 'package:PiliPlus/utils/platform_utils.dart';

class AudioSessionHandler {
  final Future<AudioSession?> _ready;
  bool _shouldResume = false;
  int _activation = 0;

  AudioSessionHandler() : _ready = _prepare() {
    _listen();
  }

  static Future<AudioSession?> _prepare() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<bool> setActive(bool active) async {
    final command = ++_activation;
    final session = await _ready;
    if (command != _activation || session == null) return false;
    try {
      return await session.setActive(active);
    } catch (_) {
      // Missing audio services on a TV should not crash the decoder.
      return false;
    }
  }

  Future<void> _listen() async {
    final session = await _ready;
    if (session == null) return;
    session.interruptionEventStream.listen(_onInterrupted);
    session.becomingNoisyEventStream.listen((_) {
      videoPlayerServiceHandler?.onPause?.call() ??
          PlPlayerController.pauseIfExists();
    });
  }

  void _onInterrupted(AudioInterruptionEvent event) {
    if (PlatformUtils.isTV) {
      final controller = PlPlayerController.instance;
      if (controller == null) return;
      controller.tvAudioFocus.update(
        event,
        player: controller.videoPlayerController,
        playing: controller.playerStatus.isPlaying,
        pause: () => controller.pause(isInterrupt: true),
        resume: () {
          if (!controller.processing && !controller.isCompleted) {
            controller.play();
          }
        },
      );
      return;
    }
    if (event.begin) {
      final player = PlPlayerController.instance;
      switch (event.type) {
        case .duck:
          if (player != null && player.playerStatus.isPlaying) {
            player.setVolume(player.volume.value * 0.5, showIndicator: false);
          }
        case .pause:
        case .unknown:
          final isAudioPlaying = videoPlayerServiceHandler?.isPlaying;
          if (isAudioPlaying != null) {
            if (isAudioPlaying()) {
              _shouldResume = true;
              videoPlayerServiceHandler?.onPause?.call();
            }
          } else if (player != null && player.playerStatus.isPlaying) {
            _shouldResume = true;
            player.pause(isInterrupt: true);
          }
      }
    } else {
      switch (event.type) {
        case .duck:
          final player = PlPlayerController.instance;
          player?.setVolume(player.volume.value * 2, showIndicator: false);
        case .pause:
          if (_shouldResume) {
            _shouldResume = false;
            videoPlayerServiceHandler?.onPlay?.call() ??
                PlPlayerController.instance?.play();
          }
        case .unknown:
      }
    }
  }
}

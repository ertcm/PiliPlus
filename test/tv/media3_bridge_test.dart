import 'package:PiliPlus/plugin/pl_player/models/data_source.dart'
    show NetworkSource;

import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/pages/sponsor_block/block_mixin.dart';
import 'package:PiliPlus/pages/tv/live_photo.dart';
import 'package:PiliPlus/pages/tv/danmaku_layer.dart'
    show TvSubtitleInsets, TvSubtitleArea;
import 'package:PiliPlus/pages/tv/media3.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;
import 'package:PiliPlus/pages/tv/audio_focus.dart';
import 'package:PiliPlus/pages/sponsor_block/segment_playback.dart';
import 'package:audio_session/audio_session.dart';
import 'package:get/get.dart' show GetxController;
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class _Config with BlockConfigMixin {}

class _Blocks extends GetxController with BlockMixin {
  _Blocks(this.player);
  @override
  final TvMedia3 player;
  @override
  final blockConfig = _Config();
  @override
  int get timeLength => 12000;
  @override
  bool get isUgc => true;
  @override
  bool get autoPlay => false;
  @override
  bool get preInitPlayer => false;
  @override
  int get currPosInMilliseconds => player.state.position.inMilliseconds;
  @override
  Future<void> onSeek(Duration duration) => player.seek(duration);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  const channel = MethodChannel('piliplus.tv/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final commands = <MethodCall>[];
  late TvMedia3 backend;

  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-media3-');
    appSupportDirPath = scratch.path;
    tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
  });
  tearDownAll(() async {
    await Hive.close();
    await scratch.delete(recursive: true);
  });
  setUp(() {
    commands.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      commands.add(call);
      return null;
    });
    backend = TvMedia3('PiliPlusTest');
  });
  tearDown(() async {
    await backend.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> event(
    int generation, {
    int? id,
    int position = 1500,
    bool buffering = false,
    int buffered = 5000,
    WidgetTester? clock,
    bool ended = false,
    String? error,
    int? failedAt,
    int? texture,
    bool rendered = false,
    int? frameMs,
    bool unsupported = false,
    bool ready = false,
  }) async {
    final msg = MethodCall(error == null ? 'state' : 'failure', {
      'id': id ?? backend.id,
      'generation': generation,
      if (error == null || failedAt != null) 'position': failedAt ?? position,
      'buffer': buffered,
      'duration': 12000,
      'width': 1920,
      'height': 1080,
      'playing': !ended,
      'ended': ended,
      'buffering': buffering,
      'error': error,
      'textureId': texture,
      'frameReady': rendered,
      'frameMs': ?frameMs,
      if (ready) 'ready': true,
      if (unsupported) 'videoUnsupported': true,
    });
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(msg),
      (bytes) {
        if (bytes != null) channel.codec.decodeEnvelope(bytes);
      },
    );
    if (clock == null) {
      await Future<void>.delayed(Duration.zero);
    } else {
      await clock.pump();
    }
  }

  const first = Media(
    'https://example.invalid/test',
    start: Duration(seconds: 1),
    extras: {'durationMs': '12000', 'audio': 'https://example.invalid/audio'},
  );
  const second = Media('https://example.invalid/next');
  const cues =
      'WEBVTT\n\n00:00:01.000 --> 00:00:02.000\n第一句\n\n00:00:05.000 --> 00:00:07.800\n第二句';

  testWidgets(
    'unplayable video stops audio and retries once at the original position',
    (tester) async {
      final pending = Completer<NetworkSource?>();
      final reasons = <String>[];
      final playable = NetworkSource(
        videoSource: second.uri,
        audioSource: null,
        routes: const {},
      );
      await backend.open(
        first,
        vod: NetworkSource(
          videoSource: first.uri,
          audioSource: null,
          routes: const {},
          recover: (reason, attempt, active) {
            reasons.add(reason);
            return pending.future;
          },
        ),
      );
      await event(
        1,
        clock: tester,
        position: 1300,
        buffering: true,
        frameMs: -1,
      );
      expect(reasons, isEmpty);
      await event(
        1,
        clock: tester,
        position: 2750,
        unsupported: true,
        frameMs: -1,
      );
      await event(
        1,
        clock: tester,
        position: 4400,
        unsupported: true,
        frameMs: -1,
      );
      expect(reasons, ['ERROR_CODE_DECODING_FORMAT_UNSUPPORTED']);
      expect(commands.where((c) => c.method == 'pause'), hasLength(1));
      expect(backend.state.position, const Duration(seconds: 1));
      pending.complete(playable);
      await tester.pump();
      expect(commands.last.method, 'open');
      expect(commands.last.arguments['offset'], 1000);
      await event(
        1,
        clock: tester,
        position: 6400,
        unsupported: true,
        frameMs: -1,
      );
      await event(2, clock: tester, position: 1333, frameMs: 140);
      expect(reasons, hasLength(1));
      expect(backend.state.position.inMilliseconds, 1333);
      expect(backend.state.buffering, isFalse);
      await backend.stop();
    },
  );

  testWidgets(
    'before the first VOD frame a seek takes precedence over an advancing audio clock',
    (tester) async {
      await backend.open(
        first,
        vod: NetworkSource(
          videoSource: first.uri,
          audioSource: null,
          routes: const {},
          recover: (reason, attempt, active) async => NetworkSource(
            videoSource: second.uri,
            audioSource: null,
            routes: const {},
          ),
        ),
      );
      await event(1, clock: tester, position: 1200, frameMs: -1);
      await backend.seek(const Duration(seconds: 5));
      await event(1, clock: tester, position: 7200, frameMs: -1);
      expect(backend.state.position, const Duration(seconds: 5));
      await event(
        1,
        clock: tester,
        error: 'ERROR_CODE_DECODING_FAILED',
        failedAt: 7300,
        frameMs: -1,
      );
      expect(commands.last.arguments['offset'], 5000);
      await event(2, clock: tester, position: 5120, frameMs: 830);
      expect(backend.state.position.inMilliseconds, 5120);
      await backend.stop();
    },
  );

  testWidgets('only a stable replacement can confirm automatic codec recovery', (
    tester,
  ) async {
    int confirmed = 0;
    final source = NetworkSource(
      videoSource: first.uri,
      audioSource: null,
      routes: const {},
      onVideoStable: () => confirmed++,
    );
    await backend.open(first, vod: source, recovering: true);
    Future<void> tick(int index, {bool frame = true}) async {
      await event(
        1,
        clock: tester,
        position: index * 500,
        ready: true,
        frameMs: frame ? 200 : -1,
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
    for (var i = 1; i <= 5; i++) {
      await tick(i, frame: false);
    }
    for (var i = 6; i <= 10; i++) {
      await tick(i);
    }
    expect(confirmed, 0);
    await tick(10); // no progress interrupts the streak
    for (var i = 11; i <= 15; i++) {
      await tick(i);
    }
    expect(confirmed, 0);
    await tick(16);
    expect(confirmed, 1);
    await tick(17);
    expect(confirmed, 1);
    await backend.stop();
  });

  testWidgets('a short VOD ending without a picture cannot skip to the next episode', (
    tester,
  ) async {
    final attempts = <String>[];
    final playable = NetworkSource(
      videoSource: second.uri,
      audioSource: null,
      routes: const {},
    );
    await backend.open(
      first,
      vod: NetworkSource(
        videoSource: first.uri,
        audioSource: null,
        routes: const {},
        recover: (reason, count, active) async {
          attempts.add(reason);
          return playable;
        },
      ),
    );
    await event(1, clock: tester, ended: true, frameMs: -1, position: 12000);
    expect(backend.state.completed, isFalse);
    expect(attempts, ['FRAME_TIMEOUT']);
    expect(commands.last.arguments['offset'], 1000);
    await event(2, clock: tester, frameMs: 55, position: 1000);
    await event(2, clock: tester, ended: true, frameMs: 55, position: 12000);
    expect(backend.state.completed, isTrue);
    await backend.stop();
  });

  testWidgets('seeking to the end before the first picture still completes', (
    tester,
  ) async {
    await backend.open(
      first,
      vod: NetworkSource(
        videoSource: first.uri,
        audioSource: null,
        routes: const {},
      ),
    );
    await event(1, clock: tester, position: 1200, frameMs: -1);
    await backend.seek(const Duration(seconds: 12));
    await event(1, clock: tester, ended: true, frameMs: -1, position: 12000);
    expect(backend.state.completed, isTrue);
    expect(backend.lastFailure, isNull);
    await backend.stop();
  });

  testWidgets('the decoder fallback cannot reset the VOD retry budget', (
    tester,
  ) async {
    late NetworkSource source;
    final attempts = <int>[];
    source = NetworkSource(
      videoSource: first.uri,
      audioSource: null,
      routes: const {},
      recover: (reason, attempt, active) async {
        attempts.add(attempt);
        return source;
      },
    );
    await backend.open(first, vod: source);
    for (int generation = 1; generation <= 4; generation++) {
      await event(
        generation,
        error: 'ERROR_CODE_DECODING_FAILED',
        clock: tester,
      );
    }
    expect(attempts, [1, 2, 3]);
    expect(backend.lastFailure, 'Media3 · ERROR_CODE_DECODING_FAILED');
    expect(
      backend.tryRecoverDecoder(backend.lastFailure!, play: true),
      isFalse,
    );
    await tester.pump(const Duration(seconds: 30));
    expect(commands.where((c) => c.method == 'open'), hasLength(4));
    await backend.reload();
    expect(backend.lastFailure, isNull);
    expect(backend.recoveryCount, 0);
    await backend.stop();
  });

  testWidgets('routed VOD survives a failed source and keeps both lists', (
    tester,
  ) async {
    (bool, int)? observed;
    final routes = <String, Object>{
      'urls': {
        'https://example.invalid/test': [
          'https://example.invalid/test',
          'https://example.invalid/backup',
        ],
      },
    };
    await backend.open(
      first,
      vod: NetworkSource(
        videoSource: first.uri,
        audioSource: null,
        routes: routes,
        recover: (reason, attempt, active) async {
          observed = (active(), attempt);
          return NetworkSource(
            videoSource: second.uri,
            audioSource: 'https://example.invalid/audio2',
            routes: routes,
          );
        },
      ),
    );
    await event(
      1,
      clock: tester,
      position: 4300,
      buffering: true,
      buffered: 4300,
    );
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(observed, (true, 1));
    expect(backend.lastFailure, isNull);
    expect(backend.lastRecovery, 'BUFFERING_TIMEOUT');
    final opens = commands.where((c) => c.method == 'open').toList();
    expect(opens, hasLength(2));
    expect(opens.last.arguments['offset'], 4300);
    expect(opens.last.arguments['audio'], 'https://example.invalid/audio2');
    expect(opens.last.arguments['vod']['urls'], routes['urls']);
    await backend.stop();
  });
  testWidgets('a fresh frame cancels an obsolete recovery', (tester) async {
    final pending = Completer<NetworkSource?>();
    await backend.open(
      first,
      vod: NetworkSource(
        videoSource: first.uri,
        audioSource: null,
        routes: const {},
        recover: (reason, attempt, active) => pending.future,
      ),
    );
    await tester.pump(const Duration(seconds: 6));
    expect(backend.lastRecovery, 'BUFFERING_TIMEOUT');
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('state', {
          'id': backend.id,
          'generation': 1,
          'position': 2555,
          'duration': 12000,
          'buffer': 6800,
          'frameMs': 5500,
          'ready': true,
          'playing': true,
          'buffering': false,
          'width': 1280,
          'height': 720,
        }),
      ),
      (bytes) {},
    );
    pending.complete(
      NetworkSource(
        videoSource: second.uri,
        audioSource: null,
        routes: const {},
      ),
    );
    await tester.pump();
    expect(commands.where((e) => e.method == 'open'), hasLength(1));
    expect(backend.state.position.inMilliseconds, 2555);
    await backend.stop();
  });
  testWidgets(
    'a bad HTTP response refreshes a requested route, preserving the offset',
    (tester) async {
      final failed = <String>[];
      await backend.open(
        first,
        vod: NetworkSource(
          videoSource: first.uri,
          audioSource: null,
          routes: const {},
          recover: (reason, attempt, active) async {
            failed.add(reason);
            return NetworkSource(
              videoSource: second.uri,
              audioSource: null,
              routes: const {},
            );
          },
        ),
      );
      await event(
        1,
        clock: tester,
        error: 'ERROR_CODE_IO_BAD_HTTP_STATUS',
        failedAt: 7200,
      );
      await tester.pump();
      expect(failed, ['ERROR_CODE_IO_BAD_HTTP_STATUS']);
      expect(commands.last.arguments['offset'], 7200);
      expect(commands.last.arguments['url'], second.uri);
      expect(commands.last.arguments['audio'], isNull);
      await event(
        1,
        clock: tester,
        error: 'ERROR_CODE_IO_BAD_HTTP_STATUS',
        failedAt: 123,
      );
      expect(failed, hasLength(1));
      await backend.stop();
    },
  );
  testWidgets('failed automatic reopen keeps the subtitles for a manual retry', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      commands.add(call);
      if (call.method == 'open' && call.arguments['generation'] == 2) {
        throw PlatformException(code: 'MEDIA');
      }
      return null;
    });
    await backend.open(
      first,
      vod: NetworkSource(
        videoSource: first.uri,
        audioSource: null,
        routes: const {},
        recover: (reason, attempt, active) async => NetworkSource(
          videoSource: second.uri,
          audioSource: null,
          routes: const {},
        ),
      ),
    );
    await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
    await event(1, clock: tester, position: 1200);
    expect(backend.caption.value, '第一句');
    await event(1, clock: tester, error: 'ERROR_CODE_IO_NETWORK_CONNECTION_FAILED', failedAt: 6200);
    await tester.pump();
    expect(backend.lastFailure, isNotNull);
    await backend.reload(play: false);
    expect(commands.last.arguments['offset'], 6200);
    expect(backend.caption.value, '第二句');
    await backend.open(second, play: false);
    await event(4, clock: tester, position: 6200);
    expect(backend.caption.value, isEmpty);
  });

  testWidgets('a subtitle selection during recovery wins over the old track', (
    tester,
  ) async {
    final opening = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      commands.add(call);
      if (call.method == 'open' && call.arguments['generation'] == 2) {
        await opening.future;
      }
      return null;
    });
    await backend.open(
      first,
      vod: NetworkSource(
        videoSource: first.uri,
        audioSource: null,
        routes: const {},
        recover: (reason, attempt, active) async => NetworkSource(
          videoSource: second.uri,
          audioSource: null,
          routes: const {},
        ),
      ),
    );
    await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
    await event(
      1,
      clock: tester,
      error: 'ERROR_CODE_IO_NETWORK_CONNECTION_FAILED',
      failedAt: 1200,
    );
    expect(backend.sourceGeneration, 2);
    expect(backend.caption.value, '第一句');
    await backend.setSubtitleTrack(
      SubtitleTrack.uri('memory://${cues.replaceAll("第一句", "新字幕")}'),
    );
    opening.complete();
    await tester.pump();
    await event(2, clock: tester, position: 1500, frameMs: 100);
    expect(backend.caption.value, '新字幕');
    await backend.stop();
  });

  test('a subtitle already being parsed survives a reload of the same episode', () async {
    await backend.open(first, play: false);
    final raw = 'memory://$cues\n\n${'NOTE test\n\n' * 4600}';
    final loading = backend.setSubtitleTrack(SubtitleTrack.uri(raw));
    await backend.reload(play: false);
    await loading;
    await event(2, position: 1400);
    expect(backend.caption.value, '第一句');
  });

  testWidgets('a late recovery cannot restart paused or replaced media', (
    tester,
  ) async {
    for (final replace in [false, true]) {
      final pending = Completer<NetworkSource?>();
      await backend.open(
        first,
        vod: NetworkSource(
          videoSource: first.uri,
          audioSource: null,
          routes: const {},
          recover: (reason, attempt, active) => pending.future,
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(backend.lastRecovery, 'BUFFERING_TIMEOUT');
      if (replace) {
        await backend.open(second, play: false);
      } else {
        await backend.pause();
      }
      final count = commands.length;
      pending.complete(
        NetworkSource(
          videoSource: second.uri,
          audioSource: null,
          routes: const {},
        ),
      );
      await tester.pump(const Duration(seconds: 35));
      expect(commands.length, count);
    }
  });

  testWidgets(
    'stalled VOD reopens once at the same position then offers a retry',
    (tester) async {
      await backend.open(first, play: false);
      await tester.pump(const Duration(seconds: 25));
      expect(commands, hasLength(1));
      await backend.play();
      await tester.pump(const Duration(seconds: 19));
      expect(backend.sourceGeneration, 1);
      await event(
        1,
        clock: tester,
        position: 3100,
        buffering: true,
        buffered: 3200,
      );
      await tester.pump(const Duration(seconds: 19));
      expect(backend.sourceGeneration, 1);
      await event(
        1,
        clock: tester,
        position: 3100,
        buffering: true,
        buffered: 3200,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(backend.sourceGeneration, 2);
      expect(commands.last.method, 'open');
      expect(commands.last.arguments['offset'], 3100);
      expect(commands.last.arguments['play'], isTrue);
      await event(1, clock: tester, position: 9200);
      await tester.pump(const Duration(seconds: 20));
      expect(backend.lastFailure, contains('TIMEOUT'));
      expect(backend.state.buffering, isFalse);
      expect(commands.last.method, 'stop');
      await tester.pump(const Duration(minutes: 1));
      expect(backend.sourceGeneration, 2);
    },
  );

  testWidgets(
    'VOD progress, pause, replacement and disposal cancel stale retries',
    (tester) async {
      await backend.open(first);
      await tester.pump(const Duration(seconds: 16));
      await event(
        1,
        clock: tester,
        position: 1000,
        buffering: true,
        buffered: 3500,
      );
      await tester.pump(const Duration(seconds: 8));
      expect(backend.sourceGeneration, 1);
      await backend.pause();
      await event(1, clock: tester, buffering: true);
      await tester.pump(const Duration(seconds: 30));
      expect(commands.last.method, 'pause');
      await backend.play();
      await tester.pump(const Duration(seconds: 10));
      await backend.open(second);
      await tester.pump(const Duration(seconds: 12));
      expect(backend.sourceGeneration, 2);
      await event(2, clock: tester);
      await tester.pump(const Duration(seconds: 30));
      expect(backend.sourceGeneration, 2);
      await backend.open(first);
      await backend.dispose();
      await tester.pump(const Duration(minutes: 1));
      expect(commands.last.method, 'dispose');
      expect(backend.lastFailure, isNull);
    },
  );

  testWidgets('live and local sources never use the VOD buffer retry', (
    tester,
  ) async {
    await backend.open(
      const Media('https://example.invalid/live', extras: {'live': '1'}),
    );
    await tester.pump(const Duration(minutes: 1));
    await backend.open(const Media('file:///example.mp4'));
    await tester.pump(const Duration(minutes: 1));
    expect(commands.map((call) => call.method), ['open', 'open']);
  });

  testWidgets(
    'Live Photo honors pause, Home, rapid changes, errors and completion',
    (tester) async {
      await backend.dispose();
      commands.clear();
      const a = 'https://example.invalid/a.mp4',
          b = 'https://example.invalid/b.mp4',
          c = 'https://example.invalid/c.mp4';
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('article'))),
      );
      unawaited(
        tvLivePhoto(tester.element(find.text('article')), [
          '',
          a,
          a,
          b,
          c,
        ], initial: 3),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(commands.single.method, 'open');
      expect(commands.single.arguments['url'], b);
      expect(find.textContaining('2 / 3'), findsOneWidget);
      final id = commands.single.arguments['id'] as int;
      Future<void> key(LogicalKeyboardKey value) async {
        await tester.sendKeyEvent(value);
        await tester.pump();
      }

      Future<void> background() async {
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pump();
        }
      }

      commands.clear();
      await background();
      expect(commands.map((c) => c.method), ['pause', 'play']);
      commands.clear();
      await key(LogicalKeyboardKey.mediaPause);
      expect(find.textContaining('已暂停'), findsOneWidget);
      await background();
      expect(commands.map((c) => c.method), ['pause']);
      await key(LogicalKeyboardKey.mediaPlayPause);
      expect(commands.last.method, 'play');
      expect(find.textContaining('已暂停'), findsNothing);
      final pending = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        if (call.method == 'open' && call.arguments['generation'] == 2) {
          await pending.future;
        }
        return null;
      });
      commands.clear();
      await key(LogicalKeyboardKey.pageDown);
      expect(find.textContaining('3 / 3'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 10));
      expect(commands.map((v) => v.method), ['open']);
      expect(commands.single.arguments['url'], c);
      await key(LogicalKeyboardKey.arrowRight);
      await key(LogicalKeyboardKey.pageUp);
      await key(LogicalKeyboardKey.arrowRight);
      pending.complete();
      await tester.pump();
      expect(commands.map((c) => c.arguments['url']), [c, a]);
      expect(find.textContaining('1 / 3'), findsOneWidget);
      Future<void> signal(int generation, {bool failed = false}) async {
        final method = failed ? 'failure' : 'state';
        final msg = MethodCall(method, {
          'id': id,
          'generation': generation,
          'position': 5000,
          'buffer': 5000,
          'duration': 5000,
          'width': 800,
          'height': 400,
          'playing': false,
          'ended': true,
          'buffering': false,
          'error': failed ? 'network' : null,
          'textureId': 4,
          'frameReady': false,
        });
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(msg),
          (_) {},
        );
        await tester.pump();
      }

      await signal(2, failed: true);
      expect(find.textContaining('播放失败'), findsNothing);
      await signal(3, failed: true);
      expect(find.textContaining('播放失败'), findsOneWidget);
      commands.clear();
      await background();
      expect(commands, isEmpty);
      await key(LogicalKeyboardKey.enter);
      expect(commands.single.arguments['url'], a);
      await signal(4);
      commands.clear();
      await background();
      expect(commands, isEmpty);
      await key(LogicalKeyboardKey.mediaPlay);
      expect(commands.single.arguments['url'], a);
      await key(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(TvMedia3.hasOwner, isFalse);
      expect(commands.last.method, 'dispose');
      expect(find.text('article'), findsOneWidget);
    },
  );

  test('duck events only adjust the media gain and share mute with marked segments', () async {
    final focus = TvAudioFocus();
    final segment = SegmentMute();
    await backend.open(first);
    await backend.setVolume(38);
    commands.clear();
    void duck(bool active, {bool playing = true}) => focus.update(
      AudioInterruptionEvent(active, AudioInterruptionType.duck),
      player: backend,
      playing: playing,
      pause: () => fail('pause'),
      resume: () => fail('play'),
    );
    duck(false);
    duck(true, playing: false);
    duck(false);
    expect(commands, isEmpty);
    duck(true);
    duck(true);
    expect(backend.state.volume, 19);
    await segment.mute(backend);
    expect(backend.state.volume, 0);
    duck(false);
    expect(backend.state.volume, 0);
    await segment.release();
    expect(backend.state.volume, 38);
    await segment.mute(backend);
    duck(true);
    expect(backend.state.volume, 0);
    await segment.release();
    expect(backend.state.volume, 19);
    focus.cancel();
    duck(false);
    expect(backend.state.volume, 38);
    expect(commands.map((e) => e.arguments['value']), [
      .19,
      0,
      .38,
      0,
      .19,
      .38,
    ]);
  });

  test(
    'audio focus gain resumes only its current transient pause once',
    () async {
      final focus = TvAudioFocus();
      var paused = 0, played = 0;
      void send(
        bool begin, {
        AudioInterruptionType type = AudioInterruptionType.pause,
        bool playing = false,
      }) {
        focus.update(
          AudioInterruptionEvent(begin, type),
          player: backend,
          playing: playing,
          pause: () => ++paused,
          resume: () => ++played,
        );
      }

      send(true, playing: true);
      send(true);
      expect(focus.interrupted, isTrue);
      expect(paused, 1);
      send(false);
      send(false);
      expect(played, 1);
      send(true, playing: true);
      focus.cancel();
      send(false);
      expect(played, 1);
      send(true, playing: true);
      send(true, type: AudioInterruptionType.unknown);
      send(false);
      expect(played, 1);
      send(true, playing: true);
      await backend.dispose();
      backend = TvMedia3('another player');
      send(false);
      expect(played, 1);
      expect(paused, 4);
    },
  );

  test('mute spans overlap, preserve volume and never seek, including a mark at zero', () async {
    await backend.open(first);
    await backend.setVolume(37);
    await event(1, position: 0);
    final blocks = _Blocks(backend);
    addTearDown(blocks.onClose);
    commands.clear();
    SegmentItemModel mark(String id, int begin, int end) => SegmentItemModel(
      uuid: id,
      category: 'sponsor',
      actionType: 'mute',
      segment: [begin, end],
    );
    blocks.handleSBData([mark('1', 0, 400), mark('2', 200, 1500)]);
    expect(blocks.getFirstSegment(), isNull);
    await event(1, position: 245);
    await event(1, position: 700);
    expect(backend.state.volume, 0);
    await event(1, position: 1510);
    expect(backend.state.volume, 37);
    expect(commands.map((e) => e.method), ['volume', 'volume']);
    expect(commands.last.arguments['value'], .37);
    await event(1, position: 300);
    expect(
      backend.state.volume,
      37,
      reason: 'skip once must also apply to mute',
    );
    blocks
      ..resetBlock()
      ..handleSBData([mark('3', 250, 1700)]);
    await event(1, position: 360);
    expect(backend.state.volume, 0);
    blocks.editingSegments = true;
    expect(backend.state.volume, 37);
    blocks.editingSegments = false;
    expect(backend.state.volume, 0);
    blocks.cancelBlockListener();
    expect(backend.state.volume, 37);
    expect(commands.where((e) => e.method == 'seek'), isEmpty);
  });

  test('subsecond autoplay markers issue one seek and ignore an invalid future action', () async {
    await backend.open(first);
    await event(1, position: 25);
    final blocks = _Blocks(backend);
    addTearDown(blocks.onClose);
    commands.clear();
    blocks.handleSBData([
      SegmentItemModel(
        uuid: 'x',
        category: 'sponsor',
        actionType: 'other',
        segment: [10, 4800],
      ),
      SegmentItemModel(
        uuid: '1',
        category: 'sponsor',
        actionType: 'skip',
        segment: [150, 660],
      ),
    ]);
    await event(1, position: 239);
    await event(1, position: 375);
    await event(1, position: 814);
    expect(commands.single.method, 'seek');
    expect(commands.single.arguments['value'], 660);
  });

  test('external texture zero waits for the first frame and never bleeds into the next episode', () async {
    await backend.open(first);
    expect(commands.single.arguments['render'], 0);
    expect(backend.output.value, isNull);
    await event(1, texture: 0);
    expect(backend.output.value, isNull);
    await event(1, texture: 0, rendered: true);
    expect(backend.output.value, 0);
    expect(backend.renderLabel, contains('自动'));
    await backend.open(second);
    await event(1, texture: 0, rendered: true);
    expect(backend.output.value, isNull);
    await event(2, texture: 1, rendered: true);
    expect(backend.output.value, 1);
    await backend.reload();
    await event(3);
    expect(backend.output.value, -1);
    expect(backend.renderLabel, 'SurfaceView');
  });

  test(
    'explicit compatibility texture can fall back without changing preferences',
    () async {
      await GStorage.setting.put('tv.render', 2);
      addTearDown(() => GStorage.setting.delete('tv.render'));
      await backend.dispose();
      backend = TvMedia3('test');
      await backend.open(first);
      expect(commands.last.arguments['render'], 2);
      await event(1, texture: 31, rendered: true);
      expect(backend.renderLabel, '兼容纹理');
      await backend.reload();
      await event(2);
      expect(backend.renderLabel, 'SurfaceView');
      expect(GStorage.setting.get('tv.render'), 2);
    },
  );

  test(
    'late failures, end and size callbacks cannot change a later episode',
    () async {
      final errors = <String>[], finished = <bool>[];
      backend.stream.error.listen(errors.add);
      backend.stream.completed.listen(finished.add);
      await backend.open(first, play: false);
      expect(commands.single.arguments['offset'], 1000);
      expect(commands.single.arguments['play'], false);
      expect(
        commands.single.arguments['audio'],
        'https://example.invalid/audio',
      );
      await event(1);
      expect(backend.state.width, 1920);
      expect(backend.state.playing, isTrue);
      await backend.open(second);
      await event(1, error: 'ERROR_CODE_IO_NETWORK_CONNECTION_FAILED');
      await event(1, ended: true);
      await event(2, id: backend.id + 1);
      expect(backend.state.buffering, isTrue);
      expect(backend.state.width, 0);
      expect(backend.state.position, Duration.zero);
      expect(finished, isNot(contains(true)));
      expect(errors, isEmpty);
      await event(2, position: 2400);
      await event(2, ended: true, position: 12000);
      await event(2, ended: true, position: 12000);
      expect(finished.where((e) => e), hasLength(1));
    },
  );

  testWidgets(
    'captions clear the heatmap and buttons, never resize video or lose new cues during previews',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      for (final size in [
        const Size(1280, 720),
        const Size(2400, 1080),
        const Size(720, 405),
      ]) {
        tester.view.physicalSize = size;
        backend.caption.value = '第一句';
        const surface = SizedBox.expand(key: ValueKey('surface'));
        Future<void> frame({
          bool controls = false,
          bool preview = false,
          bool audience = false,
          bool timeline = false,
          double bottom = 24,
          double panel = 0,
        }) async {
          final config = SubtitleViewConfiguration(
            padding: EdgeInsets.only(bottom: bottom),
            style: const TextStyle(fontSize: 16, height: 1.5),
            textScaleFactor: 1,
          );
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2),
                ),
                child: TvSubtitleInsets(
                  audience: audience,
                  controls: controls,
                  preview: preview,
                  timeline: timeline,
                  panelWidth: panel,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      surface,
                      TvSubtitleArea(
                        bottom: config.padding.bottom,
                        child: TvMediaSubtitle(backend, config),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(tester.getSize(find.byWidget(surface)), size);
        }

        double inset() =>
            size.height -
            tester.getBottomLeft(find.text(backend.caption.value)).dy;
        await frame();
        expect(inset(), closeTo(24, 0.1));
        final height = tester.getSize(find.text('第一句')).height;
        expect(height, closeTo(24, 1));
        final scale = (size.width / 1024).clamp(0.0, size.height / 504);
        await frame(controls: true);
        expect(inset(), closeTo(171 * scale, 0.1));
        await frame(controls: true, preview: true);
        expect(find.text('第一句'), findsNothing);
        backend.caption.value = '第二句';
        await tester.pump();
        expect(find.text('第二句', skipOffstage: false), findsOneWidget);
        await frame(controls: true);
        expect(inset(), closeTo(171 * scale, 0.1));
        await frame(audience: true, timeline: true, bottom: 8);
        expect(inset(), closeTo(47 * scale, 0.1));
        await frame(timeline: true, bottom: 8);
        expect(inset(), closeTo(20 * scale, 0.1));
        backend.caption.value =
            'Long caption with enough words to fill more than one line at a narrow width. ' *
            2;
        await frame(panel: 390, audience: true);
        final rect = tester.getRect(find.text(backend.caption.value));
        expect(rect.right, lessThan(size.width - 390 * scale));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.height, greaterThan(height));
        await frame();
        expect(
          tester.getCenter(find.text(backend.caption.value)).dx,
          closeTo(size.width / 2, 1),
        );
        backend.caption.value = '第三句';
        await frame(bottom: 96);
        expect(inset(), closeTo(96, 0.1));
        await frame(controls: true, bottom: 171 * scale + 20);
        expect(inset(), closeTo(171 * scale + 20, 0.1));
        await frame(bottom: 8);
        expect(inset(), closeTo(8, 0.1));
      }
      expect(tester.takeException(), isNull);
    },
  );

  test('invalid replacement keeps subtitles and a slow track cannot leak into the next episode', () async {
    await backend.open(first);
    await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
    await expectLater(
      backend.setSubtitleTrack(
        const SubtitleTrack.uri('memory://<html>error</html>'),
      ),
      throwsFormatException,
    );
    await event(1, position: 1300);
    expect(backend.caption.value, '第一句');
    final raw = 'memory://$cues\n\n${'NOTE test\n\n' * 4600}';
    final loading = backend.setSubtitleTrack(SubtitleTrack.uri(raw));
    await backend.open(second);
    await loading;
    await event(2, position: 1300);
    expect(backend.caption.value, isEmpty);
  });

  test('same-texture episode reuse still waits for a fresh frame and drops old errors', () async {
    await backend.open(first);
    await event(1, texture: 12, rendered: true);
    expect(backend.output.value, 12);
    await backend.open(second);
    await event(2, texture: 12);
    await event(1, texture: 12, rendered: true);
    await event(1, error: 'ERROR_CODE_DECODING_FAILED');
    expect(backend.output.value, isNull);
    expect(backend.lastFailure, isNull);
    await event(2, texture: 12, rendered: true);
    expect(backend.output.value, 12);
  });

  test('decoder failure reopens once at the failed seek and preserves paused subtitles', () async {
    await backend.open(first);
    await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
    await event(1, position: 1450);
    await event(1, error: 'ERROR_CODE_DECODING_FAILED', failedAt: 6311);
    final firstError = backend.lastFailure!;
    expect(backend.tryRecoverDecoder(firstError, play: false), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(backend.decoderRetried, isTrue);
    expect(commands.last.arguments['play'], false);
    expect(commands.last.arguments['offset'], 6311);
    expect(backend.caption.value, '第二句');
    await event(2, error: 'ERROR_CODE_DECODING_FAILED');
    expect(backend.tryRecoverDecoder(firstError, play: true), isFalse);
    expect(backend.lastFailure, firstError);
    expect(commands, hasLength(2));
    await backend.open(second);
    expect(backend.tryRecoverDecoder(firstError, play: true), isFalse);
    expect(backend.decoderRetried, isFalse);
    await event(3, error: 'ERROR_CODE_IO_BAD_HTTP_STATUS');
    expect(
      backend.tryRecoverDecoder(backend.lastFailure!, play: true),
      isFalse,
    );
    await backend.open(second);
    await event(4, error: 'ERROR_CODE_DECODING_FAILED');
    expect(backend.tryRecoverDecoder(backend.lastFailure!, play: true), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(commands.last.arguments['play'], true);
  });

  test('rejected decoder retry ends buffering once and retains cues for a manual retry', () async {
    final errors = <String>[];
    backend.stream.error.listen(errors.add);
    await backend.open(first);
    await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
    await event(1, error: 'ERROR_CODE_DECODING_FAILED', failedAt: 6234);
    final error = backend.lastFailure!;
    messenger.setMockMethodCallHandler(channel, (call) async {
      commands.add(call);
      if (call.method == 'open' && call.arguments['generation'] == 2) {
        throw PlatformException(code: 'unavailable');
      }
      return null;
    });
    expect(backend.tryRecoverDecoder(error, play: false), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(backend.lastFailure, error);
    expect(backend.tryRecoverDecoder(error, play: true), isFalse);
    expect(backend.state.playing, isFalse);
    expect(backend.state.buffering, isFalse);
    await event(2, error: 'ERROR_CODE_DECODING_FAILED');
    expect(errors, [error, error]);
    await backend.reload(play: false);
    expect(backend.lastFailure, isNull);
    expect(commands.last.arguments['offset'], 6234);
    expect(commands.last.arguments['play'], isFalse);
    expect(backend.caption.value, '第二句');
  });

  test('decoder recovery never retries live streams', () async {
    await backend.open(
      const Media('https://example.invalid/stream', extras: {'live': '1'}),
    );
    await event(1, error: 'ERROR_CODE_DECODING_FAILED', failedAt: 6234);
    expect(
      backend.tryRecoverDecoder(backend.lastFailure!, play: true),
      isFalse,
    );
    expect(commands, hasLength(1));
    expect(backend.state.buffering, isFalse);
  });

  test(
    'failed decoder re-open reports once and cannot restart a newer item',
    () async {
      final errors = <String>[];
      backend.stream.error.listen(errors.add);
      await backend.open(first);
      final pending = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        if (call.method == 'open' && call.arguments['generation'] == 2) {
          await pending.future;
          throw PlatformException(code: 'unavailable');
        }
        return null;
      });
      await event(1, error: 'ERROR_CODE_DECODING_FAILED');
      expect(
        backend.tryRecoverDecoder(backend.lastFailure!, play: true),
        isTrue,
      );
      await backend.open(second);
      pending.complete();
      await Future<void>.delayed(Duration.zero);
      expect(commands, hasLength(3));
      expect(errors, hasLength(1));
      expect(backend.lastFailure, isNull);
      expect(backend.decoderRetried, isFalse);
    },
  );

  test(
    'error ends the spinner exactly once and a retry resumes with subtitles',
    () async {
      final errors = <String>[];
      backend.stream.error.listen(errors.add);
      await backend.open(first);
      await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
      expect(backend.caption.value, '第一句');
      await event(1, position: 6200);
      expect(backend.caption.value, '第二句');
      await event(1, error: 'ERROR_CODE_IO_BAD_HTTP_STATUS');
      await event(1, error: 'ERROR_CODE_IO_BAD_HTTP_STATUS');
      await event(1, position: 11200);
      expect(errors, hasLength(1));
      expect(backend.state.playing, isFalse);
      expect(backend.state.buffering, isFalse);
      await backend.reload();
      expect(commands.last.arguments['offset'], 6200);
      expect(backend.lastFailure, isNull);
      expect(backend.caption.value, '第二句');
      await event(2, position: 7900);
      expect(backend.caption.value, isEmpty);
      await backend.seek(const Duration(seconds: -9));
      expect(commands.last.arguments['value'], 0);
      await backend.seek(const Duration(minutes: 10));
      expect(commands.last.arguments['value'], 12000);
    },
  );

  test(
    'named decoder is session scoped and preserves paused captions and delay',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        if (call.method == 'decoders') return ['c2.test.avc.decoder'];
        return null;
      });
      expect(await backend.decoderNames(), isEmpty);
      await backend.open(first, play: false);
      await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
      backend.subtitleDelayMs = 2000;
      expect(backend.caption.value, isEmpty);
      final name = (await backend.decoderNames()).single;
      expect(commands.last.arguments['generation'], 1);
      await backend.changeDecoder(.hardware, 1, preferredDecoder: name);
      expect(commands.last.arguments['preferredDecoder'], name);
      expect(commands.last.arguments['offset'], 1000);
      expect(commands.last.arguments['play'], false);
      expect(backend.caption.value, isEmpty);
      backend.subtitleDelayMs = 0;
      expect(backend.caption.value, '第一句');
      await backend.changeDecoder(.hardware, 1);
      expect(backend.preferredDecoder, name);
      await backend.changeDecoder(.hardware, 2);
      expect(backend.preferredDecoder, isNull);
      expect(commands.last.arguments.containsKey('preferredDecoder'), isFalse);
    },
  );

  test(
    'audio balance applies without reloading and survives a decoder change',
    () async {
      await backend.open(first, play: false);
      expect(commands.single.arguments['balance'], 0);
      await backend.setBalance(2);
      expect(commands.last.method, 'balance');
      expect(commands.last.arguments['value'], 2);
      expect(backend.sourceGeneration, 1);
      await backend.changeDecoder(.compatible, 1);
      expect(commands.last.arguments['balance'], 2);
      expect(commands.last.arguments['play'], false);
    },
  );

  test(
    'specific decoder applies only within the chosen video codec family',
    () async {
      const avc = Media(
        'https://example.invalid/avc',
        extras: {'videoCodec': 'avc1'},
      );
      const hevc = Media(
        'https://example.invalid/hevc',
        extras: {'videoCodec': 'hev1'},
      );
      await backend.open(avc, play: false);
      await backend.changeDecoder(
        .hardware,
        1,
        preferredDecoder: 'avc.test',
        play: false,
      );
      expect(commands.last.arguments['videoCodec'], 'avc1');
      expect(commands.last.arguments['preferredDecoder'], 'avc.test');
      await backend.open(avc, play: false);
      expect(backend.preferredDecoder, 'avc.test');
      await backend.open(hevc, play: false);
      expect(backend.preferredDecoder, isNull);
      expect(commands.last.arguments['videoCodec'], 'hev1');
      expect(commands.last.arguments.containsKey('preferredDecoder'), isFalse);
      expect(commands.last.arguments['play'], false);
    },
  );

  test('decoder recovery respects an explicit pause even if the last frame reported playing', () async {
    await backend.open(first);
    await event(1, position: 4200);
    await backend.changeDecoder(.compatible, 1, play: false);
    expect(commands.last.arguments['play'], isFalse);
    expect(commands.last.arguments['offset'], 4200);
    await event(2, error: 'ERROR_CODE_DECODING_FAILED');
    await backend.changeDecoder(.hardware, 2, play: false);
    expect(commands.last.arguments['play'], isFalse);
  });

  test(
    'decoder changes preserve a paused video, captions and preferences',
    () async {
      await backend.open(first, play: false);
      await backend.setSubtitleTrack(const SubtitleTrack.uri('memory://$cues'));
      final mode = backend.decoderMode;
      expect(mode, TvDecoderMode.hardware);
      await backend.changeDecoder(.compatible, 1);
      expect(commands.last.arguments.containsKey('proxyHost'), isFalse);
      expect(commands.last.arguments.containsKey('proxyPort'), isFalse);
      expect(commands.last.arguments['offset'], 1000);
      expect(commands.last.arguments['play'], false);
      expect(commands.last.arguments['compatibility'], true);
      expect(commands.last.arguments['software'], false);
      expect(backend.caption.value, '第一句');
      expect(TvDecoderMode.preferred, mode);
      await backend.changeDecoder(.hardware, 1);
      await backend.changeDecoder(.compatible, 2);
      expect(commands, hasLength(2));
      await event(2, position: 5800);
      await backend.changeDecoder(.software, 2);
      expect(commands.last.arguments['play'], true);
      expect(commands.last.arguments['software'], true);
      expect(commands.last.arguments['compatibility'], false);
      expect(commands.last.arguments['offset'], 5800);
      expect(backend.caption.value, '第二句');
      await event(3, error: 'ERROR_CODE_DECODING_FAILED');
      await backend.changeDecoder(.hardware, 3);
      expect(commands.last.arguments['offset'], 5800);
      expect(commands.last.arguments['software'], false);
      expect(commands.last.arguments['compatibility'], false);
      expect(commands.last.arguments['play'], true);
      expect(backend.lastFailure, isNull);
      expect(backend.sourceGeneration, 4);
    },
  );

  test('local segmented media keeps file URI, estimated lengths, volume and subtitle on reload', () async {
    final sub = File.fromUri(scratch.uri.resolve('缓存 测试.vtt'));
    await sub.writeAsString(cues);
    final url = scratch.uri.resolve('缓存 一.mp4').toString();
    await backend.setVolume(45);
    await backend.setRate(1.5);
    await backend.open(
      Media(url, extras: const {'durationMs': '12000'}),
      parts: [
        (url: url, durationMs: 4000),
        (url: 'file:///test/part2.mp4', durationMs: 0),
      ],
    );
    final open = commands.last.arguments as Map;
    expect(open['url'], url);
    expect(open['parts'][1]['durationMs'], 8000);
    expect(open['rate'], 1.5);
    expect(open['volume'], .45);
    await backend.setSubtitleTrack(SubtitleTrack.uri(sub.uri.toString()));
    await event(1);
    expect(backend.caption.value, '第一句');
    await backend.reload();
    expect(commands.last.arguments['parts'], open['parts']);
    await backend.open(second);
    expect(backend.caption.value, isEmpty);
    await event(3);
    expect(backend.caption.value, isEmpty);
  });

  test('live reload uses the live edge, old disposed owner cannot control the active player', () async {
    const live = Media(
      'https://example.invalid/stream.m3u8',
      start: Duration(minutes: 5),
      extras: {'live': '1'},
    );
    final old = backend;
    expect(TvMedia3.hasOwner, isTrue);
    await old.open(first);
    backend = TvMedia3('LiveTest');
    await backend.open(live);
    await event(1, position: 178000);
    await old.pause();
    await old.dispose();
    await old.dispose();
    expect(commands.where((c) => c.method == 'pause'), isEmpty);
    expect(commands.where((c) => c.method == 'dispose'), hasLength(1));
    await backend.reload();
    expect(commands.last.arguments['live'], isTrue);
    expect(commands.last.arguments['offset'], 0);
    await event(2, position: 6000);
    expect(backend.state.position, const Duration(seconds: 6));
    expect(TvMedia3.hasOwner, isTrue);
    await backend.dispose();
    expect(TvMedia3.hasOwner, isFalse);
  });
}

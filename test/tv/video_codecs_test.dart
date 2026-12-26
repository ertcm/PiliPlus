import 'dart:async';

import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/pages/tv/video_codecs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus.tv/media');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late TvVideoCodecs device;
  setUp(() => device = TvVideoCodecs());
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  const avc = VideoDecodeFormatType.AVC;
  const hevc = VideoDecodeFormatType.HEVC;
  const av1 = VideoDecodeFormatType.AV1;
  const android9 = {avc: true, hevc: true, av1: false};

  test('confirmed recovery is scoped to the video, quality and decoder', () {
    int now = 10;
    final hints = TvCodecHints(clock: () => now);
    final confirm = hints.afterRecovery(
      cid: 33,
      quality: 80,
      decoder: 1,
      original: avc,
      working: hevc,
      reason: 'FRAME_STALL',
    );
    VideoDecodeFormatType? match({
      int cid = 33,
      int quality = 80,
      int decoder = 1,
      VideoDecodeFormatType original = avc,
    }) => hints.lookup(
      cid: cid,
      quality: quality,
      decoder: decoder,
      original: original,
    );
    expect(match(), isNull);
    confirm!();
    expect(match(), hevc);
    expect(match(cid: 32), isNull);
    expect(match(decoder: 0), isNull);
    expect(match(quality: 64), isNull);
    expect(match(original: av1), isNull);
    now += const Duration(minutes: 30).inMilliseconds;
    expect(match(), isNull);
  });

  test('network retries do not change codec hints and old videos expire', () {
    final hints = TvCodecHints();
    for (final reason in ['IO_TIMEOUT', 'FRAME_TIMEOUT', 'BUFFERING_TIMEOUT']) {
      expect(
        hints.afterRecovery(
          cid: 33,
          quality: 80,
          decoder: 1,
          original: avc,
          working: av1,
          reason: reason,
        ),
        isNull,
      );
    }
    for (var cid = 1; cid <= 17; cid++) {
      hints.afterRecovery(
        cid: cid,
        quality: 80,
        decoder: 1,
        original: avc,
        working: hevc,
        reason: 'ERROR_CODE_DECODING_FAILED',
      )!();
    }
    VideoDecodeFormatType? lookup(int id) =>
        hints.lookup(cid: id, quality: 80, decoder: 1, original: avc);
    expect(lookup(1), isNull);
    expect(lookup(2), hevc);
    expect(lookup(17), hevc);
  });

  test('AVC recovery prioritizes supported HEVC over absent AV1', () {
    expect(
      tvCodecOrder([avc, av1], android9, current: avc, switchCodec: true),
      [hevc, avc, av1],
    );
    expect(tvCodecOrder([av1, avc], android9), [avc, hevc, av1]);
    expect(tvCodecOrder([av1], android9), [avc, hevc, av1]);
    expect(tvCodecOrder([av1, avc], const {}), [av1, avc]);
    expect(tvCodecOrder([avc, av1], const {}, current: hevc), [hevc, avc, av1]);
  });
  test('unknown capabilities are preserved and a viable current format is tried before unsupported formats', () {
    expect(tvCodecOrder([av1, avc], const {avc: true}), [av1, avc]);
    expect(tvCodecOrder([hevc, av1], android9, current: avc), [avc, hevc, av1]);
    expect(
      tvCodecOrder(
        [av1, avc],
        const {avc: true, av1: false},
        current: avc,
        switchCodec: true,
      ),
      [avc, av1],
    );
    expect(
      tvCodecOrder([hevc, avc], android9, current: hevc, switchCodec: true),
      [avc, hevc],
    );
  });

  testWidgets(
    'concurrent pages share one lookup and a late answer benefits subsequent retries',
    (tester) async {
      final result = Completer<Map<String, bool>>();
      int calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) {
        expect(call.method, 'codecSupport');
        calls++;
        return result.future;
      });
      final first = device.probe();
      final second = device.probe();
      await tester.pump(const Duration(milliseconds: 355));
      expect(await first, isEmpty);
      expect(await second, isEmpty);
      result.complete({'AVC': true, 'HEVC': true, 'AV1': false});
      await tester.pump();
      expect(await device.probe(), android9);
      expect(calls, 1);
    },
  );

  test(
    'platform errors and empty device lists do not permanently disable codecs',
    () async {
      expect(await device.probe(), isEmpty);
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'SERVICE'),
      );
      expect(await device.probe(), isEmpty);
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'AVC': false, 'HEVC': false},
      );
      expect(await device.probe(), isEmpty);
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'AVC': true, 'AV1': false},
      );
      expect(await device.probe(), {avc: true, av1: false});
    },
  );
}

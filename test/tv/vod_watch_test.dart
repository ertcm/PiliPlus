import 'package:PiliPlus/pages/tv/vod_watch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TvVodWatch watch;
  setUp(() => watch = TvVodWatch());
  String? tick({
    bool ready = false,
    bool frame = false,
    int ms = 0,
    int buffer = 0,
    bool recovering = false,
    bool videoBuffered = false,
  }) => watch.tick(
    ready: ready,
    frame: frame,
    position: ms,
    buffer: buffer,
    buffering: !ready,
    recovering: recovering,
    videoBuffered: videoBuffered,
  );

  test('a trickle of bytes cannot keep the first frame pending forever', () {
    for (int i = 1; i < 16; i++) {
      expect(tick(buffer: i), isNull);
    }
    expect(tick(buffer: 16), 'FRAME_TIMEOUT');
  });
  test(
    'a stuck renderer with playable data tries a codec before a URL refresh',
    () {
      expect(tick(ready: true, frame: true, ms: 1234), isNull);
      for (var i = 0; i < 5; i++) {
        expect(
          tick(frame: true, ms: 1234, buffer: 14500, videoBuffered: true),
          isNull,
        );
      }
      expect(
        tick(frame: true, ms: 1234, buffer: 14500, videoBuffered: true),
        'FRAME_STALL',
      );
      watch.reopened();
      for (int i = 0; i < 9; i++) {
        expect(tick(buffer: 9000, videoBuffered: true), isNull);
      }
      expect(tick(buffer: 9000, videoBuffered: true), 'FRAME_STALL');
    },
  );
  test('motion and short buffers reset the renderer stall timer', () {
    for (int i = 0; i < 12; i++) {
      expect(
        tick(
          frame: true,
          ms: i < 5 ? 10 : 80,
          buffer: 7500 + i,
          videoBuffered: i != 8,
        ),
        isNull,
      );
    }
    for (int i = 0; i < 7; i++) {
      expect(
        tick(
          frame: true,
          ms: 80,
          buffer: 7500,
          videoBuffered: true,
          recovering: true,
        ),
        isNull,
      );
    }
    expect(tick(frame: true, ready: true, ms: 240), isNull);
  });
  test('no bytes for five seconds triggers a buffer recovery', () {
    for (int i = 0; i < 9; i++) {
      expect(tick(), isNull);
    }
    expect(tick(), 'BUFFERING_TIMEOUT');
  });
  test('moving audio clock does not substitute for a rendered frame', () {
    for (int i = 1; i < 16; i++) {
      expect(tick(ready: true, ms: i * 500), isNull);
    }
    expect(tick(ready: true, ms: 8000), 'FRAME_TIMEOUT');
  });
  test('ready stall and buffer starvation use distinct recoveries', () {
    for (int i = 0; i < 5; i++) {
      expect(tick(ready: true, frame: true), isNull);
    }
    expect(tick(ready: true, frame: true), 'READY_STALL');
  });
  test(
    'stable playback restores retry budget and short rebuffer is allowed',
    () {
      expect(watch.retry(), isTrue);
      for (int i = 0; i < 200; i++) {
        expect(tick(ms: i * 500, ready: true, frame: true), isNull);
      }
      expect(watch.attempts, 0);
      expect(tick(ms: 99500, frame: true), isNull);
    },
  );
  test('reopen and in-flight refresh cannot extend 24 second budget', () {
    for (int i = 0; i < 47; i++) {
      if (i % 12 == 0) watch.reopened();
      expect(tick(recovering: true), isNull);
    }
    expect(tick(recovering: true), 'BUDGET_TIMEOUT');
    expect(watch.retry(), isFalse);
    watch.reset();
    for (var i = 0; i < 3; i++) {
      expect(watch.retry(), isTrue);
      watch.reopened();
    }
    expect(watch.retry(), isFalse);
  });
}

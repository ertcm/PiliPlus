import 'dart:async';

import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:flutter_test/flutter_test.dart';

PlayUrlModel _model([int quality = 80]) => PlayUrlModel.fromJson({
  'accept_quality': [16, 80, 120, 120, -1],
  'support_formats': [
    {'quality': 125},
    {'quality': 120},
    {'quality': 0},
    <String, dynamic>{},
  ],
  'dash': {
    'video': [
      {'id': quality, 'base_url': 'https://example.invalid/$quality.m4s'},
      {'id': 64, 'base_url': 'https://example.invalid/64.m4s'},
      {'id': 112, 'base_url': ''},
    ],
  },
});

void main() {
  test(
    'guest playback and downloads do not add preview to signed-in requests',
    () {
      for (final pref in [true, false]) {
        bool preview(bool loggedIn) => MysteryUnlock.useGuestPreview(
          loggedIn: loggedIn,
          prefer1080: pref,
        );
        expect(preview(true), isFalse);
        expect(preview(false), isTrue);
      }
    },
  );

  test('quality options combine valid streams and advertised formats once', () {
    final model = _model();
    expect(MysteryUnlock.qualityCodes(model), [125, 120, 80, 64, 16]);
    expect(model.dash!.video!.availableVideoQualities, {80, 64});
    model.supportFormats = null;
    expect(MysteryUnlock.qualityCodes(model), [120, 80, 64, 16]);
  });

  test('progressive previews do not advertise switchable DASH qualities', () {
    final model = _model()..dash = null;
    expect(MysteryUnlock.qualityCodes(model), isEmpty);
    final empty = _model();
    empty.dash!.video!.clear();
    expect(MysteryUnlock.qualityCodes(empty), isEmpty);
  });

  test('available or unlisted qualities never make another request', () async {
    final model = _model();
    var requests = 0;
    for (final id in [80, 64, 999, 0]) {
      final ok = await MysteryUnlock.ensureQuality(
        model,
        id,
        current: () => true,
        load: () async {
          requests++;
          return null;
        },
      );
      expect(ok, id == 80 || id == 64);
    }
    expect(requests, 0);
  });

  test('only the selected stream is added on success', () async {
    final model = _model();
    final original = model.dash!.video!.first;
    final extra = _model(120).dash!.video!..add(_model(125).dash!.video!.first);
    expect(
      await MysteryUnlock.ensureQuality(
        model,
        120,
        current: () => true,
        load: () async => extra,
      ),
      isTrue,
    );
    expect(model.dash!.video!.map((e) => e.id), [120, 80, 64]);
    expect(model.dash!.video![1], same(original));
  });

  test(
    'a failed, missing or lower quality response preserves the playing stream',
    () async {
      final model = _model();
      final original = [...model.dash!.video!];
      for (final load in <Future<List<VideoItem>?> Function()>[
        () async => throw TimeoutException('timeout'),
        () async => null,
        () async => _model(64).dash!.video,
        () async => _model(125).dash!.video,
      ]) {
        expect(
          await MysteryUnlock.ensureQuality(
            model,
            120,
            current: () => true,
            load: load,
          ),
          isFalse,
        );
        expect(model.dash!.video, original);
      }
    },
  );

  test('late responses cannot change an old or replacement playlist', () async {
    for (final replace in [true, false]) {
      final model = _model();
      final original = model.dash!.video!;
      final pending = Completer<List<VideoItem>?>();
      var current = true;
      final request = MysteryUnlock.ensureQuality(
        model,
        120,
        current: () => current,
        load: () => pending.future,
      );
      if (replace) {
        model.dash = _model(125).dash;
      } else {
        current = false;
      }
      pending.complete(_model(120).dash!.video);
      expect(await request, isFalse);
      expect(original.availableVideoQualities, {80, 64});
      expect(model.dash!.video!.availableVideoQualities, isNot(contains(120)));
    }
  });
}

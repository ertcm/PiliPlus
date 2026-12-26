import 'package:PiliPlus/pages/tv/interface_profile.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TvLook.profile = const TvInterfaceProfile();
    TvLook.applyInterface(0);
    TvLook.images = 1;
  });

  test('automatic selection is conservative with unknown values', () {
    for (final device in [
      const TvInterfaceProfile(sdk: 24),
      const TvInterfaceProfile(sdk: 27, memoryMB: 4096),
      const TvInterfaceProfile(sdk: 28, memoryMB: 2048),
      const TvInterfaceProfile(sdk: 35, heapMB: 128),
      const TvInterfaceProfile(lowRam: true),
    ]) {
      expect(device.compact(0), isTrue);
      expect(device.compact(2), isFalse);
      expect(device.limit, isNotEmpty);
    }
    for (final device in [
      const TvInterfaceProfile(),
      const TvInterfaceProfile(memoryMB: -1, heapMB: -1),
      const TvInterfaceProfile(sdk: 28, memoryMB: 3072, heapMB: 256),
    ]) {
      expect(device.compact(0), isFalse);
      expect(device.compact(1), isTrue);
    }
  });

  test('missing or partial device plugin never interrupts startup', () async {
    const channel = MethodChannel('piliplus.tv/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async => {'sdk': 26});
    expect((await TvInterfaceProfile.detect()).compact(0), isFalse);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'sdk': 29,
        'heapMB': 256,
        'memoryMB': 1500,
        'lowRam': false,
      },
    );
    expect((await TvInterfaceProfile.detect()).compact(0), isTrue);
  });

  test('switching modes restores limits without raising a smaller budget', () {
    for (final size in [16, 100]) {
      final cache = ImageCache()..maximumSizeBytes = size << 20;
      final oldCount = cache.maximumSize;
      final budget = TvImageBudget(cache)..apply(compact: true);
      expect(cache.maximumSizeBytes, size.clamp(0, 32) << 20);
      expect(cache.maximumSize, lessThanOrEqualTo(160));
      budget.apply(compact: false);
      expect(cache.maximumSizeBytes, size << 20);
      expect(cache.maximumSize, oldCount);
    }
  });

  test('explicit image preference wins and portable settings round trip', () {
    TvLook.applyInterface(1);
    expect(TvLook.quality(-1), 0);
    expect(TvLook.quality(2), 2);
    TvLook.applyInterface(2);
    expect(TvLook.quality(-1), 1);
    expect(TvLook.quality(0), 0);
    const keys = {'tv.images': -1, 'tv.interfaceMode': 1};
    expect(tvLayoutData(keys), containsPair('tv.images', -1));
    expect(tvLayoutData(keys), containsPair('tv.interfaceMode', 1));
    expect(
      tvLayoutData({'tv.interfaceMode': 100}),
      isNot(contains('tv.interfaceMode')),
    );
  });

  testWidgets('remote reverse cancels a stale target, compact always snaps', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: 300,
            child: ListView.builder(
              controller: controller,
              itemExtent: 100,
              itemCount: 20,
              itemBuilder: (_, i) => Text('Row $i'),
            ),
          ),
        ),
      ),
    );
    revealRow(controller, 3, 100);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(controller.offset, inExclusiveRange(0, 100));
    revealRow(controller, 0, 100);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    TvLook.applyInterface(1);
    for (int i = 0; i < 20; i++) {
      revealRow(controller, i, 100);
      expect(controller.offset, lessThanOrEqualTo(i * 100));
      expect(controller.offset + 300, greaterThanOrEqualTo(i * 100 + 100));
    }
    expect(controller.offset, 1700);
    revealRow(controller, 0, 100);
    expect(controller.offset, 0);
  });
}

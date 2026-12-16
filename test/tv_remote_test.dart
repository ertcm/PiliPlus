import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'held seek advances without OS repeats and stops on up or reversal',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final taps = <TvKey>[], repeats = <TvKey>[];
      var ends = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Remote(
            onKey: taps.add,
            onRepeat: repeats.add,
            onRelease: () {
              ends++;
            },
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      const right = LogicalKeyboardKey.arrowRight,
          left = LogicalKeyboardKey.arrowLeft;
      await tester.sendKeyDownEvent(right);
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, [TvKey.right]);
      expect(repeats, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      expect(repeats, List.filled(6, TvKey.right));
      await tester.sendKeyRepeatEvent(right);
      expect(repeats.length, 6);
      await tester.sendKeyDownEvent(left);
      expect(ends, 1);
      await tester.sendKeyUpEvent(right);
      await tester.pump(const Duration(milliseconds: 450));
      expect(repeats.last, TvKey.left);
      await tester.sendKeyUpEvent(left);
      await tester.pump(const Duration(seconds: 2));
      expect(ends, 2);
      expect(repeats.length, 7);
      await tester.sendKeyEvent(right);
      expect(taps, [TvKey.right, TvKey.left, TvKey.right]);
      expect(ends, 3);
      await tester.pump(const Duration(seconds: 1));
      expect(repeats.length, 7);
    },
  );

  test('featured layout leaves enough room for complete text lines', () {
    for (final size in [const Size(1024, 576), const Size(1092, 504)]) {
      for (final columns in [3, 4, 5]) {
        final width = (size.width - 107 - 16 - 17 * (columns - 1)) / columns;
        final fit = tvShowcaseFit(size.height - 68, width);
        final text = fit.lines == 0
            ? 0
            : 9 + fit.lines * 19 + (fit.author ? 21 : 0);
        expect(
          68 + fit.height + 56 + width * 9 / 16 + text,
          lessThanOrEqualTo(size.height),
        );
        if (columns == 4) expect(fit.lines, greaterThan(0));
      }
    }
  });

  testWidgets('TV focus follows theme changes without losing the remote', (
    tester,
  ) async {
    final keys = <TvKey>[];
    Future<Color> render(Color primary) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: ColorScheme.dark(primary: primary)),
          home: Remote(
            onKey: keys.add,
            child: TvBackdrop(
              child: TvStage(
                child: Center(
                  child: TvButton(
                    '播放',
                    focused: true,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      final button = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byType(TvButton),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return (button.decoration! as BoxDecoration).color!;
    }

    final pink = await render(const Color(0xffff80ac));
    final mint = await render(const Color(0xff64efcd));
    expect(pink, isNot(mint));
    expect(keys, [TvKey.ok, TvKey.ok]);
    expect(mint.computeLuminance(), greaterThan(ink.computeLuminance()));
  });

  testWidgets('TV stage preserves a readable canvas across display sizes', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [
      Size(640, 360),
      Size(1920, 1080),
      Size(780, 360),
      Size(1280, 720),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        const MaterialApp(
          home: TvStage(child: SizedBox.expand(key: Key('stage'))),
        ),
      );
      await tester.pump();
      final canvas = tester.getSize(find.byKey(const Key('stage')));
      expect(canvas.width, greaterThanOrEqualTo(1023.99));
      expect(canvas.height, greaterThanOrEqualTo(503.99));
      expect(canvas.aspectRatio, closeTo(size.aspectRatio, .001));
    }
  });

  testWidgets('back cancels a pending long press', (tester) async {
    final keys = <TvKey>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Remote(
          onKey: keys.add,
          onHold: () => fail('A dismissed card cannot open a menu'),
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(keys, [TvKey.back]);
  });

  testWidgets('hold opens card actions without starting playback', (
    tester,
  ) async {
    final keys = <TvKey>[];
    var holds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Remote(
          onKey: keys.add,
          onHold: () => holds++,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(holds, 1);
    expect(keys, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(keys, [TvKey.ok]);
  });

  test('TV center, media and keyboard keys use the same actions', () {
    expect(tvKey(LogicalKeyboardKey.select), TvKey.ok);
    expect(tvKey(LogicalKeyboardKey.enter), TvKey.ok);
    expect(tvKey(LogicalKeyboardKey.mediaPlayPause), TvKey.toggle);
    expect(tvKey(LogicalKeyboardKey.mediaFastForward), TvKey.right);
    expect(tvKey(LogicalKeyboardKey.contextMenu), TvKey.menu);
    expect(tvKey(LogicalKeyboardKey.audioVolumeUp), isNull);
  });

  testWidgets(
    'held arrows repeat, held OK fires once, Android back is consumed',
    (tester) async {
      final keys = <TvKey>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Remote(onKey: keys.add, child: const SizedBox.expand()),
        ),
      );
      await tester.pump();
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.enter,
      ]) {
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyRepeatEvent(key);
        await tester.sendKeyUpEvent(key);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(keys, [TvKey.down, TvKey.down, TvKey.ok, TvKey.back]);
    },
  );

  testWidgets('a long picker scrolls to selection and hands focus back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final keys = <TvKey>[];
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Remote(
            onKey: (key) async {
              keys.add(key);
              if (key == TvKey.ok) {
                result = await chooseTv(
                  context,
                  '选集',
                  List.generate(40, (i) => 'Episode $i'),
                  initial: 28,
                );
              }
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Episode 29'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, 29);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(keys, [TvKey.ok, TvKey.left]);
  });
}

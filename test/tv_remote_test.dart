import 'dart:async';

import 'package:PiliPlus/pages/tv/update_page.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('narrow bylines preserve the date beside a long author', (
    tester,
  ) async {
    final stamp = DateTime(2026, 2, 3, 23, 1).millisecondsSinceEpoch ~/ 1000;
    expect(tvPublishedDate(null), isNull);
    expect(tvPublishedDate(0), isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 130,
            child: TvByline('a very long name for a creator', stamp),
          ),
        ),
      ),
    );
    expect(find.text('2026-02-03'), findsOneWidget);
    expect(
      tester.getTopRight(find.text('2026-02-03')).dx,
      lessThanOrEqualTo(465),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'update progress, verified file, failed default install and manual chooser',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final file = Completer<TvVerifiedApk>();
      final attempts = <bool>[];
      late ValueChanged<TvDownloadProgress> report;
      await tester.pumpWidget(
        MaterialApp(
          home: TvUpdatePage(
            title: '更新',
            notes: '新版本',
            online: true,
            abort: () {},
            prepare: (progress, cancelled) {
              report = progress;
              return file.future;
            },
            install: (sha, chooser) async {
              expect(sha, 'verified');
              attempts.add(chooser);
              if (!chooser) {
                throw PlatformException(code: 'INSTALL', message: '启动失败');
              }
              return '已打开';
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      report(const TvDownloadProgress(1048576, 0));
      await tester.pump();
      expect(find.text('已下载 1.0 MB'), findsOneWidget);
      report(const TvDownloadProgress(1048576, 4194304));
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .25,
      );
      report(const TvDownloadProgress(4194304, 4194304, verifying: true));
      await tester.pump();
      expect(find.text('正在校验安装包'), findsOneWidget);
      expect(attempts, isEmpty);
      file.complete((
        path: '/cache/tv-updates/next.apk',
        version: '2+15',
        sha: 'verified',
      ));
      await tester.pumpAndSettle();
      expect(attempts, [false]);
      expect(find.text('/cache/tv-updates/next.apk'), findsOneWidget);
      expect(find.textContaining('启动失败'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(attempts, [false, true]);
      expect(find.text('已打开'), findsOneWidget);
    },
  );

  testWidgets('cancelling an active update prevents a late installer launch', (
    tester,
  ) async {
    final file = Completer<TvVerifiedApk>();
    late bool Function() cancelled;
    var aborted = false, installed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => TvUpdatePage(
                title: '更新',
                notes: '',
                online: true,
                abort: () {
                  aborted = true;
                },
                prepare: (_, check) {
                  cancelled = check;
                  return file.future;
                },
                install: (_, chooser) async {
                  installed = true;
                  return null;
                },
              ),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载安装包'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(aborted, isTrue);
    expect(cancelled(), isTrue);
    file.complete((path: '/x', version: '1', sha: 'test'));
    await tester.pumpAndSettle();
    expect(installed, isFalse);
    expect(find.byType(TvUpdatePage), findsNothing);
  });

  testWidgets('rejected packages never expose an installer', (tester) async {
    var installed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: TvUpdatePage(
          title: '检查',
          notes: '',
          online: false,
          abort: () {},
          prepare: (_, check) async => throw const FormatException('签名不一致'),
          install: (_, chooser) async {
            installed = true;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(installed, isFalse);
    expect(find.text('签名不一致'), findsOneWidget);
    expect(find.text('安装（选择安装器）'), findsNothing);
  });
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
    final before = TvLook.font;
    addTearDown(() => TvLook.font = before);
    for (final font in [.85, 1.0, 1.15]) {
      TvLook.font = font;
      for (final size in [const Size(1024, 576), const Size(1092, 504)]) {
        for (final columns in [3, 4, 5]) {
          final width = (size.width - 107 - 16 - 17 * (columns - 1)) / columns;
          final fit = tvShowcaseFit(size.height - 68, width);
          expect(fit.lines, greaterThanOrEqualTo(1));
          final text = 14 + (fit.lines * 19 + 16) * font;
          expect(
            68 + fit.height + 56 + width * 9 / 16 + text,
            lessThanOrEqualTo(size.height),
          );
          if (columns == 4) expect(fit.lines, greaterThan(0));
        }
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

import 'dart:async';

import 'package:PiliPlus/pages/tv/danmaku_layer.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, showDialog;

void main() {
  const channel = MethodChannel('piliplus.tv/danmaku');
  final calls = <MethodCall>[];
  late DanmakuController<int> controller;
  late TestDefaultBinaryMessenger messenger;
  setUp(() {
    calls.clear();
    messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'create' ? 43 : null;
          });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> open(
    WidgetTester tester, {
    bool visible = true,
    bool covered = false,
    bool controls = false,
    bool buffering = false,
    bool useNative = true,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TickerMode(
          enabled: !covered,
          child: TvSubtitleInsets(
            controls: controls,
            audience: true,
            child: TvDanmakuLayer<int>(
              visible: visible,
              buffering: buffering,
              useNative: useNative,
              option: const DanmakuOption(),
              opacity: .65,
              createdController: (c) => controller = c,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'buffering holds native batches and a play notification cannot unfreeze them',
    (tester) async {
      await open(tester);
      calls.clear();
      await open(tester, buffering: true);
      controller.resume();
      expect(controller.addDanmaku(DanmakuContentItem('next frame')), isTrue);
      await tester.pump();
      expect(calls.map((c) => c.method), ['pause']);
      await open(tester);
      expect(calls.map((c) => c.method), ['pause', 'resume', 'add']);
      expect(calls.last.arguments['items'].single.first, 'next frame');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('buffer refill cannot undo a pause or a covering route', (
    tester,
  ) async {
    await open(tester, buffering: true);
    expect(calls.map((c) => c.method), ['create', 'pause']);
    controller.pause();
    await open(tester);
    await open(tester, buffering: true, covered: true);
    controller.resume();
    await open(tester, covered: true);
    expect(calls.where((c) => c.method == 'resume'), isEmpty);
    await open(tester);
    expect(calls.where((c) => c.method == 'resume'), hasLength(1));
    expect(calls.where((c) => c.method == 'clear'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('canvas freezes existing positions during a long VOD refill', (
    tester,
  ) async {
    await open(tester, useNative: false);
    controller.addDanmaku(DanmakuContentItem('hold'));
    for (int i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final entry = controller.scrollDanmaku.expand((lane) => lane).single;
    final x = entry.xPosition;
    await open(tester, useNative: false, buffering: true);
    controller.resume();
    expect(controller.isRunning(), isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(entry.xPosition, x);
    await open(tester, useNative: false);
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.isRunning(), isTrue);
    expect(controller.scrollDanmaku.expand((lane) => lane).single, same(entry));
    expect(entry.xPosition, inInclusiveRange(x - 12.0, x));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'changing renderer retires the old surface and keeps the controller',
    (tester) async {
      await open(tester);
      final original = controller;
      controller.addDanmaku(DanmakuContentItem('old native batch'));
      await tester.pump();
      await open(tester, useNative: false);
      expect(controller, same(original));
      expect(find.byType(Texture), findsNothing);
      expect(calls.last.method, 'dispose');
      controller.addDanmaku(DanmakuContentItem('new canvas batch'));
      await tester.pump();
      expect(
        controller.scrollDanmaku.expand((lane) => lane).single.content.text,
        'new canvas batch',
      );
      await open(tester);
      expect(controller, same(original));
      expect(controller.scrollDanmaku.expand((lane) => lane), isEmpty);
      expect(find.byType(Texture), findsOneWidget);
      expect(calls.where((call) => call.method == 'create'), hasLength(2));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'renderer disabled while creating cannot attach a late texture',
    (tester) async {
      final id = Completer<int>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'create') return id.future;
        return null;
      });
      await open(tester);
      controller.addDanmaku(DanmakuContentItem('stale'));
      await open(tester, useNative: false);
      id.complete(100);
      await tester.pump();
      await tester.pump();
      expect(find.byType(Texture), findsNothing);
      expect(calls.map((e) => e.method), ['create', 'dispose']);
      expect(calls.last.arguments['id'], 100);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'zero size detaches the direct overlay without losing its tracks',
    (tester) async {
      final empty = ValueNotifier(false);
      addTearDown(empty.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: empty,
            builder: (context, collapsed, child) => Center(
              child: SizedBox(
                width: collapsed ? 0 : 800,
                height: collapsed ? 0 : 600,
                child: child,
              ),
            ),
            child: TvSubtitleInsets(
              controls: false,
              audience: false,
              child: TvDanmakuLayer<int>(
                visible: true,
                useNative: true,
                option: const DanmakuOption(),
                createdController: (c) => controller = c,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final original = controller;
      final height = calls.single.arguments['directHeight'];
      expect(height, greaterThan(0));
      empty.value = true;
      await tester.pumpAndSettle();
      expect(find.byType(Texture), findsNothing);
      expect(
        calls
            .lastWhere((e) => e.method == 'configure')
            .arguments['directHeight'],
        0,
      );
      expect(calls.where((e) => e.method == 'pause'), hasLength(1));
      expect(controller.addDanmaku(DanmakuContentItem('invisible')), isFalse);
      empty.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(Texture), findsOneWidget);
      expect(controller, same(original));
      expect(
        calls
            .lastWhere((e) => e.method == 'configure')
            .arguments['directHeight'],
        height,
      );
      expect(calls.last.method, 'resume');
      expect(calls.map((e) => e.method), isNot(contains('dispose')));
      expect(calls.map((e) => e.method), isNot(contains('clear')));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'fullscreen HUD toggles preserve the direct surface and track geometry',
    (tester) async {
      final controls = ValueNotifier(false);
      final panel = ValueNotifier((preview: false, width: 0.0));
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: controls,
            builder: (_, value, child) =>
                ValueListenableBuilder<({bool preview, double width})>(
                  valueListenable: panel,
                  builder: (_, state, layer) => TvSubtitleInsets(
                    controls: value,
                    audience: true,
                    preview: state.preview,
                    panelWidth: state.width,
                    child: layer!,
                  ),
                  child: child,
                ),
            child: TvDanmakuLayer<int>(
              useNative: true,
              visible: true,
              option: const DanmakuOption(area: .5),
              opacity: .73,
              createdController: (c) => controller = c,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final original = controller;
      final config = calls.first.arguments;
      expect(config['directHeight'], greaterThan(0));
      expect(config['opacity'], .73);
      expect(config.containsKey('dimTop'), isFalse);
      expect(config.containsKey('dimBottom'), isFalse);
      for (final show in [true, false, true, false, true]) {
        final before = calls.length;
        controls.value = show;
        await tester.pumpAndSettle();
        expect(calls.skip(before).single.method, 'hud');
        expect(calls.last.arguments, {'id': 43, 'visible': show});
      }
      final beforePreview = calls.length;
      panel.value = (preview: true, width: 0.0);
      await tester.pumpAndSettle();
      expect(calls, hasLength(beforePreview));
      panel.value = (preview: false, width: 320.0);
      await tester.pumpAndSettle();
      expect(calls.last.method, 'panel');
      expect(calls.last.arguments['fraction'], closeTo(320 / 1024, .0001));
      final dialog = showDialog<void>(
        context: tester.element(find.byType(Texture)),
        builder: (_) => const SizedBox(),
      );
      await tester.pumpAndSettle();
      expect(calls, hasLength(beforePreview + 1));
      Navigator.of(tester.element(find.byType(Texture))).pop();
      await tester.pumpAndSettle();
      await dialog;
      panel.value = (preview: false, width: 0.0);
      await tester.pumpAndSettle();
      expect(calls.skip(beforePreview).map((e) => e.method), [
        'panel',
        'panel',
      ]);
      expect(calls.last.arguments['fraction'], 0);
      expect(controller, same(original));
      expect(calls.map((m) => m.method), isNot(contains('clear')));
      await tester.pumpWidget(const SizedBox());
      controls.dispose();
      panel.dispose();
    },
  );

  testWidgets(
    'control bar never masks or reconfigures native tracks',
    (tester) async {
      await open(tester);
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 43);
      expect(calls.single.arguments['opacity'], .65);
      expect(calls.single.arguments.containsKey('masks'), isFalse);
      await open(tester, controls: true);
      expect(calls.map((c) => c.method), ['create', 'hud']);
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 43);
      controller.addDanmaku(DanmakuContentItem('first', extra: 9910));
      controller.addDanmaku(
        DanmakuContentItem(
          'second',
          type: DanmakuItemType.bottom,
          selfSend: true,
          count: 4,
          isColorful: true,
        ),
      );
      await tester.pump();
      expect(calls.last.method, 'add');
      expect(calls.last.arguments['items'], [
        ['first', 0xFFFFFFFF, 0, false, false, 0],
        ['second', 0xFFFFFFFF, 2, true, true, 4],
      ]);
      expect(controller.scrollDanmaku.expand((lane) => lane), isEmpty);
      controller.updateOption(
        controller.option.copyWith(
          fontSize: 24,
          lineHeight: 1.5,
          duration: 3.5,
          hideTop: true,
        ),
      );
      await tester.pump();
      expect(calls.last.method, 'configure');
      expect(calls.last.arguments['font'], 24);
      expect(calls.last.arguments['duration'], 3500);
      expect(calls.last.arguments['hideTop'], isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(calls.map((c) => c.method), ['create', 'hud', 'add', 'configure']);
      expect(calls.last.arguments['opacity'], .65);
      await tester.pumpWidget(const SizedBox());
      expect(calls.last.method, 'dispose');
    },
  );

  testWidgets('late HUD reporting failure cannot drop the texture', (
    tester,
  ) async {
    final id = Completer<int>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'create') return id.future;
      if (call.method == 'hud') throw PlatformException(code: 'unsupported');
      return null;
    });
    await open(tester);
    await open(tester, controls: true);
    id.complete(67);
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['create', 'hud']);
    expect(calls.last.arguments, {'id': 67, 'visible': true});
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 67);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'seek cancels unflushed items, covered routes and player pause compose',
    (tester) async {
      await open(tester);
      controller.addDanmaku(DanmakuContentItem('before seek'));
      controller.clear();
      await tester.pump();
      await open(tester, covered: true);
      controller.pause();
      await open(tester);
      expect(controller.addDanmaku(DanmakuContentItem('paused')), isFalse);
      controller.resume();
      await open(tester, visible: false);
      expect(find.byType(Texture), findsNothing);
      expect(calls.map((e) => e.method), [
        'create',
        'clear',
        'pause',
        'resume',
        'clear',
        'dispose',
      ]);
    },
  );

  testWidgets(
    'a pause between enqueue and creation does not drop the native batch',
    (tester) async {
      final id = Completer<int>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'create') return id.future;
        return null;
      });
      await open(tester);
      controller.addDanmaku(DanmakuContentItem('before pause'));
      controller.pause();
      id.complete(54);
      await tester.pump();
      expect(calls.map((e) => e.method), ['create', 'pause']);
      controller.addDanmaku(DanmakuContentItem('my reply', selfSend: true));
      await tester.pump();
      expect(calls.last.arguments['items'].single.first, 'my reply');
      await open(tester, covered: true);
      controller.resume();
      await tester.pump();
      expect(calls.where((e) => e.method == 'add'), hasLength(1));
      await open(tester);
      expect(calls.map((e) => e.method), [
        'create',
        'pause',
        'add',
        'resume',
        'add',
      ]);
      expect(calls.last.arguments['items'].single.first, 'before pause');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'covered canvas does not replay elapsed background time or stale items',
    (tester) async {
      await open(tester, useNative: false);
      controller.addDanmaku(DanmakuContentItem('already visible'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final entry = controller.scrollDanmaku.expand((lane) => lane).single;
      final x = entry.xPosition;
      await open(tester, useNative: false, covered: true);
      expect(controller.isRunning(), isFalse);
      expect(controller.addDanmaku(DanmakuContentItem('covered')), isFalse);
      await tester.pump(const Duration(seconds: 45));
      await open(tester, useNative: false);
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.isRunning(), isTrue);
      expect(
        controller.scrollDanmaku.expand((lane) => lane).single,
        same(entry),
      );
      expect(entry.xPosition, inInclusiveRange(x - 12.0, x));
      controller.pause();
      await open(tester, useNative: false, covered: true);
      await open(tester, useNative: false);
      expect(controller.isRunning(), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'resume before creation keeps pending items in the native queue',
    (tester) async {
      final id = Completer<int>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'create') return id.future;
        return null;
      });
      await open(tester);
      controller.addDanmaku(DanmakuContentItem('pending'));
      controller.pause();
      controller.resume();
      await tester.pump();
      expect(controller.scrollDanmaku.expand((lane) => lane), isEmpty);
      id.complete(41);
      await tester.pump();
      expect(calls.map((e) => e.method), ['create', 'add']);
      expect(calls.last.arguments['items'].single.first, 'pending');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'texture arriving after navigation is released without attaching',
    (tester) async {
      final id = Completer<int>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'create') return id.future;
        return null;
      });
      await open(tester);
      controller.addDanmaku(DanmakuContentItem('old route'));
      await tester.pumpWidget(const SizedBox());
      id.complete(41);
      await tester.pump();
      expect(calls.map((e) => e.method), ['create', 'dispose']);
      expect(calls.last.arguments['id'], 41);
    },
  );

  testWidgets(
    'failure events are isolated to the matching player texture',
    (tester) async {
      await open(tester);
      Future<void> fail(int id) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('failed', id)),
          null,
        );
        await tester.pump();
      }

      await fail(101);
      expect(find.byType(Texture), findsOneWidget);
      await fail(43);
      expect(find.byType(Texture), findsNothing);
      controller.addDanmaku(DanmakuContentItem('after failure'));
      await tester.pump();
      expect(
        controller.scrollDanmaku.expand((lane) => lane).single.content.text,
        'after failure',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'unavailable native renderer falls back to Flutter on the same route',
    (tester) async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'unsupported'),
      );
      await open(tester);
      controller.addDanmaku(DanmakuContentItem('fallback'));
      await tester.pump();
      expect(find.byType(Texture), findsNothing);
      expect(
        controller.scrollDanmaku.expand((lane) => lane).single.content.text,
        'fallback',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}

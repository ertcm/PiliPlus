import 'dart:async';

import 'package:PiliPlus/pages/tv/danmaku_layer.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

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
              useNative: true,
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
    'fullscreen output handoff preserves track geometry with controls visible',
    (tester) async {
      final controls = ValueNotifier(false);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: controls,
            builder: (_, value, child) => TvSubtitleInsets(
              controls: value,
              audience: true,
              child: child!,
            ),
            child: TvDanmakuLayer<int>(
              useNative: true,
              visible: true,
              option: const DanmakuOption(area: .5),
              createdController: (c) => controller = c,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final original = controller;
      final config = calls.first.arguments;
      expect(config['directHeight'], greaterThan(0));
      controls.value = true;
      await tester.pumpAndSettle();
      expect(calls.last.method, 'configure');
      expect(calls.last.arguments['directHeight'], 0);
      for (final key in ['rows', 'height', 'width', 'row']) {
        expect(calls.last.arguments[key], config[key]);
      }
      controls.value = false;
      await tester.pumpAndSettle();
      expect(calls.last.arguments['directHeight'], config['directHeight']);
      expect(controller, same(original));
      expect(calls.map((m) => m.method), isNot(contains('clear')));
      await tester.pumpWidget(const SizedBox());
      controls.dispose();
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
      expect(calls, hasLength(1));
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
      expect(calls, hasLength(3));
      await tester.pumpWidget(const SizedBox());
      expect(calls.last.method, 'dispose');
    },
  );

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

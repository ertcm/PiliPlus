import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/buffering.dart';
import 'package:PiliPlus/pages/tv/color_wheel.dart';
import 'package:PiliPlus/pages/tv/comment_card.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart';
import 'package:PiliPlus/pages/tv/emotes.dart';
import 'package:PiliPlus/pages/tv/comment_logic.dart';
import 'package:PiliPlus/pages/tv/danmaku_panel.dart';
import 'package:PiliPlus/pages/tv/detail_view.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/playback_corners.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const up = LogicalKeyboardKey.arrowUp;
const down = LogicalKeyboardKey.arrowDown;
const left = LogicalKeyboardKey.arrowLeft;
const right = LogicalKeyboardKey.arrowRight;
const ok = LogicalKeyboardKey.select;
const menu = LogicalKeyboardKey.contextMenu;
const photo = 'https://i0.hdslb.com/bfs/new_dyn/a.jpg';

class _FailedImage extends ImageProvider<_FailedImage> {
  @override
  Future<_FailedImage> obtainKey(ImageConfiguration configuration) async =>
      this;

  @override
  ImageStreamCompleter loadImage(
    _FailedImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(StateError('unavailable image')),
  );
}

Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, [
  int times = 1,
]) async {
  for (int i = 0; i < times; ++i) {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
  }
}

Widget app(Widget widget) => MaterialApp(home: Scaffold(body: widget));
void wide(WidgetTester tester, {double width = 1024, double height = 504}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  final pixels = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAABmJLR0QA/wD/AP+gvaeTAAAACXBIWXMAAAsTAAALEwEAmpwYAAAAB3RJTUUH5gMQFwcdLl4wmwAAAAtJREFUCNdjYAACAAAFAAHiJgWbAAAAAElFTkSuQmCC',
  );
  setUp(() {
    TvCover.cached = (_) => MemoryImage(pixels);
  });
  tearDown(() {
    TvCover.cached = null;
    TvLook.mode = 0;
    TvLook.font = TvLook.scale = 1;
  });

  testWidgets('the rail swaps between the mark and a cached account photo', (
    tester,
  ) async {
    var taps = 0;
    Widget rail(String? face) =>
        app(TvRailIdentity(face: face, onTap: () => taps++));
    await tester.pumpWidget(rail(null));
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(rail(photo));
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byType(TvRailIdentity));
    expect(taps, 1);
    await tester.pumpWidget(rail(null));
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('detail resume tracks the chosen part and ignores other videos', () {
    final watch = TvDetailProgress('BV1')
      ..record('BV1', 20, 4300, 50000)
      ..record('BV1', 24, 10001, 25000)
      ..record('BV2', 100, 3100, 50000)
      ..record('BV1', 20, 0, 50000);
    expect(watch.current, 24);
    expect(watch.position(24), 10001);
    expect(watch.position(20), 4300);
    expect(watch.position(100), isNull);
    watch.record('BV1', 24, 24400, 25000);
    expect(watch.position(24), 0);
  });

  test('expanded control bar preserves saved IDs and shortcuts', () {
    expect(tvControlOrder(null).last, 10);
    expect(tvControlOrder(null).take(4), [0, 12, 13, 1]);
    expect(tvControlOrder([13, 0, 12, 10]), [13, 0, 12, 10]);
    expect(tvControlOrder(null), contains(11));
    expect(tvControlOrder([4, 10, 0]), [4, 10, 0]);
    expect(tvControlOrder([11, 2]), [11, 2, 0, 10]);
    expect(tvLayoutData({'tv.key.1': 16, 'tv.key.3': 17, 'tv.down': 11}), {
      'tv.key.1': 16,
      'tv.down': 11,
    });
  });

  test('pictures normalize and retain original or signed fallback URL', () {
    expect(tvMediaUrl(' //i0.hdslb.com/bfs/new_dyn/a.jpg '), photo);
    expect(tvMediaUrl('i0.hdslb.com/bfs/new_dyn/a.jpg'), photo);
    expect(tvMediaUrl(photo.replaceFirst('https:', 'http:')), photo);
    expect(tvMediaUrl('data:image/png,abc'), isNull);
    expect(tvMediaUrl('ftp://not-a-photo'), isNull);
    expect(tvMediaUrl('https://user@i0.hdslb.com/pic'), isNull);
    final sources = tvPictureSources(
      '$photo@120w_120h_1c.webp',
      thumbnail: false,
    );
    expect(sources.first, '$photo@1600w_85q.webp');
    expect(sources, contains(photo));
    expect(tvPictureSources(photo, thumbnail: true), [
      '$photo@240w_240h_1c.webp',
      photo,
    ]);
    const signed = '$photo?sign=f%2Fx';
    expect(tvPictureSources(signed, thumbnail: true), [signed]);
    expect(tvPictureSources('https://other.test/p.jpg', thumbnail: false), [
      'https://other.test/p.jpg',
    ]);
  });

  testWidgets('cached covers keep their image across focus rebuilds', (
    tester,
  ) async {
    wide(tester);
    Widget cards(bool focused, String src) => app(
      Row(
        children: [
          Expanded(
            child: AnimatedScale(
              scale: focused ? 1.04 : 1,
              duration: const Duration(milliseconds: 110),
              child: TvCover(src),
            ),
          ),
          Expanded(child: TvCover(src)),
        ],
      ),
    );
    await tester.pumpWidget(cards(false, photo));
    final provider = tester.widget<Image>(find.byType(Image).last).image;
    await tester.runAsync(() async {
      await precacheImage(provider, tester.element(find.byType(Image).last));
    });
    await tester.pump();
    expect(find.byType(RawImage), findsNWidgets(2));
    final original = tester.widget<RawImage>(find.byType(RawImage).last).image;
    expect(original, isNotNull);
    for (int i = 0; i < 10; ++i) {
      await tester.pumpWidget(cards(i.isEven, photo));
      expect(
        tester.widget<RawImage>(find.byType(RawImage).last).image,
        same(original),
      );
      expect(
        find.descendant(
          of: find.byType(TvCover),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  });

  testWidgets(
    'brief buffering is hidden and a longer wait never collapses into a dot',
    (tester) async {
      wide(tester);
      Future<void> busy(bool value) =>
          tester.pumpWidget(app(TvBuffering(busy: value)));
      await busy(true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await busy(false);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await busy(true);
      await tester.pump(const Duration(milliseconds: 185));
      final ring = find
          .descendant(
            of: find.byType(TvBuffering),
            matching: find.byType(RotationTransition),
          )
          .first;
      final rotation = tester.widget<RotationTransition>(ring).turns;
      for (int i = 0; i < 9; ++i) {
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          tester
              .widget<CircularProgressIndicator>(
                find.byType(CircularProgressIndicator),
              )
              .value,
          .72,
        );
      }
      expect(rotation.value, greaterThan(.5));
      await busy(false);
      await tester.pump(const Duration(milliseconds: 40));
      await busy(true);
      expect(
        tester.widget<RotationTransition>(ring).turns,
        same(rotation),
      );
      await busy(false);
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await busy(true);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'audience skips hidden intervals, catches up once on resume and ignores late video replies',
    (tester) async {
      int calls = 0;
      final delayed = Completer<String?>();
      Widget screen(int cid) => app(
        TvVideoAudience(
          key: ValueKey(cid),
          load: () async {
            calls++;
            if (cid == 2) return delayed.future;
            if (cid == 4) throw StateError('offline');
            return 'audience $calls';
          },
        ),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(screen(1));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('audience 1'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump(const Duration(minutes: 3));
      expect(calls, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.text('audience 2'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(calls, 2);
      final ctx = tester.element(find.byType(TvVideoAudience));
      unawaited(
        showDialog<void>(context: ctx, builder: (_) => const Text('menu')),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 46));
      expect(calls, 2);
      Navigator.of(ctx).pop();
      await tester.pumpAndSettle();
      expect(calls, 3);
      await tester.pumpWidget(screen(2));
      await tester.pump(const Duration(seconds: 50));
      expect(calls, 4);
      await tester.pumpWidget(screen(3));
      await tester.pump();
      delayed.complete('wrong episode');
      await tester.pump();
      expect(find.text('wrong episode'), findsNothing);
      expect(find.text('audience 5'), findsOneWidget);
      await tester.pumpWidget(screen(4));
      await tester.pump();
      expect(find.byType(Text), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'audience and clock stay at opposite corners with and without controls',
    (tester) async {
      wide(tester);
      const text = '125 人正在看';
      for (final controls in [false, true, false]) {
        await tester.pumpWidget(
          app(
            TvPlaybackCorners(
              audience: const Text(text),
              clock: true,
              controls: controls,
              timeline: true,
            ),
          ),
        );
        final clock = find.textContaining(RegExp(r'^\d\d:\d\d$'));
        expect(tester.getTopLeft(find.text(text)).dx, lessThan(30));
        expect(tester.getBottomLeft(find.text(text)).dy, greaterThan(474));
        expect(tester.getTopRight(clock).dx, greaterThan(990));
        expect(tester.getTopRight(clock).dy, lessThan(20));
        final style = DefaultTextStyle.of(tester.element(find.text(text)))
            .style;
        expect(style.fontSize, 12);
        expect(style.backgroundColor, isNull);
      }
      await tester.pumpWidget(
        app(
          const TvPlaybackCorners(
            clock: false,
            controls: false,
            timeline: false,
          ),
        ),
      );
      expect(find.byType(Text), findsNothing);
    },
  );

  testWidgets(
    'DM controls change immediately, respect bounds and reset one item',
    (tester) async {
      wide(tester);
      TvLook.font = 1.15;
      final changes = <String>[];
      int area = 95, height = 14;
      bool blocked = false;
      final controls = [
        TvDmControl(
          '显示区域',
          area,
          10,
          100,
          100,
          (v) => area = v,
          unit: '%',
          step: 5,
        ),
        TvDmControl('行高', height, 10, 30, 12, (v) => height = v, divisor: 10),
        TvDmControl.flag('屏蔽滚动弹幕', blocked, (v) => blocked = v),
        for (int i = 0; i < 14; i++) TvDmControl.flag('第$i项', false, (_) {}),
      ];
      await tester.pumpWidget(
        app(
          TvDanmakuPanel(
            controls: controls,
            global: false,
            onChanged: (c) => changes.add(c.title),
          ),
        ),
      );
      await tester.pump();
      await press(tester, right, 2);
      expect(area, 100);
      expect(changes, ['显示区域']);
      await press(tester, down);
      await press(tester, right);
      expect(height, 15);
      expect(controls[1].label, '1.5');
      await press(tester, menu);
      expect(height, 12);
      await press(tester, down);
      await press(tester, ok);
      expect(blocked, isTrue);
      await press(tester, down, 14);
      expect(find.text('第13项'), findsOneWidget);
      expect(find.text('仅本次播放'), findsOneWidget);
    },
  );

  test('panning cannot move a vertical photo into its side gutters', () {
    const view = Size(1200, 600), portrait = Size(600, 1000);
    expect(
      tvPhotoOffset(view, portrait, 2, Alignment.centerRight),
      Offset.zero,
    );
    expect(
      tvPhotoOffset(view, portrait, 4, Alignment.centerRight),
      const Offset(-120, 0),
    );
    expect(
      tvPhotoOffset(view, portrait, 2, Alignment.topLeft),
      const Offset(0, 300),
    );
    expect(
      tvPhotoOffset(view, const Size(3600, 600), 2, Alignment.bottomCenter),
      Offset.zero,
    );
  });

  test('wheel positions preserve hue and clamp saturation', () {
    const start = HSVColor.fromAHSV(1, 205, .72, .62);
    final point = tvWheelPoint(start);
    expect(tvWheelColor(point, start).hue, closeTo(205, .001));
    expect(tvWheelColor(Offset.zero, start).hue, 205);
    expect(tvWheelColor(const Offset(5, 6), start).saturation, 1);
    expect(tvWheelColor(const Offset(0, -1), start).hue, closeTo(270, .001));
    expect((point.distance - .72).abs(), lessThan(math.pow(10, -5)));
    expect(tvColorHex(const Color(0xffff7299)), '#FF7299');
  });

  testWidgets(
    'remote adjusts hue, precision, brightness, applies and cancels',
    (tester) async {
      wide(tester);
      TvLook.font = 1.15;
      int? answer;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answer = await showDialog<int>(
                  context: context,
                  builder: (_) => TvColorWheel(
                    initial: const Color(0xffff7299),
                    input: (_, _) async => const Color(0xffabcdef),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('#FF7299'), findsOneWidget);
      await press(tester, up);
      expect(find.text('#FF7299'), findsNothing);
      await press(tester, menu);
      expect(find.text('精细调整'), findsOneWidget);
      await press(tester, right);
      await press(tester, ok);
      await press(tester, left);
      final expected = tester
          .widget<Text>(find.textContaining(RegExp(r'^#[0-9A-F]{6}$')))
          .data;
      expect(expected, isNot('#FF7299'));
      await press(tester, ok, 2);
      await tester.pumpAndSettle();
      expect(tvColorHex(Color(answer!)), expected);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await press(tester, down);
      await press(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(answer, isNull);
    },
  );

  testWidgets('comment gallery retries the original when previews fail', (
    tester,
  ) async {
    wide(tester);
    bool available = false;
    final requests = <String>[];
    TvCover.cached = (src) {
      requests.add(src);
      return available && src == photo ? MemoryImage(pixels) : _FailedImage();
    };
    await tester.pumpWidget(app(TvGallery(urls: const [photo])));
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(requests, containsAllInOrder(['$photo@1600w_85q.webp', photo]));
    expect(find.textContaining('图片加载失败'), findsOneWidget);
    available = true;
    requests.clear();
    await press(tester, menu);
    await tester.pump();
    expect(requests, containsAllInOrder(['$photo@1600w_85q.webp', photo]));
    final original = find.byType(Image).last;
    final provider = tester.widget<Image>(original).image;
    await tester.runAsync(() async {
      await precacheImage(provider, tester.element(original));
    });
    await tester.pump();
    expect(find.textContaining('图片加载失败'), findsNothing);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gallery switches photos, pans and resets before leaving', (
    tester,
  ) async {
    wide(tester);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showTvPictures(context, [photo, '$photo@120w_120h_1c.webp']),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('1 / 2'), findsOneWidget);
    await press(tester, right);
    await press(tester, ok);
    expect(find.textContaining('2×'), findsOneWidget);
    await press(tester, left);
    expect(find.textContaining('2 / 2'), findsOneWidget);
    await press(tester, ok);
    expect(find.textContaining('4×'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.textContaining('切换图片'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TvGallery), findsNothing);
  });

  test(
    'reply emotes keep original animated sources and ignore invalid fields',
    () {
      final entries = tvReplyEmotes({
        '[doge]': {
          'url': photo,
          'webp_url': '//i0.hdslb.com/a.webp',
          'gif_url': 'http://i0.hdslb.com/b.gif',
          'meta': {'size': 2},
        },
        '[bad]': {'url': 'file:///test'},
        '': {'url': photo},
        'bad': false,
      });
      expect(entries.keys, ['[doge]']);
      expect(entries.values.single.sources, [
        'https://i0.hdslb.com/a.webp',
        'https://i0.hdslb.com/b.gif',
        photo,
      ]);
      expect(entries.values.single.large, isTrue);
      final input = TvDraftController('[doge]你好[doge]🙂', entries);
      expect(input.text.characters.length, 5);
      expect(input.decode(input.text.substring(1)), '你好[doge]🙂');
      input.dispose();
    },
  );

  testWidgets(
    'TV remote changes packs, enters a partial row, inserts and previews the raw emote',
    (tester) async {
      wide(tester);
      TvCover.cached = (_) => MemoryImage(pixels);
      final item = TvEmote('[doge]', [photo]);
      final last = TvEmote('[星星]', [photo]);
      final packs = [
        TvEmotePack('默认', item, [item]),
        TvEmotePack('第二包', item, [...List.filled(8, item), last]),
      ];
      String? result;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await showDialog<String>(
                  context: ctx,
                  builder: (_) => TvDraft(
                    title: '评论',
                    initial: '你好',
                    limit: 20,
                    emotes: {last.text: last},
                    insert: (context, _) async {
                      final picked = await showDialog<(int, TvEmote)>(
                        context: context,
                        builder: (_) => TvEmotePicker(packs),
                      );
                      return picked?.$2.text;
                    },
                  ),
                );
              },
              child: const Text('开始'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('开始'));
      await tester.pumpAndSettle();
      await press(tester, down);
      await press(tester, ok);
      // The draft underneath displays a progress indicator until the
      // picker returns. Wait for the dialog transition, not for all tickers.
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(TvEmotePicker), findsOneWidget);
      for (final k in [left, down, right, right, down, ok]) {
        await press(tester, k);
      }
      await tester.pumpAndSettle();
      expect(find.byType(TvEmotePicker), findsNothing);
      expect(find.byType(TvEmoteImage), findsOneWidget);
      expect(result, isNull);
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      expect(result, '你好[星星]');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'inline emotes on parent and child survive likes and larger text',
    (tester) async {
      wide(tester);
      TvLook.font = 1.15;
      TvCover.cached = (_) => MemoryImage(pixels);
      final map = tvReplyEmotes({
        '[赞]': {'url': photo},
      });
      final child = TvComment(
        id: 2,
        root: 1,
        author: 9,
        name: '用户',
        text: '[赞]',
        emotes: map,
      );
      final item = TvComment(
        id: 1,
        root: 0,
        author: 1,
        name: '作者',
        text: '[赞][赞] ${"评论" * 30}',
        emotes: map,
        previews: [child],
      );
      await tester.pumpWidget(
        app(
          TvStage(
            child: Center(
              child: SizedBox(
                width: 500,
                height: TvCommentCard.extent,
                child: TvCommentCard(
                  item: item.withLike(true),
                  focused: true,
                  owner: false,
                  up: true,
                  time: '刚刚',
                  onOpen: null,
                  onPhoto: null,
                  onThread: null,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(TvEmoteImage), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'photo, child reply and pinned long comment fit all TV font sizes',
    (tester) async {
      wide(tester);
      int taps = 0;
      final entry = TvComment(
        id: 1,
        root: 0,
        author: 4,
        name: '名称' * 18,
        text: '图片和回复' * 40,
        pinned: true,
        likes: 238412,
        children: 17,
        upLiked: true,
        pictures: const [photo, photo],
        previews: const [
          TvComment(id: 2, root: 1, author: 8, name: '第二位', text: '楼中楼内容'),
        ],
      );
      expect(entry.withLike(true).pictures, entry.pictures);
      expect(entry.withDislike(true).upLiked, isTrue);
      for (final size in [.85, 1.0, 1.15]) {
        TvLook.font = size;
        await tester.pumpWidget(
          app(
            TvStage(
              child: Center(
                child: SizedBox(
                  width: 505,
                  height: TvCommentCard.extent,
                  child: TvCommentCard(
                    item: entry,
                    focused: true,
                    owner: false,
                    up: true,
                    time: '10 分钟前',
                    onOpen: () {},
                    onPhoto: () => taps++,
                    onThread: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.textContaining('楼中楼内容'), findsOneWidget);
        expect(find.byType(TvPicture), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(TvPicture));
      }
      expect(taps, 3);
    },
  );

  for (final width in [1024.0, 1366.0]) {
    testWidgets(
      'detail navigation at $width keeps sections, cursor, and related grid',
      (tester) async {
        wide(tester, width: width, height: width == 1024 ? 576 : 632);
        TvLook.font = 1.15;
        TvLook.scale = 1.1;
        TvLook.mode = width == 1024 ? 1 : 2;
        final events = <(TvDetailOp, int)>[];
        Widget screen({bool ready = true}) => app(
          TvDetailView(
            title: '这是一个很长的视频标题' * 12,
            metadata: '100.2万 播放    ·    6666 弹幕    ·    2026-03-04    ·    BV1XXXXXXXXX',
            description: '这是视频简介。' * 40,
            author: 'UP 账号' * 10,
            canOpenAuthor: true,
            canFollow: true,
            followed: false,
            buttons: const [
              (
                op: TvDetailOp.play,
                title: '继续播放',
                icon: Icons.play_arrow,
                active: false,
              ),
              (
                op: TvDetailOp.comments,
                title: '评论 12.8万',
                icon: Icons.comment,
                active: false,
              ),
              (
                op: TvDetailOp.like,
                title: '点赞 125.8万',
                icon: Icons.favorite,
                active: true,
              ),
              (
                op: TvDetailOp.coin,
                title: '投币 88.9万',
                icon: Icons.monetization_on,
                active: false,
              ),
              (
                op: TvDetailOp.favorite,
                title: '收藏 100.3万',
                icon: Icons.star,
                active: true,
              ),
              (
                op: TvDetailOp.later,
                title: '稍后再看',
                icon: Icons.watch_later,
                active: false,
              ),
              (
                op: TvDetailOp.more,
                title: '更多',
                icon: Icons.more_horiz,
                active: false,
              ),
            ],
            progress: .36,
            badge: '充电专属',
            duration: '1:56:34',
            tags: ready ? List.generate(15, (i) => '这是较长的标签 $i') : [],
            parts: ready
                ? List.generate(
                    12,
                    (i) => (title: '长标题' * 8, note: 'P${i + 1}'),
                  )
                : [],
            part: 9,
            seasonName: '合集名称' * 20,
            episodes: ready
                ? List.generate(42, (i) => (title: '合集视频 $i', note: '00:45'))
                : [],
            episode: 37,
            related: List.generate(
              18,
              (i) => (
                title: '相关视频 $i',
                note: 'UP 主',
                duration: '09:50',
                cover: null,
                badge: null,
              ),
            ),
            activate: (op, index) => events.add((op, index)),
          ),
        );
        await tester.pumpWidget(screen(ready: false));
        await tester.pump();
        await press(tester, ok);
        expect(events.last, (TvDetailOp.play, 0));
        await press(tester, right);
        await tester.pumpWidget(screen());
        await press(tester, ok);
        expect(events.last, (TvDetailOp.comments, 1));
        await press(tester, up);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.intro, 0));
        await press(tester, up, 2);
        await press(tester, right);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.follow, 1));
        await press(tester, down, 3);
        await press(tester, right, 12);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.tag, 12));
        await press(tester, down);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.part, 9));
        await press(tester, right);
        await press(tester, LogicalKeyboardKey.mediaPlay);
        expect(events.last, (TvDetailOp.part, 10));
        await press(tester, down);
        await press(tester, right);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.season, 38));
        await press(tester, LogicalKeyboardKey.mediaPlayPause);
        expect(events.last, (TvDetailOp.season, 38));
        await press(tester, down);
        await press(tester, right, 2);
        await press(tester, down);
        await press(tester, ok);
        final first = events.last;
        expect(first.$1, TvDetailOp.related);
        expect(first.$2, inInclusiveRange(6, 8));
        await press(tester, LogicalKeyboardKey.mediaPlay);
        expect(events.last, (TvDetailOp.playRelated, first.$2));
        await press(tester, up, 2);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.season, 38));
        await press(tester, down);
        await press(tester, ok);
        expect(events.last, (TvDetailOp.related, 2));
        await press(tester, down, 8);
        await press(tester, ok);
        expect(events.last.$2, inInclusiveRange(12, 17));
        expect(
          tester.getBottomLeft(find.text('相关视频 ${events.last.$2}')).dy,
          lessThan(tester.view.physicalSize.height),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}

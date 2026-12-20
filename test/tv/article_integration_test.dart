import 'dart:io';
import 'dart:ui' as ui;

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/pages/tv/article.dart';
import 'package:PiliPlus/pages/tv/pictures.dart';
import 'package:PiliPlus/pages/tv/reviews.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  int attempts = 0;
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('tv-article-');
    appSupportDirPath = tmpDirPath = root.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'fixture',
    });
    final canvas = ui.PictureRecorder();
    ui.Canvas(canvas).drawColor(const Color(0xff012345), ui.BlendMode.src);
    final picture = canvas.endRecording();
    final image = await picture.toImage(6, 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final provider = MemoryImage(bytes!.buffer.asUint8List());
    TvCover.cached = (_) => provider;
    image.dispose();
    picture.dispose();
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == Api.pgcReviewS ||
              options.path == Api.pgcReviewL) {
            final long = options.path == Api.pgcReviewL;
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'code': 0,
                  'data': {
                    'list': [
                      {
                        'author': {'mid': 246, 'uname': '测试影评人'},
                        'review_id': long ? 7 : 3,
                        'score': 8,
                        'content': long ? '长评摘录' : '简单的短评',
                        if (long) ...{'article_id': 123, 'title': '完整长评'},
                      },
                    ],
                  },
                },
              ),
            );
            return;
          }
          final article = options.path == Api.articleView;
          if (article) attempts++;
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: article && attempts > 1
                  ? {
                      'code': 0,
                      'data': {
                        'opus': {
                          'content': {
                            'paragraphs': [
                              for (int i = 1; i <= 4; i++)
                                {
                                  'pic': {
                                    'pics': [
                                      {
                                        'url': '//i0.hdslb.com/$i.jpg',
                                        'width': 900,
                                        'height': 300,
                                        'comment': '图 $i',
                                      },
                                    ],
                                  },
                                },
                            ],
                          },
                        },
                      },
                    }
                  : {'code': -1, 'message': '模拟加载失败'},
            ),
          );
        },
      ),
    );
  });
  tearDownAll(() async {
    TvCover.cached = null;
    Request.dio.close(force: true);
    await Hive.close();
    await root.delete(recursive: true);
  });
  testWidgets(
    'short reviews show content, long reviews open the full article',
    (tester) async {
      attempts = 1;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('入口'))),
      );
      tvReviews(tester.element(find.text('入口')), 2, '测试番剧', 8.4);
      await tester.pumpAndSettle();
      expect(find.text('简单的短评'), findsWidgets);
      expect(find.text('测试影评人'), findsNothing);
      expect(find.textContaining('4 星'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.text('切换短评 / 长评'), findsOneWidget);
      await tester.tap(find.text('切换短评 / 长评'));
      await tester.pumpAndSettle();
      expect(find.textContaining('阅读全文'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(attempts, 2);
      expect(find.textContaining('确认 看图'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final (size, nearest) in const [
    (Size(1080, 498), 1),
    (Size(800, 600), 3),
  ]) {
    testWidgets(
      'reader retries, opens the current picture and restores reading position after zoom at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        attempts = 0;
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: Text('测试'))),
        );
        openTvArticle(tester.element(find.text('测试')), 123, '测试专栏', null);
        Future<void> frame([LogicalKeyboardKey? k]) async {
          if (k != null) await tester.sendKeyEvent(k);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump();
        }

        await frame();
        expect(find.textContaining('确认重试'), findsOneWidget);
        await frame(LogicalKeyboardKey.select);
        expect(attempts, 2);
        expect(find.textContaining('确认 看图'), findsOneWidget);
        final scroller = tester
            .widget<ListView>(find.byType(ListView))
            .controller!;
        await frame(LogicalKeyboardKey.arrowRight);
        final offset = scroller.offset;
        expect(offset, greaterThan(0));
        await frame(LogicalKeyboardKey.select);
        final gallery = tester.widget<TvGallery>(find.byType(TvGallery));
        expect(gallery.urls.length, 4);
        expect(gallery.initial, nearest);
        await frame(
          nearest == 3
              ? LogicalKeyboardKey.arrowLeft
              : LogicalKeyboardKey.arrowRight,
        );
        expect(find.textContaining('3 / 4'), findsOneWidget);
        await frame(LogicalKeyboardKey.select);
        expect(find.textContaining('2×'), findsOneWidget);
        await frame(LogicalKeyboardKey.escape);
        expect(find.byType(TvGallery), findsOneWidget);
        await frame(LogicalKeyboardKey.escape);
        expect(find.byType(TvGallery), findsNothing);
        expect(scroller.offset, offset);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

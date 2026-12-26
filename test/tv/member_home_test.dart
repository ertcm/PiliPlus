import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/pages/tv/people.dart';
import 'package:PiliPlus/pages/tv/member_search.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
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
  final requests = <RequestOptions>[];

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('tv-member-');
    appSupportDirPath = tmpDirPath = root.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'fixture',
    });
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (r, handler) {
          requests.add(r);
          if (r.path == Api.searchArchive) {
            handler.reject(
              DioException.badResponse(
                statusCode: 412,
                requestOptions: r,
                response: Response<dynamic>(requestOptions: r, statusCode: 412),
              ),
            );
            return;
          }
          final Map<String, dynamic> data = switch (r.path) {
            Api.spaceArchive => {
              'item': [
                {
                  'param': '170001',
                  'title': '备用接口投稿',
                  'author': '视频作者',
                  'bvid': 'BV17x411w7KC',
                },
              ],
              'has_next': false,
            },
            Api.memberCardInfo => {
              'card': {'name': '主页昵称'},
              'follower': 123,
            },
            Api.memberDynamic => {
              'items': [
                {
                  'id_str': '4',
                  'modules': {
                    'module_dynamic': {
                      'desc': {'text': '空间第一条动态'},
                    },
                  },
                },
              ],
            },
            Api.spaceOpus => {
              'items': [
                {'opus_id': '15', 'content': '图文第一篇'},
              ],
            },
            Api.seasonSeries => {
              'items_lists': {
                'page': {'total': 2},
                'seasons_list': [
                  {
                    'meta': {'season_id': '37', 'name': '第一套合集', 'total': 1},
                  },
                ],
                'series_list': [
                  {
                    'meta': {'series_id': 37, 'name': '同号列表', 'total': 1},
                  },
                ],
              },
            },
            Api.seasonArchives || Api.seriesArchives => {
              'archives': [
                {
                  'aid': 170001,
                  'bvid': 'BV17x411w7KC',
                  'duration': 123,
                  'stat': <String, dynamic>{},
                  'title': r.path == Api.seasonArchives ? '合集作品' : '列表作品',
                },
              ],
            },
            _ => {'item': [], 'has_next': false},
          };
          handler.resolve(
            Response<dynamic>(
              requestOptions: r,
              statusCode: 200,
              data: {'code': 0, 'data': data},
            ),
          );
        },
      ),
    );
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await root.delete(recursive: true);
  });

  test(
    'archive fallback stays on its cursor and does not retry cancellation',
    () async {
      final source = TvUploadSource();
      var web = 0, app = 0;
      Future<int> page(int index, {bool cancel = false}) => source.load(
        page: index,
        preferApp: false,
        web: () {
          web++;
          if (cancel) {
            throw DioException(
              requestOptions: RequestOptions(),
              type: DioExceptionType.cancel,
            );
          }
          throw StateError('Unavailable');
        },
        app: () async {
          app++;
          if (index == 3) throw StateError('page failed');
          return index;
        },
      );
      expect(await page(1), 1);
      expect(await page(2), 2);
      await expectLater(page(3), throwsStateError);
      expect((web, app), (1, 3));
      await expectLater(page(1, cancel: true), throwsA(isA<DioException>()));
      expect((web, app), (2, 3));
    },
  );

  testWidgets(
    'space tabs are lazy, keep context and distinguish seasons from series',
    (tester) async {
      Future<void> press(LogicalKeyboardKey k) async {
        await tester.sendKeyEvent(k);
        await tester.pumpAndSettle();
      }

      const left = LogicalKeyboardKey.arrowLeft;
      const right = LogicalKeyboardKey.arrowRight;
      const up = LogicalKeyboardKey.arrowUp;
      const down = LogicalKeyboardKey.arrowDown;
      const ok = LogicalKeyboardKey.select;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('进入'))),
      );
      openTvMember(tester.element(find.text('进入')), 42);
      await tester.pumpAndSettle();
      expect(find.text('主页昵称'), findsOneWidget);
      expect(find.text('备用接口投稿'), findsWidgets);
      expect(requests.where((r) => r.path == Api.searchArchive), hasLength(1));
      expect(requests.where((r) => r.path == Api.spaceArchive), hasLength(1));
      for (final r in requests) {
        if (r.path == Api.searchArchive || r.path == Api.spaceArchive) {
          expect(r.extra[AccountManager.handlesReadError], isTrue);
        } else {
          expect(r.extra[AccountManager.handlesReadError], isNull);
        }
      }
      expect(requests.any((r) => r.path == Api.seasonSeries), isFalse);
      await press(left);
      expect(find.text('空间第一条动态'), findsWidgets);
      await press(right);
      await press(down);
      await press(right);
      expect(find.text('第一套合集'), findsWidgets);
      expect(find.text('同号列表'), findsWidgets);
      await press(right);
      expect(find.text('图文第一篇'), findsWidgets);
      await press(left);
      await press(down);
      await press(ok);
      expect(find.text('合集作品'), findsWidgets);
      expect(requests.last.queryParameters['season_id'], 37);
      await press(LogicalKeyboardKey.escape);
      await press(down);
      await press(ok);
      expect(find.text('列表作品'), findsWidgets);
      expect(requests.last.queryParameters['series_id'], 37);
      await press(LogicalKeyboardKey.escape);
      await press(up);
      await press(up);
      await press(up);
      await press(left);
      await press(right);
      expect(find.text('第一套合集'), findsWidgets);
      for (final path in [
        Api.memberCardInfo,
        Api.seasonSeries,
        Api.memberDynamic,
        Api.spaceOpus,
      ]) {
        expect(
          requests.where((r) => r.path == path),
          hasLength(1),
          reason: path,
        );
      }
      await press(LogicalKeyboardKey.escape);
      expect(find.text('进入'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

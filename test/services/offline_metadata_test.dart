import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart'
    show DanmakuElem, DmViewReply, DmSegMobileReply, DmSegMobileReq;
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/pages/danmaku/segment_cache.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/utils/accounts/account.dart' show NoAccount;
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/models_new/video/video_play_info/subtitle.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late DownloadService service;
  late BiliDownloadEntryInfo entry;
  late Map<String, dynamic> payload;
  Completer<void>? subtitleRequested;
  Completer<void>? resumeResponse;
  Future<Uint8List> Function(RequestOptions)? fixture;
  final requests = <RequestOptions>[];
  final bodies = <String, String>{};
  const bcc = '{"body":[{"from":0.5,"to":1.9,"content":"正文"}]}';
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('tv-offline-meta');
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
        onRequest: (r, h) async {
          requests.add(r);
          if (r.uri.path == GrpcUrl.dmView ||
              r.uri.path == GrpcUrl.dmSegMobile) {
            final data =
                await fixture?.call(r) ??
                GrpcReq.compressProtobuf(DmViewReply().writeToBuffer());
            h.resolve(
              Response<Uint8List>(
                requestOptions: r,
                statusCode: 200,
                data: data,
                headers: Headers.fromMap({
                  'Grpc-Status': ['0'],
                }),
              ),
            );
          } else if (r.responseType == ResponseType.bytes) {
            subtitleRequested?.complete();
            if (resumeResponse != null) await resumeResponse!.future;
            final result = bodies[r.uri.path] ?? '';
            h.resolve(
              Response<Uint8List>(
                requestOptions: r,
                statusCode: 200,
                data: Uint8List.fromList(utf8.encode(result)),
              ),
            );
          } else {
            h.resolve(
              Response<dynamic>(
                requestOptions: r,
                statusCode: 200,
                data: {'code': 0, 'data': jsonDecode(jsonEncode(payload))},
              ),
            );
          }
        },
      ),
    );
  });
  setUp(() async {
    subtitleRequested = resumeResponse = null;
    fixture = null;
    requests.clear();
    bodies.clear();
    final dir = await root.createTemp('entry');
    entry =
        BiliDownloadEntryInfo(
            isCompleted: true,
            totalBytes: 123,
            downloadedBytes: 123,
            title: '正片',
            cover: '',
            preferedVideoQuality: 64,
            guessedTotalBytes: 123,
            totalTimeMilli: 6500,
            danmakuCount: 0,
            avid: 99,
            bvid: IdUtils.av2bv(99),
            source: SourceInfo(avId: 99, cid: 88),
            seasonId: '55',
            ep: EpInfo(
              avId: 99,
              page: 1,
              danmaku: 0,
              cover: '',
              episodeId: 33,
              index: '1',
              indexTitle: '一',
              from: 'bangumi',
              seasonType: 1,
              width: 1280,
              height: 720,
              rotate: 0,
            ),
          )
          ..entryDirPath = dir.path
          ..pageDirPath = dir.parent.path;
    service = DownloadService();
    service.downloadList.add(entry);
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await root.delete(recursive: true);
  });
  Future<BiliDownloadEntryInfo> restored() async {
    final data = jsonDecode(
      await File(p.join(entry.entryDirPath, 'entry.json')).readAsString(),
    );
    return BiliDownloadEntryInfo.fromJson(data, entry.entryDirPath);
  }

  BiliDownloadEntryInfo makeUgc() {
    final ugc =
        BiliDownloadEntryInfo.fromJson(
            entry.toJson()
              ..remove('ep')
              ..remove('source')
              ..remove('season_id')
              ..['page_data'] = PageInfo(
                cid: 88,
                page: 1,
                hasAlias: false,
                tid: 0,
              ).toJson(),
            entry.entryDirPath,
          )
          ..entryDirPath = entry.entryDirPath
          ..pageDirPath = entry.pageDirPath;
    service.downloadList
      ..clear()
      ..add(ugc);
    return ugc;
  }

  File getArchive() => File(p.join(entry.entryDirPath, PathUtils.danmakuName));
  Uint8List packet(DmSegMobileReply reply) =>
      GrpcReq.compressProtobuf(reply.writeToBuffer());

  test('offline segments commit in order, keep first metadata and parse large compressed batches', () async {
    entry.totalTimeMilli = 360000 * 5 + 4;
    final order = <int>[];
    var active = 0, peak = 0;
    final token = CancelToken();
    fixture = (r) async {
      final query = DmSegMobileReq.fromBuffer(
        GrpcReq.decompressProtobuf(r.data as Uint8List),
      );
      final i = query.segmentIndex.toInt();
      order.add(i);
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(Duration(milliseconds: 16 - i * 2));
      active--;
      return packet(
        DmSegMobileReply(
          state: i,
          elems: [
            DanmakuElem(progress: 360000 * (i - 1) + 1, content: '片段 $i'),
            if (i == 3)
              for (int n = 1; n <= 9000; n++)
                DanmakuElem(
                  progress: 720001 + n,
                  content: '条目 $n',
                  midHash: '测试 $n',
                ),
          ],
        ),
      );
    };
    expect(
      await service.downloadDanmaku(
        entry: entry,
        isUpdate: true,
        cancelToken: token,
      ),
      isTrue,
    );
    expect(order, [1, 2, 3, 4, 5, 6]);
    expect(peak, 4);
    expect(requests.every((r) => identical(r.cancelToken, token)), isTrue);
    final file = getArchive();
    final data = DmSegMobileReply.fromBuffer(await file.readAsBytes());
    expect(data.state, 1);
    expect(data.elems, hasLength(9006));
    expect(
      data.elems.where((e) => e.content.startsWith('片段')).map((e) => e.content),
      [for (int n = 1; n <= 6; n++) '片段 $n'],
    );
    final archive = (await OfflineDanmaku.read(file.path))!;
    expect((await archive.rows(2)).last.content, '条目 9000');
    expect((await archive.rows(5)).single.content, '片段 6');
    expect(await file.parent.list().length, 1);
    expect(await service.downloadDanmaku(entry: entry), isTrue);
    expect(requests, hasLength(6));
  });

  test(
    'malformed or cancelled segments do not overwrite the old offline archive',
    () async {
      entry.totalTimeMilli = 360001;
      final file = getArchive();
      await file.writeAsString('旧弹幕');
      final good = packet(
        DmSegMobileReply(elems: [DanmakuElem(content: '第一段')]),
      );
      fixture = (_) async =>
          requests.length == 1 ? good : Uint8List.fromList([0, 0, 0, 0, 6, 10]);
      expect(
        await service.downloadDanmaku(entry: entry, isUpdate: true),
        isFalse,
      );
      expect(await file.readAsString(), '旧弹幕');
      expect(await file.parent.list().length, 1);
      final token = CancelToken();
      final started = Completer<void>();
      final done = Completer<void>();
      fixture = (r) async {
        if (requests.length == 4) {
          started.complete();
          await done.future;
        }
        return good;
      };
      final result = service.downloadDanmaku(
        entry: entry,
        isUpdate: true,
        cancelToken: token,
      );
      await started.future.timeout(const Duration(seconds: 4));
      expect(requests.last.cancelToken, same(token));
      token.cancel();
      done.complete();
      expect(await result, isFalse);
      expect(await file.readAsString(), '旧弹幕');
      expect(await file.parent.list().length, 1);
      expect(
        await service.downloadDanmaku(
          entry: entry,
          isUpdate: true,
          cancelToken: token,
        ),
        isFalse,
      );
      service.downloadList.clear();
      expect(
        await service.downloadDanmaku(entry: entry, isUpdate: true),
        isFalse,
      );
      expect(requests, hasLength(4));
    },
  );

  test('guest fallback for an empty subtitle list can be cancelled separately from later episodes', () async {
    payload = {
      'subtitle': {'subtitles': []},
    };
    final token = CancelToken();
    final started = Completer<void>(), done = Completer<void>();
    fixture = (r) async {
      started.complete();
      await done.future;
      return GrpcReq.compressProtobuf(DmViewReply().writeToBuffer());
    };
    final result = service.refreshPlayInfo(entry, cancelToken: token);
    await started.future.timeout(const Duration(seconds: 4));
    expect(requests.last.uri.path, GrpcUrl.dmView);
    expect(requests.last.cancelToken, same(token));
    token.cancel();
    done.complete();
    expect(await result, OfflineUpdateResult.failed);
    expect(await Directory(entry.entryDirPath).list().isEmpty, isTrue);
  });

  const level = {'measured_i': -18.5, 'target_i': -16, 'measured_tp': -2.5};
  const clip = {'clipType': 'CLIP_TYPE_OP', 'start': 0, 'end': 2};

  test(
    'distinguish absent from malformed episode marks and UGC loudness',
    () async {
      payload = {
        'video_info': {
          'clip_info_list': [clip],
          'volume': level,
        },
      };
      expect(await service.updatePgcSegmentsAndVolume(entry), isTrue);
      payload = {'video_info': {}};
      expect(await service.refreshVolume(entry), OfflineUpdateResult.empty);
      expect(await service.refreshSegments(entry), OfflineUpdateResult.empty);
      payload = {
        'video_info': {
          'clip_info_list': [{}, clip],
          'volume': {'measured_i': 'bad'},
        },
      };
      expect(await service.refreshVolume(entry), OfflineUpdateResult.failed);
      expect(await service.refreshSegments(entry), OfflineUpdateResult.failed);
      expect((await restored()).volume!.measuredI, -18.5);
      expect((await restored()).segments, hasLength(1));
      final ugc = makeUgc();
      payload = {'volume': {}};
      expect(await service.refreshVolume(ugc), OfflineUpdateResult.empty);
      payload = {
        'volume': {'target_tp': false},
      };
      expect(await service.refreshVolume(ugc), OfflineUpdateResult.failed);
      service.downloadList.clear();
      expect(await service.refreshVolume(ugc), OfflineUpdateResult.failed);
    },
  );

  test(
    'refresh of episode clips and loudness reports the requested field only',
    () async {
      payload = {
        'video_info': {'volume': level},
      };
      expect(await service.updateSegments(entry), isFalse);
      expect(entry.volume, isNull);
      expect(await service.updateVolume(entry), isTrue);
      expect((await restored()).volume!.measuredI, -18.5);
      payload = {
        'video_info': {
          'clip_info_list': [clip],
        },
      };
      expect(await service.updateVolume(entry), isFalse);
      expect(entry.segments, isNull);
      expect(await service.updateSegments(entry), isTrue);
      expect((await restored()).segments!.single.segment, [0, 2000]);

      payload = {
        'video_info': {
          'clip_info_list': [null, {}],
          'volume': {},
        },
      };
      expect(await service.updatePgcSegmentsAndVolume(entry), isFalse);
      expect((await restored()).segments!.single.segment, [0, 2000]);
      expect(entry.volume!.measuredI, -18.5);

      payload = {
        'video_info': {'clip_info_list': []},
      };
      expect(await service.updateSegments(entry), isTrue);
      expect((await restored()).segments, isEmpty);
      expect((await restored()).volume!.targetI, -16);
    },
  );

  test('no UGC volume and a stale entry with the same CID cannot clobber the cache', () async {
    final ugc = makeUgc();
    payload = {'volume': level};
    expect(await service.updateVolume(ugc), isTrue);
    payload = {};
    expect(await service.updateVolume(ugc), isFalse);
    final replacement = await restored();
    service.downloadList
      ..clear()
      ..add(replacement);
    payload = {
      'volume': {...level, 'target_i': -28},
    };
    expect(await service.updateVolume(ugc), isFalse);
    expect((await restored()).volume!.targetI, -16);
    expect(ugc.volume!.targetI, -16);
  });

  test('online captions use anonymous HTTPS bytes, ignore unsupported URLs and obey cancellation', () async {
    bodies['/zh'] = bcc;
    expect(
      await VideoHttp.getSubtitles('//example.invalid/zh'),
      contains('正文'),
    );
    expect(requests.single.uri.scheme, 'https');
    expect(requests.single.extra['account'], isA<NoAccount>());
    expect(requests.single.responseType, ResponseType.bytes);
    expect(
      await VideoHttp.getSubtitles(
        'https://example.invalid/zh',
        cancelToken: CancelToken()..cancel(),
      ),
      isNull,
    );
    for (final bad in [
      '',
      'relative',
      'file:///tmp/other',
      'https://user@example.invalid/zh',
    ]) {
      expect(await VideoHttp.getSubtitles(bad), isNull);
    }
    expect(requests, hasLength(1));
  });

  test('cancelled subtitle response cannot replace a working track', () async {
    payload = {
      'subtitle': {
        'subtitles': [
          {'id': 7, 'lan': 'en', 'subtitle_url': 'https://example.invalid/en'},
        ],
      },
    };
    bodies['/en'] = bcc;
    expect(await service.updatePlayInfo(entry), isTrue);
    final path = ((await restored()).subtitles!.single as LocalSubtitle).path;
    bodies['/en'] = bcc.replaceFirst('正文', '取消');
    final cancel = CancelToken();
    subtitleRequested = Completer<void>();
    resumeResponse = Completer<void>();
    final pending = service.updatePlayInfo(entry, cancelToken: cancel);
    await subtitleRequested!.future.timeout(const Duration(seconds: 3));
    cancel.cancel();
    resumeResponse!.complete();
    expect(await pending, isFalse);
    expect(await File(path).readAsString(), bcc);
    expect(File('$path.tmp').existsSync(), isFalse);
  });

  test(
    'no chapters or languages does not claim the previous copy was updated',
    () async {
      payload = {
        'subtitle': {'subtitles': []},
        'view_points': [
          {'type': 2, 'from': 0, 'to': 4, 'content': '保留'},
        ],
      };
      expect(await service.updatePlayInfo(entry), isTrue);
      payload = {
        'subtitle': {'subtitles': []},
        'view_points': [],
      };
      expect(await service.updatePlayInfo(entry), isFalse);
      expect(await service.refreshPlayInfo(entry), OfflineUpdateResult.empty);
      expect((await restored()).viewPoints!.single.content, '保留');
    },
  );

  test('PGC metadata requests the right episode and preserves playable languages after a partial failure', () async {
    payload = {
      'view_points': [
        {'type': 2, 'from': 0, 'to': 6, 'content': '开场'},
      ],
      'subtitle': {
        'subtitles': [
          {
            'lan': 'zh',
            'lan_doc': '中文',
            'subtitle_url': '//example.invalid/zh',
          },
          {
            'lan': 'en',
            'lan_doc': '英文',
            'subtitle_url': 'https://example.invalid/en',
          },
        ],
      },
    };
    bodies.addAll({'/zh': bcc, '/en': bcc});
    expect(await service.updatePlayInfo(entry), isTrue);
    expect(requests.first.path, Api.playInfo);
    final query = requests.first.queryParameters;
    expect(query['ep_id'].toString(), '33');
    expect(query['season_id'].toString(), '55');
    expect(query['cid'].toString(), '88');
    final before = await restored();
    expect(before.viewPoints!.single.content, '开场');
    expect(before.subtitles!.map((s) => s.id).toSet(), hasLength(2));
    expect(requests.where((r) => r.uri.scheme != 'https'), isEmpty);
    final originalEn = before.subtitles!.whereType<LocalSubtitle>().singleWhere(
      (s) => s.lan == 'en',
    );
    bodies.addAll({
      '/zh': bcc.replaceFirst('正文', '新版'),
      '/en': '<html>服务器异常</html>',
    });
    expect(await service.updatePlayInfo(entry), isFalse);
    expect(await service.refreshPlayInfo(entry), OfflineUpdateResult.partial);
    final after = await restored();
    final subs = after.subtitles!.whereType<LocalSubtitle>();
    expect(subs, hasLength(2));
    expect(subs.singleWhere((s) => s.lan == 'en').path, originalEn.path);
    expect(await File(originalEn.path).readAsString(), bcc);
    expect(
      await File(subs.singleWhere((s) => s.lan == 'zh').path).readAsString(),
      contains('新版'),
    );
  });

  test('a reused server ID cannot overwrite a cached language during partial refresh', () async {
    payload = {
      'subtitle': {
        'subtitles': [
          {'id': 7, 'lan': 'zh', 'subtitle_url': 'https://example.invalid/zh'},
        ],
      },
    };
    bodies['/zh'] = bcc;
    expect(await service.updatePlayInfo(entry), isTrue);
    payload = {
      'subtitle': {
        'subtitles': [
          {'id': 7, 'lan': 'en', 'subtitle_url': 'https://example.invalid/en'},
          {'id': 8, 'lan': 'zh', 'subtitle_url': 'https://example.invalid/zh'},
        ],
      },
    };
    bodies['/en'] = bcc.replaceFirst('正文', 'English');
    bodies['/zh'] = '';
    expect(await service.refreshPlayInfo(entry), OfflineUpdateResult.partial);
    final tracks = (await restored()).subtitles!.whereType<LocalSubtitle>();
    expect(tracks.map((s) => s.id).toSet(), hasLength(2));
    expect(
      await File(tracks.firstWhere((s) => s.lan == 'zh').path).readAsString(),
      bcc,
    );
    expect(
      await File(tracks.firstWhere((s) => s.lan == 'en').path).readAsString(),
      contains('English'),
    );
  });

  test('one malformed subtitle row does not prevent other valid subtitles or chapters', () async {
    payload = {
      'subtitle': {
        'subtitles': [
          null,
          {'id': null},
          37,
          {
            'id_str': '7',
            'lan': 'en',
            'type': 1,
            'subtitle_url': 'https://example.invalid/ok',
          },
        ],
      },
    };
    bodies['/ok'] = bcc;
    expect(await service.updatePlayInfo(entry), isFalse);
    final sub = (await restored()).subtitles!.single;
    expect(sub.isAi, isTrue);
    expect(sub.id, 7);
    expect(sub.lanDoc, 'en（AI）');
  });

  test('only an authoritative matching UGC response can change or remove a collection', () async {
    final ugc = makeUgc();
    payload = {
      'aid': 99,
      'pubdate': 1724500831,
      'ugc_season': {
        'id': 9,
        'title': '合集名',
        'sections': [
          {
            'episodes': [
              {'aid': 1},
              {'aid': 99},
            ],
          },
        ],
      },
    };
    expect(await service.updateUgcSeasonInfo(ugc), isTrue);
    expect((await restored()).seasonInfo!.index, 1);
    expect(ugc.published, 1724500831);
    payload = {'aid': 99};
    expect(await service.updateUgcSeasonInfo(ugc), isFalse);
    expect(ugc.seasonInfo?.title, '合集名');
    payload = {
      'aid': 8,
      'pages': [
        {'cid': 88},
      ],
    };
    expect(await service.updateUgcSeasonInfo(ugc), isFalse);
    expect(ugc.seasonInfo?.title, '合集名');
    payload['aid'] = 99;
    expect(await service.updateUgcSeasonInfo(ugc), isTrue);
    expect((await restored()).seasonInfo, isNull);
  });
}

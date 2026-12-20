import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/services/download/download_manager.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);
  final FutureOr<ResponseBody> Function(RequestOptions, int) reply;
  final ranges = <String>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ranges.add(options.headers['range'] as String);
    return reply(options, ranges.length);
  }
}

ResponseBody _body(
  int status,
  List<int> data, {
  String? range,
  int? length,
  String? mime,
}) => ResponseBody.fromBytes(
  data,
  status,
  headers: {
    'content-length': ['${length ?? data.length}'],
    if (range != null) 'content-range': [range],
    if (mime != null) 'content-type': [mime],
  },
);

void main() {
  late Directory root;
  late File file;
  late List<(int, int)> progress;
  late List<Object?> results;
  const url = 'https://media.invalid/offline';
  setUp(() async {
    root = await Directory.systemTemp.createTemp('piliplus-tv-range-');
    file = File(path.join(root.path, '0.mp4'));
    progress = [];
    results = [];
  });
  tearDown(() => root.delete(recursive: true));
  DownloadManager start(
    _Adapter adapter, {
    List<DownloadPart> remaining = const [],
    int size = 0,
  }) {
    final client = Dio()..httpClientAdapter = adapter;
    addTearDown(() => client.close(force: true));
    return DownloadManager(
      url: url,
      path: file.path,
      bytes: size,
      remaining: remaining,
      client: client,
      onReceiveProgress: (done, total) => progress.add((done, total)),
      onDone: ([error]) => results.add(error),
    );
  }

  test('a 200 response to Range replaces the partial file', () async {
    await file.writeAsBytes([8, 9]);
    final fake = _Adapter((_, _) => _body(200, [1, 2, 3]));
    final job = start(fake);
    await job.task;
    expect(fake.ranges, ['bytes=2-']);
    expect(job.status, DownloadStatus.completed);
    expect(await file.readAsBytes(), [1, 2, 3]);
    expect(progress.last, (3, 3));
    expect(results, [null]);
  });

  test(
    'a complete 416 with an error body does not append it to the media',
    () async {
      await file.writeAsBytes([1, 2]);
      final job = start(
        _Adapter(
          (_, _) => _body(416, [9, 9], range: 'bytes */2', mime: 'text/html'),
        ),
      );
      await job.task;
      expect(await file.readAsBytes(), [1, 2]);
      expect(job.status, DownloadStatus.completed);
    },
  );

  test('a stale unsatisfied range restarts once at zero', () async {
    await file.writeAsBytes([1, 2]);
    final fake = _Adapter(
      (_, n) => n == 1 ? _body(416, [], range: 'bytes */1') : _body(200, [4]),
    );
    await start(fake).task;
    expect(fake.ranges, ['bytes=2-', 'bytes=0-']);
    expect(await file.readAsBytes(), [4]);
  });

  test('bounded 206 replies advance until the declared file end', () async {
    await file.writeAsBytes([1]);
    final fake = _Adapter(
      (_, n) => n == 1
          ? _body(206, [2, 3], range: 'bytes 1-2/4')
          : _body(206, [4], range: 'bytes 3-3/4'),
    );
    await start(fake).task;
    expect(fake.ranges, ['bytes=1-', 'bytes=3-']);
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
    expect(progress.last, (4, 4));
  });

  test('a later range cannot silently change the total size', () async {
    final fake = _Adapter(
      (_, n) => n == 1
          ? _body(206, [1, 2], range: 'bytes 0-1/4')
          : _body(206, [3], range: 'bytes 2-2/3'),
    );
    final job = start(fake);
    await job.task;
    expect(job.status, DownloadStatus.failDownload);
    expect(await file.readAsBytes(), [1, 2]);
    expect(results.single, isA<FormatException>());
  });

  test(
    'invalid range, HTML and connection errors leave the previous bytes intact',
    () async {
      await file.writeAsBytes([4, 5]);
      for (final n in [0, 1, 2, 3]) {
        final fake = _Adapter(
          (options, _) => switch (n) {
            0 => _body(206, [0], range: 'bytes 0-0/5'),
            1 => _body(200, [9], mime: 'text/html'),
            2 => _body(206, [8], range: 'bytes 2-2/5', length: 3),
            _ => throw DioException(
              requestOptions: options,
              type: DioExceptionType.connectionError,
            ),
          },
        );
        final job = start(fake);
        await job.task;
        expect(job.status, DownloadStatus.failDownload);
        expect(await file.readAsBytes(), [4, 5]);
      }
    },
  );

  test('short body does not mark a cache entry complete', () async {
    final job = start(_Adapter((_, _) => _body(200, [7], length: 4)));
    await job.task;
    expect(job.status, DownloadStatus.failDownload);
    expect(results.single, isNotNull);
    expect(await file.readAsBytes(), [7]);
  });

  test(
    'a pause during request setup preserves a resumable partial file',
    () async {
      await file.writeAsBytes([8]);
      final pending = Completer<ResponseBody>();
      final requested = Completer<void>();
      final job = start(
        _Adapter((_, _) {
          requested.complete();
          return pending.future;
        }),
      );
      await requested.future;
      final cancelled = job.cancel(isDelete: false);
      pending.complete(_body(200, [7]));
      await cancelled;
      expect(await file.readAsBytes(), [8]);
      expect(job.status, DownloadStatus.pause);
      expect(results.single, isNotNull);
    },
  );

  test(
    'progressive parts stay independent and report cumulative progress',
    () async {
      final second = File(path.join(root.path, '1.mp4'));
      final fake = _Adapter(
        (_, i) => i == 1 ? _body(200, [1, 2]) : _body(200, [3]),
      );
      final job = start(
        fake,
        size: 2,
        remaining: [(url: '$url/2', path: second.path, bytes: 1)],
      );
      await job.task;
      expect(job.status, DownloadStatus.completed);
      expect(await file.readAsBytes(), [1, 2]);
      expect(await second.readAsBytes(), [3]);
      expect(progress.last, (3, 3));
      expect(results, [null]);
    },
  );
}

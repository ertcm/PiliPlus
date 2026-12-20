import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:dio/dio.dart';

typedef DownloadPart = ({String url, String path, int bytes});

/// One download, optionally made up of multiple independently playable parts.
/// Keep each file intact. Concatenating MP4 byte streams corrupts their indexes.
class DownloadManager {
  final String url;
  final String path;
  final int bytes;
  final List<DownloadPart> remaining;
  final List<int> completedLengths = [];
  final Dio _client;
  final void Function(int, int)? onReceiveProgress;
  final void Function([Object? error]) onDone;

  DownloadStatus _status = DownloadStatus.downloading;
  DownloadStatus get status => _status;
  final _cancelToken = CancelToken();
  late final Future<void> task;

  DownloadManager({
    required this.url,
    required this.path,
    required this.onReceiveProgress,
    required this.onDone,
    this.bytes = 0,
    this.remaining = const [],
    Dio? client,
  }) : _client = client ?? Request.http11Dio {
    task = _start();
  }

  Future<void> _start() async {
    Object? failure;
    try {
      final parts = [(url: url, path: path, bytes: bytes), ...remaining];
      var finished = 0;
      var estimated = parts.fold<int>(0, (sum, part) => sum + part.bytes);
      for (final part in parts) {
        _checkActive();
        final length = await _download(part, (received, total) {
          final expected = total > 0 ? estimated - part.bytes + total : 0;
          onReceiveProgress?.call(finished + received, expected);
        });
        completedLengths.add(length);
        estimated += length - part.bytes;
        finished += length;
      }
      _checkActive();
      onReceiveProgress?.call(finished, finished);
      _status = DownloadStatus.completed;
    } catch (e) {
      failure = e;
      if (_status == DownloadStatus.downloading) {
        _status = DownloadStatus.failDownload;
      }
    }
    onDone(failure);
  }

  void _checkActive() {
    if (_cancelToken.isCancelled) throw _cancelToken.cancelError!;
  }

  static final _range = RegExp(
    r'^bytes (\d+)-(\d+)/(\d+)$',
    caseSensitive: false,
  );
  static final _complete = RegExp(r'^bytes \*/(\d+)$', caseSensitive: false);

  Future<int> _download(
    DownloadPart part,
    void Function(int, int) report,
  ) async {
    final file = File(part.path);
    final original = file.existsSync() ? await file.length() : 0;
    var offset = original;
    if (part.bytes > 0 && offset > part.bytes) offset = 0;
    var restarted = false;
    var knownSize = part.bytes;
    var lastReport = -1;
    final elapsed = Stopwatch()..start();
    while (true) {
      _checkActive();
      final response = await _client.get<ResponseBody>(
        part.url.http2https,
        options: Options(
          headers: {
            'range': 'bytes=$offset-',
            'accept-encoding': 'identity',
            'referer': 'https://www.bilibili.com/',
          },
          responseType: ResponseType.stream,
          validateStatus: (s) => s == 200 || s == 206 || s == 416,
        ),
        cancelToken: _cancelToken,
      );
      final data = response.data!;
      var consumed = false;
      try {
        _checkActive();
        final contentRange =
            response.headers.value('content-range')?.trim() ?? '';
        if (response.statusCode == 416) {
          // A 416 response may itself have an HTML body, never write it.
          final size = int.tryParse(
            _complete.firstMatch(contentRange)?[1] ?? '',
          );
          if (offset > 0 &&
              offset == size &&
              (knownSize <= 0 || size == knownSize)) {
            report(offset, offset);
            return offset;
          }
          if (offset == 0 || restarted) throw const FormatException('无法恢复缓存进度');
          restarted = true;
          offset = 0;
          continue;
        }
        final mime =
            response.headers.value('content-type')?.toLowerCase() ?? '';
        if (mime.startsWith('text/') ||
            mime.contains('json') ||
            mime.contains('xml')) {
          throw const FormatException('未收到媒体文件');
        }
        final length = data.contentLength;
        int total, expected;
        if (response.statusCode == 206) {
          final match = _range.firstMatch(contentRange);
          if (match == null) throw const FormatException('片段范围缺失');
          final first = int.parse(match[1]!);
          final last = int.parse(match[2]!);
          total = int.parse(match[3]!);
          if (first != offset ||
              first > last ||
              last >= total ||
              length >= 0 && length != last - first + 1 ||
              (knownSize > 0 && total != knownSize)) {
            throw const FormatException('片段长度或位置不一致');
          }
          knownSize = total;
          expected = last + 1;
        } else {
          // Servers that ignore Range send a complete file. Start at zero.
          offset = 0;
          total = length >= 0 ? length : part.bytes;
          if (length == 0 ||
              part.bytes > 0 && length > 0 && length != part.bytes) {
            throw const FormatException('媒体长度不一致');
          }
          expected = total;
        }
        report(offset, total);
        if (!file.parent.existsSync()) {
          await file.parent.create(recursive: true);
        }
        if (offset > 0 &&
            (!file.existsSync() || await file.length() != offset)) {
          throw const FileSystemException('缓存文件已变更');
        }
        _checkActive();
        final sink = file.openWrite(
          mode: offset == 0 ? FileMode.writeOnly : FileMode.writeOnlyAppend,
        );
        try {
          consumed = true;
          // addStream propagates disk backpressure instead of buffering the
          // rest of a large movie in memory on a slow USB drive.
          await sink.addStream(
            data.stream.map((chunk) {
              _checkActive();
              if (expected > 0 && offset + chunk.length > expected) {
                throw const FormatException('下载数据超出声明范围');
              }
              offset += chunk.length;
              final now = elapsed.elapsedMilliseconds;
              if (lastReport < 0 || now - lastReport >= 500) {
                lastReport = now;
                report(offset, total);
              }
              return chunk;
            }),
          );
        } finally {
          await sink.close();
        }
        _checkActive();
        if (offset <= 0 ||
            expected > 0 && offset != expected ||
            await file.length() != offset) {
          throw const FormatException('媒体文件不完整');
        }
        if (offset >= total) return offset;
        // A CDN can cap each 206 response to one chunk. Request the next one.
      } finally {
        if (!consumed) await data.stream.listen(null).cancel();
      }
    }
  }

  Future<void> cancel({required bool isDelete}) {
    if (_status == DownloadStatus.downloading) _status = DownloadStatus.pause;
    if (!_cancelToken.isCancelled) _cancelToken.cancel();
    // Deletion belongs to the service, after both media writers have stopped.
    return task;
  }
}

import 'dart:convert' show utf8, jsonDecode;
import 'dart:typed_data' show Uint8List;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/enum_with_label.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:dio/dio.dart' show Options, CancelToken;
import 'package:flutter/foundation.dart' show compute;

enum SubtitleFormat implements EnumWithLabel {
  json('JSON'),
  vtt('WEBVTT'),
  srt('SRT');

  @override
  final String label;
  const SubtitleFormat(this.label);
}

abstract final class SubtitleUtils {
  static const String _json = '.json';
  static const String _bcc = '.bcc';
  static bool isJson(String fileName) =>
      fileName.endsWith(_json) ||
      fileName.endsWith(_bcc) ||
      fileName.endsWith(PathUtils.subtitleExt);

  static const exts = [_json, 'vtt', 'srt', 'ass', _bcc, PathUtils.subtitleExt];

  static String _timecode(int ms, String decimal) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(ms ~/ 3600000)}:${two(ms ~/ 60000 % 60)}:${two(ms ~/ 1000 % 60)}'
        '$decimal${(ms % 1000).toString().padLeft(3, "0")}';
  }

  static int? _millis(Object? raw) {
    final n = raw is num
        ? raw
        : raw is String
        ? double.tryParse(raw)
        : null;
    if (n == null || !n.isFinite || n < 0 || n > 3600000000) return null;
    return (n * 1000).round();
  }

  static Iterable<(int, int, String)> _cues(List rows) sync* {
    for (final row in rows) {
      if (row is! Map) continue;
      final begin = _millis(row['from']), end = _millis(row['to']);
      final text = row['content'];
      if (begin == null || end == null || begin >= end || text is! String) {
        continue;
      }
      final lines = text
          .split(RegExp(r'[\r\n]+'))
          .map((line) => line.trim())
          .where((s) => s.isNotEmpty)
          .join('\n');
      if (lines.isNotEmpty) yield (begin, end, lines);
    }
  }

  static bool hasCues(Uint8List bytes) {
    try {
      final data = jsonDecode(utf8.decode(bytes));
      return data is Map &&
          data['body'] is List &&
          _cues(data['body']).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String _convert(List rows, {required bool vtt}) {
    final parts = StringBuffer();
    final decimal = vtt ? '.' : ',';
    if (vtt) parts.write('WEBVTT\n\n');
    var count = 0;
    for (final (start, end, text) in _cues(rows)) {
      if (count++ > 0) parts.write('\n\n');
      if (!vtt) parts.writeln(count);
      parts
        ..writeln('${_timecode(start, decimal)} --> ${_timecode(end, decimal)}')
        // BCC contains plain text, so comparisons and code snippets must
        // survive WebVTT markup parsing by either playback engine.
        ..write(
          vtt
              ? text
                    .replaceAll('&', '&amp;')
                    .replaceAll('<', '&lt;')
                    .replaceAll('>', '&gt;')
              : text,
        );
    }
    if (count == 0) throw const FormatException('没有有效的字幕内容');
    return parts.toString();
  }

  static String json2Vtt(List list) => _convert(list, vtt: true);
  static String json2Srt(List list) => _convert(list, vtt: false);

  static String _decode((Uint8List, SubtitleFormat) source) {
    final text = utf8.decode(source.$1);
    final body = jsonDecode(text);
    if (body is! Map || body['body'] is! List) {
      throw const FormatException('无法识别字幕');
    }
    final entries = body['body'] as List;
    return switch (source.$2) {
      .vtt => json2Vtt(entries),
      .srt => json2Srt(entries),
      .json when _cues(entries).isNotEmpty => text,
      _ => throw const FormatException('没有有效的字幕内容'),
    };
  }

  // Move UTF-8 and JSON decoding off the UI thread too. A full movie may
  // carry thousands of captions and a decoded List of Maps is costly to copy.
  static Future<String> decode(
    Uint8List bytes, {
    SubtitleFormat format = .vtt,
  }) async {
    final source = (bytes, format);
    return bytes.length > 32768 ? compute(_decode, source) : _decode(source);
  }

  static Future<Uint8List?> getSubtitle(
    String url, {
    CancelToken? cancelToken,
  }) async {
    final address = url.trim().http2https;
    final uri = Uri.tryParse(address);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        cancelToken?.isCancelled == true) {
      return null;
    }
    final res = await Request.dio.get<Uint8List>(
      address,
      cancelToken: cancelToken,
      options: Options(
        responseType: .bytes,
        headers: Constants.baseHeaders,
        extra: {'account': const NoAccount()},
      ),
    );
    if (res.statusCode != 200 ||
        res.data == null ||
        cancelToken?.isCancelled == true) {
      return null;
    }
    return Uint8List.fromList(
      Request.responseBytesDecoder(res.data!, res.headers.map),
    );
  }
}

import 'dart:convert';
import 'dart:io';

/// A separate private journal so caught HTTP errors are never mixed with
/// crash reports. Queue operations to keep order when several feeds finish
/// together, and keep the previous launch after a cold restart.
class TvNetworkJournal {
  TvNetworkJournal(this.file, {this.maxBytes = 128 * 1024});

  final File file;
  final int maxBytes;
  Future<void> _tail = Future<void>.value();

  Future<T> _queue<T>(Future<T> Function() run) {
    final result = _tail.then((_) => run());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<int> _length() async {
    try {
      return await file.length();
    } on PathNotFoundException {
      return 0;
    }
  }

  Future<List<String>> _read(int limit) async {
    final length = await _length();
    if (length <= 0) return const [];
    final start = (length - limit).clamp(0, length);
    return file
        .openRead(start)
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .skip(start == 0 ? 0 : 1)
        .where((line) => line.isNotEmpty)
        .toList();
  }

  Future<void> append(String line) => _queue(() async {
    final encoded = utf8.encode('$line\n');
    if (encoded.length > maxBytes ~/ 2) return;
    if (await _length() + encoded.length > maxBytes) {
      final keep = await _read(maxBytes ~/ 2);
      await file.writeAsString(keep.isEmpty ? '' : '${keep.join("\n")}\n');
    }
    await file.writeAsBytes(encoded, mode: FileMode.append, flush: true);
  });

  Future<List<String>> read() => _queue(() => _read(maxBytes));

  Future<void> clear() => _queue(() async {
    await file.writeAsString('', flush: true);
  });
}

// Copyright (c) 2026 ertcm
// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// See ../LICENSE-MITNC
// Summarize one or more TVFrameBench runs, ignoring unrelated logcat lines.
// Run with the Dart SDK. No Flutter engine or third-party packages are needed.
import 'dart:convert';
import 'dart:io';

const _usage = 'dart tool/tv_frame_stats.dart START_MS END_MS LOG [LOG ...]';
final _line = RegExp(r'^TVFrameBench (\d+) (\d+) ([0-9,|]+)$');

class _Sample {
  final _moving = <int>[],
      _build = <int>[],
      _raster = <int>[],
      _total = <int>[];
  int overBudget = 0, longGaps = 0;
  int get length => _raster.length;

  void add(int count, List<int> data) {
    _moving.add(count);
    _build.add(data[1]);
    _raster.add(data[2]);
    _total.add(data[3]);
    if (data[2] > 16667) overBudget++;
    if (data[0] > 25000) longGaps++;
  }

  void describe(String label) {
    final metrics = <String>[label, 'frames=$length'];
    void metric(String name, List<int> values) {
      values.sort();
      final mean = (values.reduce((a, b) => a + b) / values.length).round();
      final p95 = values[((values.length - 1) * .95).floor()];
      metrics.add('$name=$mean/$p95');
    }

    metric('moving', _moving);
    metric('build_us', _build);
    metric('raster_us', _raster);
    metric('total_us', _total);
    metrics
      ..add('raster_gt16667us=$overBudget')
      ..add('interval_gt25000us=$longGaps');
    stdout.writeln(metrics.join(' '));
  }
}

Future<void> main(List<String> args) async {
  final first = args.length >= 3 ? int.tryParse(args[0]) : null;
  final last = args.length >= 3 ? int.tryParse(args[1]) : null;
  if (first == null || last == null || first < 0 || last <= first) {
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }
  final all = _Sample();
  stdout.writeln('Paired values are mean/p95. Timing units are microseconds.');
  for (var file = 2; file < args.length; file++) {
    final sample = _Sample();
    final input = File(args[file]);
    final label = 'run-${file - 1}';
    try {
      await for (final line
          in input
              .openRead()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final match = _line.firstMatch(line.trim());
        if (match == null) continue;
        final ms = int.tryParse(match[1]!);
        final count = int.tryParse(match[2]!);
        if (ms == null || count == null || ms < first || ms > last) continue;
        for (final frame in match[3]!.split('|')) {
          final values = frame.split(',').map(int.tryParse).toList();
          if (values.length != 5 || values.contains(null)) continue;
          final data = values.cast<int>();
          sample.add(count, data);
          all.add(count, data);
        }
      }
    } on FileSystemException {
      stderr.writeln('$label could not be read.');
      exitCode = 66;
      return;
    } on FormatException {
      stderr.writeln('$label is not UTF-8.');
      exitCode = 65;
      return;
    }
    if (sample.length == 0) {
      stderr.writeln('$label has no valid samples in range.');
      exitCode = 65;
      return;
    }
    sample.describe(label);
  }
  if (args.length > 3) all.describe('pooled');
}

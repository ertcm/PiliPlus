import 'package:flutter/services.dart';

const tvExitNote = '仅列系统保留的最近异常退出，可能含旧版本。内核为退出前的记录，无法据此判定原因。';
const _device = MethodChannel('piliplus.tv/device');

/// Mark the lifetime of a player, not individual episodes. Android may
/// throttle the API. Playback never waits for a diagnostic call.
class TvExitSession {
  static TvExitSession? _active;

  Future<void> start({required bool exo}) {
    _active = this;
    return _set(exo ? 'exo' : 'mpv');
  }

  Future<void> end() async {
    if (!identical(_active, this)) return;
    _active = null;
    await _set(null);
  }

  static Future<void> _set(String? engine) async {
    try {
      await _device
          .invokeMethod<void>('exitPlayer', engine)
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Old Android versions and unavailable activity channels are fine.
    }
  }
}

/// Keep diagnostics independent of application logging. Restrict the exported
/// data to dates, known player names and categories even when given extra platform fields.
String tvFormatExitHistory(List<Object?>? records) {
  if (records == null) return '当前设备暂时无法读取退出记录。需要 Android 11 或更高版本及系统支持。';
  final result = <({int time, String label})>[];
  for (final row in records) {
    if (row is! Map) continue;
    final time = row['time'];
    if (time is! int || time <= 0 || time > 253402214399999) continue;
    final label = switch (row['kind']) {
      'crash' => '应用崩溃',
      'native' => '原生代码崩溃',
      'anr' => '应用无响应',
      'memory' => '系统内存不足',
      'init' => '启动失败',
      _ => null,
    };
    final engine = switch (row['engine']) {
      'exo' => ' · ExoPlayer',
      'mpv' => ' · mpv',
      _ => '',
    };
    if (label != null) result.add((time: time, label: '$label$engine'));
  }
  if (result.isEmpty) return '系统近期未记录到本应用的异常退出。';
  result.sort((a, b) => b.time.compareTo(a.time));
  return result
      .take(12)
      .map((event) {
        final local = DateTime.fromMillisecondsSinceEpoch(event.time);
        return '${local.toString().split(".").first}    ${event.label}';
      })
      .join('\n');
}

Future<String> tvExitHistory() async {
  List<Object?>? records;
  try {
    records = await _device
        .invokeListMethod<Object?>('exitHistory')
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    // The rest of the report remains available on older systems and ROMs.
  }
  return tvFormatExitHistory(records);
}

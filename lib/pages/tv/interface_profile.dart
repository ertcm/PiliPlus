import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Stable capabilities, not a snapshot of memory being used by other apps.
final class TvInterfaceProfile {
  const TvInterfaceProfile({
    this.sdk = 0,
    this.memoryMB = 0,
    this.heapMB = 0,
    this.lowRam = false,
  });

  static const key = 'tv.interfaceMode';
  static const choices = ['自动', '精简', '标准'];
  final int sdk, memoryMB, heapMB;
  final bool lowRam;

  String? get limit {
    if (lowRam) return '系统标记为低内存设备';
    if (heapMB > 0 && heapMB <= 128) return '应用内存 $heapMB MB';
    if (memoryMB > 0 && memoryMB <= 2048) return '设备内存 $memoryMB MB';
    if (sdk > 0 && sdk <= 27) return 'Android 7 或 8';
    return null;
  }

  bool compact(int selection) => switch (selection) {
    1 => true,
    2 => false,
    _ => limit != null,
  };

  /// A first run must remain usable if a vendor firmware lacks this method.
  static Future<TvInterfaceProfile> detect() async {
    try {
      final info = await const MethodChannel('piliplus.tv/device')
          .invokeMapMethod<String, dynamic>('interfaceProfile')
          .timeout(const Duration(milliseconds: 750));
      if (info != null) {
        return TvInterfaceProfile(
          sdk: info['sdk'] as int,
          memoryMB: info['memoryMB'] as int,
          heapMB: info['heapMB'] as int,
          lowRam: info['lowRam'] == true,
        );
      }
    } catch (_) {
      // Non-Android hosts and missing or incomplete platform information.
    }
    return const TvInterfaceProfile();
  }
}

/// Restoring standard mode must restore the binding's own limits. Do not
/// invalidate live images or touch the disk cache when changing the budget.
final class TvImageBudget {
  TvImageBudget(this._cache)
    : _bytes = _cache.maximumSizeBytes,
      _count = _cache.maximumSize;

  final ImageCache _cache;
  final int _bytes, _count;

  void apply({required bool compact}) {
    final bytes = compact ? _bytes.clamp(0, 32 << 20) : _bytes;
    final count = compact ? _count.clamp(0, 160) : _count;
    if (_cache.maximumSizeBytes != bytes) _cache.maximumSizeBytes = bytes;
    if (_cache.maximumSize != count) _cache.maximumSize = count;
  }
}

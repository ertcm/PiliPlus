import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/http/tv_network_diagnostics.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:PiliPlus/services/tv_network_journal.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:path/path.dart' as p;

abstract final class TvNetworkLog {
  static const _channel = MethodChannel('piliplus.tv/device');
  static const _key = 'tv.recordNetworkDiagnostics';
  static final _journal = TvNetworkJournal(
    File(p.join(appSupportDirPath, '.tv-network-diagnostics.log')),
  );

  static bool get enabled => tvNetworkDiagnosticBuild && tvPref(_key, true);
  static bool _writeFailed = false;
  static String _config = '';
  static String _link = 'unknown';
  static StreamSubscription<List<ConnectivityResult>>? _changes;
  static AppLifecycleListener? _lifecycle;

  static void install(Dio dio, {required bool http2, required bool proxy}) {
    _config =
        'v=${BuildConfig.versionName}+${BuildConfig.versionCode} '
        'http2Enabled=$http2 ipv4Only=${tvPref("tv.ipv4", false)} '
        'appProxy=$proxy build=ipv4-tls-fix';
    // Observe each individual attempt, before retry and cookie handling.
    dio.interceptors.insert(
      0,
      TvNetworkInterceptor(_write, enabled: () => enabled),
    );
    if (enabled) _start();
  }

  static Future<void> setEnabled(bool value) async {
    await GStorage.setting.put(_key, value);
    if (value) {
      _start();
    } else {
      _lifecycle?.dispose();
      _lifecycle = null;
      await _changes?.cancel();
      _changes = null;
      _link = 'unknown';
    }
  }

  static void _start() {
    _write('start $_config');
    _lifecycle ??= AppLifecycleListener(
      onPause: () => _write('pause'),
      onResume: () => _write('resume'),
    );
    // Transport type only. Never log SSID, address, or network identifiers.
    try {
      _changes ??= Connectivity().onConnectivityChanged.listen((links) {
        if (!enabled) return;
        _link = links.map((link) => link.name).join(',');
        _write('networkChanged');
      }, onError: (Object _) {});
    } catch (_) {
      // The TV may not implement connectivity events.
    }
  }

  static void _write(String message) {
    if (!enabled) return;
    final now = DateTime.now().toIso8601String().substring(0, 23);
    final line = '$now $message link=$_link';
    unawaited(_logcat(line));
    unawaited(
      _journal.append(line).catchError((Object _) {
        if (!_writeFailed) {
          _writeFailed = true;
          unawaited(_logcat('$now journalWriteFailed'));
        }
      }),
    );
  }

  static Future<void> _logcat(String line) async {
    try {
      await _channel.invokeMethod<void>('networkDiagnostic', line);
    } catch (_) {
      // An engine without an attached Activity has no Android method channel.
      debugPrint('PiliPlusNet $line');
    }
  }

  static Future<List<String>> read() async {
    try {
      final lines = await _journal.read();
      return [
        ...lines,
        if (_writeFailed) '未能保存部分记录，请从 ADB 查看 PiliPlusNet 日志。',
      ];
    } catch (_) {
      return ['无法读取网络记录，请从 ADB 查看 PiliPlusNet 日志。'];
    }
  }

  static Future<void> clear() async {
    await _journal.clear();
    _writeFailed = false;
  }
}

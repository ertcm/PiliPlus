import 'dart:io';

import 'package:PiliPlus/pages/tv/comment_editor.dart' show TvCommentReader;
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/permission_handler.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart' show showDialog;

bool get tvRequiresLocalNetworkPermission =>
    Platform.isAndroid && DeviceUtils.sdkInt >= 37;

/// Check only explicit local endpoints. Resolving user-entered hostnames here
/// could send a DNS query before the user has finished configuring the proxy.
/// A split DNS name can be authorized from Network settings instead.
bool tvIsLanEndpoint(String raw) {
  var host = raw.toLowerCase().trim();
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  if (host.isEmpty || host == 'localhost' || host.endsWith('.localhost')) {
    return false;
  }
  final ip = InternetAddress.tryParse(host);
  if (ip == null) {
    return host.endsWith('.local') ||
        host.endsWith('.lan') ||
        host.endsWith('.home.arpa') ||
        !host.contains('.') && !host.contains(':');
  }
  if (ip.isLoopback) return false;
  if (ip.isLinkLocal) return true;
  var bytes = ip.rawAddress;
  if (bytes.length == 16) {
    if (bytes[0] & 0xfe == 0xfc) return true;
    if (bytes[10] != 255 ||
        bytes[11] != 255 ||
        bytes.take(10).any((v) => v != 0)) {
      return false;
    }
    bytes = bytes.sublist(12);
  }
  return bytes[0] == 10 ||
      bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31 ||
      bytes[0] == 192 && bytes[1] == 168 ||
      bytes[0] == 169 && bytes[1] == 254;
}

/// Only called in response to selecting a local server or opening the
/// permission entry. Denial must never silently enable or replace a proxy.
Future<bool> tvAllowLocalEndpoint(BuildContext context, String? host) async {
  if (!tvRequiresLocalNetworkPermission ||
      host != null && !tvIsLanEndpoint(host)) {
    return true;
  }
  try {
    const permission = Permission.accessLocalNetwork;
    final status = await permission.status;
    if (!context.mounted) return false;
    if (status.isGranted) {
      if (host == null) SmartDialog.showToast('已允许访问局域网');
      return true;
    }
    final settings = status.isPermanentlyDenied || status.isRestricted;
    final result = await showDialog<int>(
      context: context,
      builder: (_) => TvCommentReader(
        title: '局域网访问权限',
        content:
            '连接局域网内的代理、空降助手或更新服务器需要此权限。普通在线播放不需要。'
            '${settings ? "\n\n请在系统应用设置中允许访问，返回后重新操作。" : ""}',
        actions: ['取消', settings ? '打开应用设置' : '申请权限'],
      ),
    );
    if (!context.mounted || result != 1) return false;
    if (settings) {
      if (!await openAppSettings() && context.mounted) {
        SmartDialog.showToast('请在系统应用设置中允许局域网访问');
      }
      return false;
    }
    final granted = (await permission.request()).isGranted;
    if (context.mounted && (!granted || host == null)) {
      SmartDialog.showToast(granted ? '已允许访问局域网' : '未获局域网权限，原有配置保持不变');
    }
    return granted;
  } catch (_) {
    if (context.mounted) SmartDialog.showToast('无法获取局域网权限，请检查系统应用设置');
    return false;
  }
}

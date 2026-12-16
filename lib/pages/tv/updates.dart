import 'dart:async';

import 'package:PiliPlus/pages/tv/social.dart' show tvQrDialog;
import 'package:url_launcher/url_launcher.dart';

import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:PiliPlus/pages/tv/update_manifest.dart';

const _device = MethodChannel('piliplus.tv/device');

Future<void> tvCapabilities(BuildContext ctx) => tvGuard(() async {
  final lines = await _device.invokeListMethod<String>('capabilities');
  final exo = tvPref('tv.engine', 0) == 1 || tvPref('tv.ipv4', false);
  final render = tvPref('tv.render', 0) == 0 ? 'SurfaceView' : 'TextureView';
  final engine = exo ? 'ExoPlayer · $render' : 'mpv · media_kit';
  if (!ctx.mounted) return;
  await readOnTv(
    ctx,
    '设备解码能力',
    ['播放内核    $engine', ...?lines].join('\n'),
    note: '系统声明的规格上限。实际帧率和掉帧请在播放信息中查看。',
  );
});

Future<HttpClientResponse> _get(HttpClient client, Uri uri) async {
  for (var i = 0; i < 5; i++) {
    if (!tvSecureUpdate(uri)) throw const FormatException('仅支持 HTTPS 更新地址');
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode == 200) return response;
    final next = response.headers.value('location');
    if (!response.isRedirect || next == null) {
      throw const FormatException('更新服务器未返回可用文件');
    }
    uri = uri.resolve(next);
    await response.drain<void>().timeout(const Duration(seconds: 10));
  }
  throw const FormatException('重定向过多');
}

Future<void> tvProject(BuildContext ctx) => tvGuard(() async {
  final choice = await chooseTv(ctx, '项目地址', [
    '扫码查看项目',
    '浏览器打开',
    '复制链接',
  ]);
  if (!ctx.mounted || choice == null) return;
  if (choice == 2) {
    await Clipboard.setData(const ClipboardData(text: tvProjectUrl));
    SmartDialog.showToast('项目地址已复制');
    return;
  }
  if (choice == 1) {
    try {
      if (await launchUrl(
        Uri.parse(tvProjectUrl),
        mode: LaunchMode.externalApplication,
      ))
        return;
    } catch (_) {}
    if (!ctx.mounted) return;
    SmartDialog.showToast('无法打开浏览器，请扫码查看');
  }
  await tvQrDialog(ctx, 'PiliPlus TV', tvProjectUrl, tvProjectUrl);
});

bool _checking = false;
Future<TvRelease> _fetchRelease(
  HttpClient client,
  Uri uri,
  String package,
) async {
  final body = <int>[];
  await for (final bytes in (await _get(
    client,
    uri,
  )).timeout(const Duration(seconds: 15))) {
    if (body.length + bytes.length > 65536) {
      throw const FormatException('更新清单过大');
    }
    body.addAll(bytes);
  }
  return TvRelease.from(
    jsonDecode(utf8.decode(body)),
    uri,
    package,
  );
}

Future<void> tvAutoUpdate(BuildContext ctx) async {
  const key = 'tv.autoChecked';
  final now = DateTime.now();
  final source = tvUpdateSource(tvPref('tv.updateFeed', ''));
  bool ready() =>
      ctx.mounted &&
      !_checking &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.of(ctx)?.isCurrent == true &&
      tvPref('tv.autoUpdate', true) &&
      source == tvUpdateSource(tvPref('tv.updateFeed', ''));
  if (!ready() || !tvCheckDue(now, tvPref(key, 0))) return;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final app = await PackageInfo.fromPlatform();
    final release = await _fetchRelease(
      client,
      Uri.parse(source),
      app.packageName,
    ).timeout(const Duration(seconds: 15));
    if (!ready()) return;
    if (release.code > int.parse(app.buildNumber)) {
      if (!ctx.mounted) return;
      await tvUpdate(ctx, pending: release);
    }
    await GStorage.setting.put(key, now.millisecondsSinceEpoch);
  } catch (_) {
    // Background checks stay silent and retry on the next launch.
  } finally {
    client.close(force: true);
  }
}

Future<void> tvUpdate(BuildContext ctx, {TvRelease? pending}) async {
  if (_checking) return;
  _checking = true;
  HttpClient? client;
  File? partial;
  try {
    final app = await PackageInfo.fromPlatform();
    if (!ctx.mounted) return;
    final current = int.parse(app.buildNumber);
    final dir = Directory('${(await getTemporaryDirectory()).path}/tv-updates');
    final finalFile = File('${dir.path}/next.apk');
    if (!ctx.mounted) return;
    const key = 'tv.updateFeed';
    final location = tvUpdateSource(tvPref(key, ''));
    final hasFile = finalFile.existsSync();
    final options = [
      location == tvGithubFeed ? '在线检查    GitHub · android-tv' : '在线检查    自定义源',
      '选择本地 APK',
      '更新地址',
      if (hasFile) '检查已下载的安装包',
      if (hasFile) '删除已下载的安装包',
    ];
    final i = pending != null
        ? 0
        : await chooseTv(ctx, '检查更新    ${app.version}+$current', options);
    if (!ctx.mounted || i == null) return;
    if (i == 4) {
      if (await tvConfirm(
        ctx,
        '清理安装包',
        '将删除已下载的更新文件，保留当前已安装版本。',
        accept: '清理',
      )) {
        await finalFile.delete();
      }
      return;
    }
    if (i == 2) {
      final action = await chooseTv(ctx, '更新地址', ['查看当前地址', '自定义地址', '恢复默认地址']);
      if (action == null || !ctx.mounted) return;
      if (action == 0) {
        await readOnTv(ctx, '更新地址', location);
        return;
      }
      if (action == 2) {
        await GStorage.setting.delete(key);
        SmartDialog.showToast('已恢复默认更新地址');
        return;
      }
      final value = await tvInput(
        ctx,
        '电视版更新地址',
        initial: location,
        hint: 'https://…/tv.json',
        validate: (s) => s.isEmpty || tvSecureUpdate(Uri.tryParse(s))
            ? null
            : '请填写 HTTPS 更新清单地址',
      );
      if (value == null || !ctx.mounted) return;
      if (value.trim().isEmpty) {
        await GStorage.setting.delete(key);
      } else {
        await GStorage.setting.put(key, value.trim());
      }
      SmartDialog.showToast('已保存');
      return;
    }
    if (!ctx.mounted) return;
    Stream<List<int>>? source;
    TvRelease? info;
    if (i == 0) {
      final uri = Uri.parse(location);
      client = HttpClient()
        ..badCertificateCallback = null
        ..connectionTimeout = const Duration(seconds: 12);
      if (pending == null) SmartDialog.showToast('正在检查更新');
      final release = info =
          pending ?? await _fetchRelease(client, uri, app.packageName);
      if (!ctx.mounted) return;
      if (release.code <= current) {
        SmartDialog.showToast('当前已是最新版本    ${app.version}+$current');
        return;
      }
      if (!await tvConfirm(
        ctx,
        '发现新版本    ${release.name}+${release.code}',
        '${release.notes}\n\n下载来源    ${release.apk.host}',
        accept: '下载安装包',
      )) {
        return;
      }
      SmartDialog.showToast('下载中，完成后会再次确认安装');
      source = (await _get(
        client,
        release.apk,
      )).timeout(const Duration(seconds: 35));
    } else if (i == 1) {
      final files = await FilePicker.pickFiles(
        type: .custom,
        allowedExtensions: const ['apk'],
      );
      if (files.isEmpty) return;
      source = files.first.readAsByteStream();
    }
    if (source != null) {
      await dir.create(recursive: true);
      partial = File('${dir.path}/next.part');
      var total = 0;
      final output = partial.openWrite();
      try {
        await output.addStream(
          source.map((chunk) {
            total += chunk.length;
            if (total > 512 * 1024 * 1024) throw const FormatException('安装包过大');
            return chunk;
          }),
        );
      } finally {
        await output.close();
      }
      await partial.rename(finalFile.path);
      partial = null;
    }
    final details = await _device.invokeMapMethod<String, dynamic>(
      'checkPackage',
    );
    if (details == null || !ctx.mounted) return;
    if (info != null &&
        (details['code'] != info.code || details['sha256'] != info.sha)) {
      await finalFile.delete();
      throw const FormatException('文件校验未通过，已取消更新');
    }
    if (!await tvConfirm(
      ctx,
      '安装电视版更新',
      '${app.version}+$current   →   ${details["version"]}+${details["code"]}\n\n已核对包名与签名。系统会继续确认安装。',
      accept: '安装',
    )) {
      return;
    }
    final text = await _device.invokeMethod<String>('installPackage', {
      'sha256': details['sha256'],
    });
    if (text != null) SmartDialog.showToast(text);
  } on PlatformException catch (e) {
    SmartDialog.showToast(e.message ?? '无法检查安装包');
  } on FormatException catch (e) {
    SmartDialog.showToast(e.message);
  } catch (_) {
    SmartDialog.showToast('更新失败，请检查网络、文件和剩余空间');
  } finally {
    client?.close(force: true);
    _checking = false;
    if (partial != null && partial.existsSync()) {
      try {
        await partial.delete();
      } catch (_) {}
    }
  }
}

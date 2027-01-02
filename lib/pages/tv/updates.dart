import 'dart:async';

import 'package:PiliPlus/pages/tv/local_network.dart';
import 'package:PiliPlus/pages/tv/update_page.dart';
import 'package:PiliPlus/utils/permission_handler.dart';
import 'package:PiliPlus/utils/device_utils.dart';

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
import 'package:PiliPlus/utils/path_utils.dart' show tmpDirPath;
import 'package:PiliPlus/pages/tv/update_manifest.dart';

const _device = MethodChannel('piliplus.tv/device');

Future<void> tvCapabilities(BuildContext ctx) => tvGuard(() async {
  final lines = await _device.invokeListMethod<String>('capabilities');
  final mpv = tvMpv.ensureLoaded() ? '可用 · API ${tvMpv.version}' : '未能加载';
  final exo = tvUsesExo;
  final render = tvRenderName;
  final engine = exo ? 'ExoPlayer · $render' : tvMpv.engineLabel;
  if (!ctx.mounted) return;
  await readOnTv(
    ctx,
    '设备解码能力',
    ['播放内核    $engine', 'mpv    $mpv', ...?lines].join('\n'),
    note: '系统声明的规格上限。实际帧率和掉帧请在播放信息中查看。',
  );
});

Future<HttpClientResponse> _get(HttpClient client, Uri uri) async {
  for (var i = 0; i < 5; i++) {
    if (!tvSecureUpdate(uri)) throw const FormatException('仅支持 HTTPS 更新地址');
    final request = await client.getUrl(uri);
    if (uri.toString() == tvGithubContents) {
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github.raw+json')
        ..set(HttpHeaders.userAgentHeader, 'PiliPlus-TV');
    }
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
      )) {
        return;
      }
    } catch (_) {}
    if (!ctx.mounted) return;
    SmartDialog.showToast('无法打开浏览器，请扫码查看');
  }
  await tvQrDialog(ctx, 'PiliPlus TV', tvProjectUrl, tvProjectUrl);
});

bool _checking = false;

// Never inherit an optional media/debug certificate override for APKs or feeds.
HttpClient _updateClient(int seconds) => HttpClient()
  ..badCertificateCallback = null
  ..connectionTimeout = Duration(seconds: seconds);

Future<TvRelease> _fetchRelease(
  HttpClient client,
  Uri uri,
  String package,
) async {
  final target = await _device.invokeMapMethod<String, dynamic>('updateTarget');
  return tvReadManifest(
    uri,
    package,
    (endpoint) async {
      final body = <int>[];
      await for (final bytes in (await _get(
        client,
        endpoint,
      )).timeout(const Duration(seconds: 15))) {
        if (body.length + bytes.length > 65536) {
          throw const FormatException('更新清单过大');
        }
        body.addAll(bytes);
      }
      return jsonDecode(utf8.decode(body));
    },
    sdk: target?['sdk'] as int?,
    abis: (target?['abis'] as List?)?.cast<String>() ?? const [],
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
  final client = _updateClient(10);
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

void bindTvUpdates(BuildContext context) {
  Future<bool> fromNotification() async {
    if (await _device.invokeMethod<bool>('consumeUpdateTap') != true) {
      return false;
    }
    if (context.mounted) await tvUpdate(context, fromNotice: true);
    return true;
  }

  _device.setMethodCallHandler((call) async {
    if (call.method == 'updateTap') await fromNotification();
  });
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (!context.mounted || await fromNotification() || !context.mounted) {
      return;
    }
    if ((await _state())['phase'] == 'active' || !context.mounted) return;
    await tvAutoUpdate(context);
  });
}

void unbindTvUpdates() => _device.setMethodCallHandler(null);

Future<Map<String, dynamic>> _state() async =>
    await _device.invokeMapMethod<String, dynamic>('updateState') ?? {};

int get _mode =>
    tvPref('tv.downloadMode', 0).clamp(0, tvDownloadModes.length - 1);

String get tvDefaultChannel => tvDownloadModes[_mode];

Future<void> tvChangeSource(BuildContext context) async {
  final index = await chooseTv(
    context,
    '下载源    自动模式优先使用 GitHub Releases',
    tvDownloadModes,
    initial: _mode,
  );
  if (index == null || !context.mounted) return;
  if (index == 3) {
    final text = await tvInput(
      context,
      '镜像目录（自动追加 APK 文件名）',
      hint: 'https://example.org/apks/',
      initial: tvPref('tv.downloadMirror', ''),
      validate: (s) {
        final uri = Uri.tryParse(s.trim());
        return tvSecureUpdate(uri) && !uri!.hasQuery
            ? null
            : '请填写不含查询参数的 HTTPS 目录';
      },
    );
    if (text == null || !context.mounted) return;
    if (!await tvAllowLocalEndpoint(context, Uri.parse(text.trim()).host) ||
        !context.mounted) {
      return;
    }
    await GStorage.setting.put('tv.downloadMirror', text.trim());
  }
  await GStorage.setting.put('tv.downloadMode', index);
  SmartDialog.showToast('下载源已设为「${tvDownloadModes[index]}」');
}

File _partial(Directory dir, TvRelease r) =>
    File('${dir.path}/resume-${r.sha}.apk');

TvRelease? _saved(File task, String source, PackageInfo app) {
  try {
    final json = jsonDecode(task.readAsStringSync());
    if (json['feed'] != source) return null;
    final release = TvRelease.from(json, Uri.parse(source), app.packageName);
    if (release.code > int.parse(app.buildNumber)) return release;
  } catch (_) {}
  return null;
}

Future<TvVerifiedApk> _online({
  required TvRelease? release,
  required List<Uri> urls,
  required bool attach,
  required ValueChanged<TvDownloadProgress> report,
  required bool Function() cancelled,
  required File task,
  required String location,
  required PackageInfo app,
}) async {
  if (!attach) {
    if (release == null) throw const FormatException('请重新检查更新');
    try {
      if (Platform.isAndroid && DeviceUtils.sdkInt < 29) {
        await Permission.storage.request();
      } else {
        await Permission.notification.request();
      }
    } catch (_) {}
    if (cancelled()) throw const FormatException('已取消');
    await task.parent.create(recursive: true);
    final staged = File('${task.path}.new');
    await staged.writeAsString(
      jsonEncode({
        'package': app.packageName,
        'feed': location,
        'versionCode': release.code,
        'versionName': release.name,
        'sha256': release.sha,
        'size': release.size,
        'apk': release.apk.toString(),
        'mirrors': release.mirrors.map((v) => v.toString()).toList(),
        'notes': release.notes,
      }),
      flush: true,
    );
    if (cancelled()) {
      if (staged.existsSync()) await staged.delete();
      throw const FormatException('已取消');
    }
    await staged.rename(task.path);
    if (cancelled()) throw const FormatException('已取消');
    await _device.invokeMethod<void>('updateStart', {
      'urls': urls.map((v) => v.toString()).toList(),
      'sha': release.sha,
      'code': release.code,
      'size': release.size ?? 0,
    });
  }
  while (!cancelled()) {
    final s = await _state();
    if (cancelled()) break;
    final String text = s['message'] ?? '';
    switch (s['phase']) {
      case 'done':
        if (release != null && !release.matchesPackage(s)) {
          throw const FormatException('下载的安装包与更新清单不符，请重新检查更新');
        }
        try {
          if (task.existsSync()) await task.delete();
        } catch (_) {}
        return (
          version: s['version'] as String,
          path: s['path'] as String,
          sha: s['sha256'] as String,
        );
      case 'active':
        report(
          TvDownloadProgress(
            s['bytes'] ?? 0,
            s['total'] ?? 0,
            speed: s['speed'] ?? 0,
            detail: text,
            source: s['source'] ?? '',
            running: true,
            notifications: s['notifications'] != false,
            verifying: text == '正在校验安装包',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 350));
      default:
        throw FormatException(text.isEmpty ? '下载已中断，可重新检查更新后续传' : text);
    }
  }
  throw const FormatException('已离开下载页');
}

Future<void> tvUpdate(
  BuildContext ctx, {
  TvRelease? pending,
  bool fromNotice = false,
}) async {
  if (_checking) return;
  _checking = true;
  HttpClient? client;
  try {
    final app = await PackageInfo.fromPlatform();
    if (!ctx.mounted) return;
    final current = int.parse(app.buildNumber);
    final dir = Directory('$tmpDirPath/tv-updates');
    final finalFile = File('${dir.path}/next.apk');
    if (!ctx.mounted) return;
    const key = 'tv.updateFeed';
    final location = tvUpdateSource(tvPref(key, ''));
    final task = File('${dir.path}/task.json');
    final saved = _saved(task, location, app);
    final part = saved == null ? null : _partial(dir, saved);
    final offset = part != null && part.existsSync() ? part.lengthSync() : 0;
    final state = await _state();
    final hasFile = finalFile.existsSync();
    final active = state['phase'] == 'active';
    if (!ctx.mounted) return;
    final options = <int, String>{
      0: location == tvGithubFeed
          ? '在线检查    GitHub · android-tv'
          : '在线检查    自定义源',
      if (offset > 0)
        5: '继续下载    ${saved!.name} · ${(offset / 1048576).toStringAsFixed(1)} MB 已保存',
      if (hasFile) 3: '检查已下载的安装包',
      if (hasFile) 9: '导出 APK 到 Download（安装器解析失败时）',
      6: '下载源    ${tvDownloadModes[_mode]}',
      1: '选择本地 APK',
      2: '更新地址',
      if (offset > 0) 7: '删除未完成的下载',
      if (hasFile) 4: '删除安装包缓存（保留 Download 副本）',
    };
    final int i;
    if (active) {
      i = 8;
    } else if (fromNotice && hasFile && state['phase'] != 'error') {
      i = 3;
    } else if (pending != null) {
      i = 0;
    } else {
      final choice = await chooseTv(
        ctx,
        '检查更新    ${app.version}',
        options.values.toList(),
      );
      if (!ctx.mounted || choice == null) return;
      i = options.keys.elementAt(choice);
    }
    if (i == 9) {
      if (DeviceUtils.sdkInt < 29 &&
          !(await Permission.storage.request()).isGranted) {
        SmartDialog.showToast('导出到下载目录需要存储权限');
        return;
      }
      SmartDialog.showToast('正在校验并导出安装包');
      final path = await _device.invokeMethod<String>('exportPackage');
      if (ctx.mounted && path != null) {
        await readOnTv(ctx, '安装包已导出', path, note: '请从文件管理器打开此文件安装。');
      }
      return;
    }
    if (i == 6) {
      await tvChangeSource(ctx);
      return;
    }
    if (i == 7) {
      if (await tvConfirm(ctx, '删除未完成的下载', '将删除已保存的下载进度。', accept: '删除')) {
        if (part != null && part.existsSync()) await part.delete();
        if (task.existsSync()) await task.delete();
      }
      return;
    }
    if (i == 4) {
      if (await tvConfirm(
        ctx,
        '清理安装包',
        '将删除已下载的更新文件，保留当前已安装版本。',
        accept: '清理',
      )) {
        await finalFile.delete();
        await _device.invokeMethod<void>('updateDismiss');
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
        if (!await tvAllowLocalEndpoint(ctx, Uri.parse(value.trim()).host) ||
            !ctx.mounted) {
          return;
        }
        await GStorage.setting.put(key, value.trim());
      }
      SmartDialog.showToast('已保存');
      return;
    }
    if (!ctx.mounted) return;
    TvRelease? info;
    Stream<List<int>> Function()? local;
    if (i == 0) {
      if (pending == null &&
          (!await tvAllowLocalEndpoint(ctx, Uri.parse(location).host) ||
              !ctx.mounted)) {
        return;
      }
      client = _updateClient(12);
      if (pending == null) SmartDialog.showToast('正在检查更新');
      info =
          pending ??
          await _fetchRelease(
            client,
            Uri.parse(location),
            app.packageName,
          ).timeout(const Duration(seconds: 35));
      if (!ctx.mounted) return;
      if (info.code <= current) {
        SmartDialog.showToast('当前已是最新版本    ${app.version}');
        return;
      }
    } else if (i == 1) {
      final files = await FilePicker.pickFiles(
        type: .custom,
        allowedExtensions: const ['apk'],
      );
      if (files.isEmpty) return;
      local = () => files.first.readAsByteStream();
    }
    if (!ctx.mounted) return;
    // Service state does not survive a process restart. Validate the file
    // again with PackageManager and the digest from the current manifest.
    TvVerifiedApk? ready;
    if (info != null && hasFile && !active) {
      try {
        final details = await _device.invokeMapMethod<String, dynamic>(
          'checkPackage',
          {'staged': false},
        );
        if (info.matchesPackage(details)) {
          ready = (
            version: details!['version'] as String,
            path: details['path'] as String? ?? finalFile.path,
            sha: info.sha,
          );
        }
      } catch (_) {
        // Missing, older and invalid files can be replaced by a new download.
      }
    }
    if (!ctx.mounted) return;
    final cached = ready != null;
    final release = i == 5 || active
        ? saved
        : cached
        ? null
        : info;
    final online = release != null || active;
    final choices = <int, List<Uri>>{};
    if (release != null) {
      final official = location == tvGithubFeed;
      final mirror = tvPref('tv.downloadMirror', '');
      for (final mode in [0, 1, 2, 4, 3]) {
        if (mode == 2 && !official || mode == 3 && mirror.isEmpty) continue;
        final urls = tvDownloadUrls(release, mode, mirror, official: official);
        if (urls.isEmpty ||
            mode == 2 && urls.first.host != 'github.com' ||
            mode == 3 && urls.first.host != Uri.tryParse(mirror)?.host) {
          continue;
        }
        choices[mode] = mode == 0 ? urls : [urls.first];
      }
    }
    var selected = choices.containsKey(_mode) ? _mode : 0;
    final unavailable = !choices.containsKey(_mode);
    var attach = active;
    if (i == 3 || cached) await _device.invokeMethod<void>('updateDismiss');
    if (!ctx.mounted || (!fromNotice && ModalRoute.isCurrentOf(ctx) != true)) {
      return;
    }
    await showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => TvUpdatePage(
        title: active
            ? (saved != null && state['code'] == saved.code
                  ? '正在更新    ${saved.name}'
                  : '正在更新')
            : release == null
            ? '检查安装包'
            : '发现新版本    ${release.name}',
        notes: release == null
            ? ''
            : '${unavailable ? "默认渠道暂不可用，请确认本次渠道。\n" : ""}${release.notes}\n校验通过后自动打开系统安装器。',
        channel: choices.isEmpty ? null : () => tvDownloadModes[selected],
        changeChannel: () async {
          final list = choices.keys.toList();
          final pick = await chooseTv(ctx, '本次下载渠道 · 不改变默认设置', [
            for (final id in list)
              '${tvDownloadModes[id]} · ${choices[id]!.first.host}',
          ], initial: list.indexOf(selected));
          if (pick != null) selected = list[pick];
        },
        online: online,
        background: online,
        resume: active || i == 5,
        onBackground: () => SmartDialog.showToast('正在后台下载，可从「检查更新」查看进度'),
        abort: () {
          if (online) unawaited(_device.invokeMethod<void>('updatePause'));
        },
        prepare: (report, cancelled) {
          if (ready case final file?) return Future.value(file);
          if (!online) {
            return _localPackage(dir, finalFile, local, cancelled, report);
          }
          final resume = attach;
          attach = false;
          return _online(
            release: release,
            urls: choices[selected] ?? const [],
            attach: resume,
            report: report,
            cancelled: cancelled,
            task: task,
            location: location,
            app: app,
          );
        },
        install: (sha, chooser) async {
          await _device.invokeMethod<void>('updateDismiss');
          return _device.invokeMethod<String>('installPackage', {
            'sha256': sha,
            'chooser': chooser,
          });
        },
      ),
    );
  } on PlatformException catch (e) {
    SmartDialog.showToast(e.message ?? '无法检查安装包');
  } on FormatException catch (e) {
    SmartDialog.showToast(e.message);
  } catch (_) {
    SmartDialog.showToast('更新失败，请检查网络、文件和剩余空间');
  } finally {
    client?.close(force: true);
    _checking = false;
  }
}

Future<TvVerifiedApk> _localPackage(
  Directory dir,
  File target,
  Stream<List<int>> Function()? local,
  bool Function() cancelled,
  ValueChanged<TvDownloadProgress> report,
) async {
  void checkActive() {
    if (cancelled()) throw const FormatException('已取消');
  }

  File? staged;
  try {
    if (local != null) {
      await dir.create(recursive: true);
      staged = File('${dir.path}/incoming.apk');
      final output = staged.openWrite();
      var received = 0;
      final clock = Stopwatch()..start();
      report(const TvDownloadProgress(0, 0, copying: true));
      try {
        await output.addStream(
          local().timeout(const Duration(seconds: 30)).map((chunk) {
            checkActive();
            received += chunk.length;
            if (received > 512 * 1024 * 1024) {
              throw const FormatException('安装包过大');
            }
            if (clock.elapsedMilliseconds >= 250) {
              report(TvDownloadProgress(received, 0, copying: true));
              clock.reset();
            }
            return chunk;
          }),
        );
      } finally {
        await output.close();
      }
    }
    checkActive();
    report(const TvDownloadProgress(0, 0, verifying: true));
    final details = await _device.invokeMapMethod<String, dynamic>(
      'checkPackage',
      {'staged': staged != null},
    );
    checkActive();
    if (details == null) throw const FormatException('无法检查安装包');
    if (staged != null) await staged.rename(target.path);
    return (
      version: details['version'] as String,
      path: staged == null
          ? details['path'] as String? ?? target.path
          : target.path,
      sha: details['sha256'] as String,
    );
  } finally {
    if (staged != null && staged.existsSync()) {
      try {
        await staged.delete();
      } catch (_) {}
    }
  }
}

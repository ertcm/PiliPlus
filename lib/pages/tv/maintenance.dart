import 'dart:convert';

import 'package:PiliPlus/pages/tv/update_manifest.dart';

import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:PiliPlus/utils/storage_utils.dart';

import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:PiliPlus/pages/tv/preferences.dart';

import 'package:flutter/services.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/pages/tv/block_settings.dart';
import 'package:PiliPlus/pages/tv/exit_history.dart';
import 'package:PiliPlus/pages/tv/shelf.dart';
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/http/tv_network_diagnostics.dart';
import 'package:PiliPlus/services/tv_network_log.dart';
import 'package:PiliPlus/utils/cache_manager.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

String _mb(num n) => '${(n / 1048576).toStringAsFixed(1)} MB';

Future<void> tvStorage(BuildContext ctx) => tvGuard(() async {
  final service = Get.find<DownloadService>();
  while (ctx.mounted) {
    await service.waitForInitialization;
    final size = CacheManager.manager.getTotalLength();
    final used = await service.bytesOnDisk();
    if (!ctx.mounted) return;
    final i = await chooseTv(ctx, '缓存管理', [
      '缓存目录   ${_mb(used)}'
          '${downloadPath != (Pref.downloadPath ?? defaultDownloadRoot) ? ' · 原目录不可用，暂用备用目录' : ''}',
      '最大图片缓存大小   ${_mb(Pref.maxCacheSize)}',
      '清除图片缓存   ${_mb(size)}',
      '查看目录和用量',
    ]);
    if (i == null || !ctx.mounted) return;
    if (i == 0) {
      if (service.waitDownloadQueue.isNotEmpty ||
          service.curDownload.value != null) {
        SmartDialog.showToast('请先完成或移除缓存任务');
        continue;
      }
      List<Directory>? ext;
      try {
        ext = await getExternalStorageDirectories();
      } catch (_) {
        // Keep internal storage available without an external volume provider.
      }
      if (!ctx.mounted) return;
      final paths = {
        defaultDownloadRoot,
        defDownloadPath,
        for (final dir in ext ?? <Directory>[])
          p.join(dir.path, 'PiliPlusTV', 'download'),
      }.toList();
      final option = await chooseTv(ctx, '缓存目录', [
        '默认目录    $defaultDownloadRoot',
        for (final path in paths.skip(1))
          path == defDownloadPath ? '应用内部目录    $path' : path,
        '选择其他目录',
      ]);
      if (option == null || !ctx.mounted) continue;
      String? next;
      if (option == paths.length) {
        final uri = await FilePicker.pickDirectory();
        if (uri == null || !ctx.mounted) continue;
        if (uri.hasScheme && !uri.isScheme('file')) {
          SmartDialog.showToast('该目录无法直接写入，请选择应用目录或其它本地目录');
          continue;
        }
        next = uri.toFilePath();
      } else {
        next = paths[option];
      }
      if (!ctx.mounted ||
          next == downloadPath &&
              (Pref.downloadPath ?? defaultDownloadRoot) == next) {
        continue;
      }
      if (!await tvConfirm(
        ctx,
        '更改缓存目录',
        '新目录\n$next\n\n旧文件仍保留在原目录，切换回来即可重新读取。',
        accept: '确认切换',
      )) {
        continue;
      }
      if (service.waitDownloadQueue.isNotEmpty ||
          service.curDownload.value != null) {
        continue;
      }
      if (!await canUseDownloadRoot(next, create: true)) {
        SmartDialog.showToast('目录不可用或没有写入权限，已保留原目录');
        continue;
      }
      if (next == defaultDownloadRoot) {
        await GStorage.setting.delete(SettingBoxKey.downloadPath);
      } else {
        await GStorage.setting.put(SettingBoxKey.downloadPath, next);
      }
      downloadPath = next;
      service.initDownloadList();
    } else if (i == 1) {
      final value = await tvInput(
        ctx,
        '最大图片缓存大小（MB）',
        initial: (Pref.maxCacheSize ~/ 1048576).toString(),
        keyboard: TextInputType.number,
        validate: (s) {
          final n = int.tryParse(s);
          return n != null && n >= 16 && n <= 32768
              ? null
              : '范围为 16 到 32768 MB';
        },
      );
      if (value != null) {
        await GStorage.setting.put(
          SettingBoxKey.maxCacheSize,
          int.parse(value) * 1048576,
        );
        SmartDialog.showToast('重启后生效');
      }
    } else if (i == 2) {
      if (await tvConfirm(
        ctx,
        '清除图片缓存',
        '将清除图片磁盘缓存和内存缓存，保留离线视频和观看记录。',
        accept: '清除',
      )) {
        await CacheManager.manager.emptyCache();
        PaintingBinding.instance.imageCache.clear();
      }
    } else {
      await readOnTv(
        ctx,
        '缓存目录与容量',
        '离线视频   ${_mb(used)}\n$downloadPath\n\n图片磁盘缓存   ${_mb(size)}\n${CacheManager.manager.cacheDir}\n\n图片内存缓存   ${_mb(PaintingBinding.instance.imageCache.currentSizeBytes)}',
      );
    }
  }
});

Future<void> _output(BuildContext ctx, File file, String data) async {
  final dest = await chooseTv(ctx, '保存文件', ['选择保存位置', '保存到应用目录']);
  if (dest == null || !ctx.mounted) return;
  if (dest == 0) {
    await StorageUtils.saveBytes2File(
      name: p.basename(file.path),
      bytes: Uint8List.fromList(utf8.encode(data)),
    );
    return;
  }
  if (file.existsSync() &&
      !await tvConfirm(ctx, '覆盖已有文件？', file.path, accept: '覆盖')) {
    return;
  }
  await file.writeAsString(data, flush: true);
  if (ctx.mounted) await readOnTv(ctx, '已保存到本机', file.path);
}

const tvLogMenuValue = tvNetworkDiagnosticBuild ? '网络诊断版' : '查看与导出';

Future<void> tvLogs(BuildContext ctx) => tvGuard(() async {
  var focus = 0;
  final file = await LoggerUtils.getLogsPath();
  while (ctx.mounted) {
    final length = await file.length();
    if (!ctx.mounted) return;
    final selected = await chooseTv(ctx, '日志管理', [
      if (tvNetworkDiagnosticBuild) ...[
        '查看网络诊断',
        '记录网络诊断    ${TvNetworkLog.enabled ? "开" : "关"}',
      ],
      '记录错误日志    ${Pref.enableLog ? "开" : "关"}',
      '最近错误    ${_mb(length)}',
      '系统记录的异常退出',
      '导出错误摘要',
      '导出完整诊断日志（脱敏）',
      '清空应用日志',
    ], initial: focus);
    if (selected == null || !ctx.mounted) return;
    focus = selected;
    if (tvNetworkDiagnosticBuild && selected == 0) {
      final network = await TvNetworkLog.read();
      if (!ctx.mounted) return;
      await readOnTv(
        ctx,
        '网络诊断 · PiliPlusNet',
        network.isEmpty
            ? '暂无记录。请开启「记录网络诊断」，再打开推荐和热门。'
            : network.reversed.take(36).join('\n\n'),
        note: '最新在前。相同编号对应一次请求。可在「导出完整诊断日志」保存记录。',
      );
      continue;
    }
    if (tvNetworkDiagnosticBuild && selected == 1) {
      await TvNetworkLog.setEnabled(!TvNetworkLog.enabled);
      SmartDialog.showToast(TvNetworkLog.enabled ? '已开启网络诊断' : '已停止记录网络诊断');
      continue;
    }
    final i = selected - (tvNetworkDiagnosticBuild ? 2 : 0);
    if (i == 0) {
      await GStorage.setting.put(SettingBoxKey.enableLog, !Pref.enableLog);
      SmartDialog.showToast('重启后生效');
      continue;
    }
    if (i == 2) {
      final history = await tvExitHistory();
      if (!ctx.mounted) return;
      await readOnTv(ctx, '系统记录的异常退出', history, note: tvExitNote);
      continue;
    }
    if (i == 5) {
      if (await tvConfirm(
        ctx,
        '清空应用日志',
        tvNetworkDiagnosticBuild
            ? '删除应用内错误记录和网络诊断，无法恢复。系统退出记录会保留。'
            : '删除应用内错误记录，无法恢复。系统退出记录会保留。',
        accept: '清空',
      )) {
        if (tvNetworkDiagnosticBuild) await TvNetworkLog.clear();
        SmartDialog.showToast(await LoggerUtils.clearLogs() ? '已清空' : '清空失败');
      }
      continue;
    }
    final detailed = i == 4;
    final lines = <String>[];
    final chunks = file
        .openRead(detailed ? 0 : math.max(0, length - 512 * 1024))
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
    await for (final line in chunks) {
      try {
        final data = jsonDecode(line);
        if (data is Map) lines.add(tvLogRecord(data, detailed: detailed));
      } catch (_) {}
    }
    if (!ctx.mounted) return;
    if (lines.isEmpty && !detailed) {
      SmartDialog.showToast('暂无错误日志');
      continue;
    }
    var body = lines.reversed.take(40).join('\n\n');
    if (i == 1) {
      await readOnTv(ctx, '最近错误', body);
      continue;
    }
    if (detailed) {
      final app = await PackageInfo.fromPlatform();
      final info = await DeviceInfoPlugin().androidInfo;
      final network = tvNetworkDiagnosticBuild
          ? await TvNetworkLog.read()
          : const <String>[];
      final exo = tvUsesExo;
      body = [
        'PiliPlus TV ${app.version}',
        '${info.manufacturer}  ${info.model}   Android ${info.version.release} (API ${info.version.sdkInt})',
        '主板  ${info.board}   硬件平台  ${info.hardware}',
        'ABI  ${info.supportedAbis.join(" / ")}',
        '当前内核设置  ${tvMpv.engineLabel}',
        if (exo) '渲染偏好  $tvRenderName',
        '应用错误记录  ${lines.length}',
        '系统记录的异常退出',
        tvExitNote,
        await tvExitHistory(),
        '',
        if (tvNetworkDiagnosticBuild) ...[
          '网络诊断版 · PiliPlusNet    ${network.length} 行',
          '',
          ...network,
        ],
        '',
        lines.join('\n\n'),
      ].join('\n');
    }
    if (!ctx.mounted ||
        !await tvConfirm(
          ctx,
          detailed ? '导出完整诊断日志' : '导出错误摘要',
          detailed && tvNetworkDiagnosticBuild
              ? '包含设备信息、错误位置、系统退出时间、类别和已记录的内核，以及最近的首页请求诊断。不含 Cookie 值、请求参数和响应原文。'
              : detailed
              ? '包含设备型号、主板、系统、当前内核、系统退出时间、类别和已记录的内核、应用错误时间、类型及代码位置。已移除原始请求和异常消息。'
              : '仅导出最近 40 条异常的类型、时间和应用代码位置。',
          accept: '导出',
        )) {
      continue;
    }
    final dir =
        await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    if (ctx.mounted) {
      await _output(
        ctx,
        File(
          p.join(
            dir.path,
            'PiliPlus-TV-${DateTime.now().millisecondsSinceEpoch}.txt',
          ),
        ),
        body,
      );
    }
  }
});

Future<void> tvTransfer(BuildContext ctx) => tvGuard(() async {
  final dir =
      await getExternalStorageDirectory() ??
      await getApplicationDocumentsDirectory();
  final file = File(p.join(dir.path, 'PiliPlus-TV-layout.json'));
  if (!ctx.mounted) return;
  final choice = await chooseTv(ctx, '导入 / 导出配置', [
    '导出配置',
    '从文件导入',
    '从应用目录导入',
    '查看配置文件位置',
  ]);
  if (choice == null || !ctx.mounted) return;
  if (choice == 3) {
    await readOnTv(ctx, '配置文件位置', file.path);
    return;
  }
  if (choice == 0) {
    final data = tvLayoutData(GStorage.setting.toMap());
    final video = tvVideoData(GStorage.video.toMap());
    if (!await tvConfirm(
          ctx,
          '导出配置',
          '导出 ${data.length + video.length} 项偏好，包含布局、遥控器、主题、播放、弹幕、字幕、网络参数和手动固定的搜索词。\n不含登录信息、历史记录、服务器、代理或个人标识。',
          accept: '导出',
        ) ||
        !ctx.mounted) {
      return;
    }
    await _output(
      ctx,
      file,
      jsonEncode({'schema': 2, 'preferences': data, 'video': video}),
    );
    return;
  }
  final String raw;
  if (choice == 1) {
    final files = await FilePicker.pickFiles(
      type: .custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in files.first.readAsByteStream()) {
      if (bytes.length + chunk.length > 131072) {
        SmartDialog.showToast('配置文件过大');
        return;
      }
      bytes.add(chunk);
    }
    raw = utf8.decode(bytes.takeBytes());
  } else {
    if (!file.existsSync() || await file.length() > 131072) {
      SmartDialog.showToast('应用目录中没有有效配置');
      return;
    }
    raw = await file.readAsString();
  }
  final json = jsonDecode(raw);
  if (json is! Map ||
      !const [1, 2].contains(json['schema']) ||
      json['preferences'] is! Map) {
    SmartDialog.showToast('无法读取此配置');
    return;
  }
  final data = tvLayoutData(json['preferences']);
  final video = tvVideoData(
    json['schema'] == 2 && json['video'] is Map ? json['video'] : const {},
  );
  if (data.isEmpty && video.isEmpty) {
    SmartDialog.showToast('没有可导入的设置');
    return;
  }
  if (!ctx.mounted) return;
  if (await tvConfirm(
    ctx,
    '导入配置',
    '将覆盖 ${data.length + video.length} 项偏好，其他数据保留。重启后全部生效。',
    accept: '导入',
  )) {
    await GStorage.video.putAll(video);
    await GStorage.setting.putAll(data);
    SmartDialog.showToast('已导入，请重启应用');
  }
});

Future<void> tvDecoders(BuildContext ctx) => tvGuard(() async {
  final list = await const MethodChannel('piliplus.tv/device')
      .invokeListMethod<String>('decoders');
  if (ctx.mounted) {
    await readOnTv(
      ctx,
      '设备解码器',
      list?.join('\n') ?? '无法获取解码器信息',
      note: 'Android 提供的解码器列表，实际播放取决于片源和设备。',
    );
  }
});

Future<void> tvDevice(BuildContext ctx) => tvGuard(() async {
  final info = await DeviceInfoPlugin().androidInfo;
  final app = await PackageInfo.fromPlatform();
  if (!ctx.mounted) return;
  final size = View.of(ctx).physicalSize;
  await readOnTv(
    ctx,
    '设备信息',
    'PiliPlus TV    ${app.version}\n${info.manufacturer}  ${info.model}\nAndroid ${info.version.release}    API ${info.version.sdkInt}\n主板    ${info.board}   ·   ${info.hardware}\n处理器    ${info.supportedAbis.join(" / ")}\n内存    ${info.physicalRamSize} MB\n界面运行模式    ${TvLook.interfaceLabel}${TvLook.interfaceMode == 0 ? "（自动）" : ""}\n屏幕    ${size.width.round()} × ${size.height.round()}\n默认内核    ${tvMpv.engineLabel}\n\n电视版项目    $tvProjectUrl\n上游    github.com/bggRGjQaUbCoE/PiliPlus',
  );
});

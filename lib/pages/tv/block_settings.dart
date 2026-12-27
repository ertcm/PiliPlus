import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/pages/tv/local_network.dart';
import 'package:PiliPlus/pages/tv/comment_editor.dart' show TvCommentReader;
import 'package:PiliPlus/pages/tv/segment_logic.dart';
import 'package:PiliPlus/pages/tv/text_input.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

export 'package:PiliPlus/pages/tv/text_input.dart';

Future<void> showBlockStats(BuildContext context) async {
  final result = SponsorBlock.userInfo(const [
    'viewCount',
    'minutesSaved',
    'segmentCount',
  ]);
  await showDialog<void>(
    context: context,
    builder: (ctx) => Remote(
      onKey: (key) {
        if (key == TvKey.back || key == TvKey.ok || key == TvKey.left) {
          Navigator.pop(ctx);
        }
      },
      child: TvStage(
        child: Center(
          child: Container(
            width: 510,
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '您的信息',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: tvAccent(ctx),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  Uri.parse(Pref.blockServer).host,
                  style: const TextStyle(color: soft),
                ),
                const SizedBox(height: 22),
                FutureBuilder(
                  future: result,
                  builder: (_, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    final data = snapshot.data?.dataOrNull;
                    if (data == null) {
                      return Text(snapshot.data?.toString() ?? '暂时无法获取统计');
                    }
                    return Row(
                      children: [
                        for (final (label, value) in [
                          ('贡献片段', '${data.segmentCount}'),
                          ('帮助跳过', '${data.viewCount} 次'),
                          (
                            '节省时间',
                            '${data.minutesSaved.toStringAsFixed(1)} 分钟',
                          ),
                        ])
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FittedBox(
                                  child: Text(
                                    value,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  style: const TextStyle(color: soft),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 26),
                const Text(
                  '按本机空降助手用户 ID 统计，与哔哩哔哩账号独立。',
                  style: TextStyle(color: soft, fontSize: 14),
                ),
                const SizedBox(height: 20),
                TvButton('返回', focused: true, onTap: () => Navigator.pop(ctx)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

bool get canChooseBlockRoute => SponsorBlock.supportsRouteChoice;

String get blockRouteLabel => SponsorBlock.preferV6
    ? '优先 IPv6 · IPv4 备用'
    : SponsorBlock.tvNetwork?.ipv4Only == true
    ? '跟随设置 · 仅 IPv4'
    : '跟随设置 · 自动';

Future<bool> chooseBlockRoute(BuildContext context) async {
  if (!canChooseBlockRoute) return false;
  final selected = await chooseTv(
    context,
    '仅更改空降助手的网络线路',
    [
      SponsorBlock.tvNetwork?.ipv4Only == true
          ? '跟随网络设置（仅 IPv4）'
          : '跟随网络设置（自动）',
      '优先 IPv6，IPv4 备用（不影响视频播放）',
    ],
    initial: SponsorBlock.preferV6 ? 1 : 0,
  );
  if (selected == null || !context.mounted || !canChooseBlockRoute) {
    return false;
  }
  final value = selected == 1;
  if (value == SponsorBlock.preferV6) return false;
  await GStorage.setting.put(SponsorBlock.preferV6Key, value);
  SponsorBlock.setPreferV6(value);
  SmartDialog.showToast('空降助手 · $blockRouteLabel');
  return true;
}

Future<void> showBlockDiagnostics(BuildContext context) async {
  final host = Uri.tryParse(Pref.blockServer)?.host;
  if (host == null ||
      !await tvAllowLocalEndpoint(context, host) ||
      !context.mounted) {
    return;
  }
  final recent = SponsorBlock.recentResults;
  final report = SponsorBlock.diagnose();
  await showDialog<int>(
    context: context,
    builder: (_) => FutureBuilder<String>(
      future: report,
      builder: (_, snapshot) => TvCommentReader(
        title: '空降助手 · 连接诊断 · 2.4.1',
        content: snapshot.hasError
            ? '无法检测，请检查服务器地址'
            : snapshot.data ??
                  [
                    if (recent.isNotEmpty) recent,
                    '正在检查域名解析、网络连接、安全握手和服务器响应…\n\n最多约 40 秒，可按返回键退出。',
                  ].join('\n\n'),
        note:
            '${canChooseBlockRoute ? '$blockRouteLabel\n' : ''}仅查询服务状态，不提交投票或用户 ID',
        actions: const ['返回'],
      ),
    ),
  );
}

Future<void> editBlockServer(BuildContext context) async {
  final i = await chooseTv(context, '服务器地址', [
    '服务器状态',
    '服务器地址',
    '重置 · ${HttpString.sponsorBlockBaseUrl}',
    '连接诊断',
  ]);
  if (i == null || !context.mounted) return;
  if (i == 3) return showBlockDiagnostics(context);
  if (i == 0) {
    final host = Uri.tryParse(Pref.blockServer)?.host;
    if (host != null &&
        (!await tvAllowLocalEndpoint(context, host) || !context.mounted)) {
      return;
    }
    final status = await SponsorBlock.uptimeStatus();
    SmartDialog.showToast(status.isSuccess ? '空降助手服务器在线' : '状态查询失败 · $status');
    return;
  }
  String server = HttpString.sponsorBlockBaseUrl;
  if (i == 1) {
    final input = await tvInput(
      context,
      '服务器地址',
      initial: Pref.blockServer,
      keyboard: TextInputType.url,
      validate: (s) =>
          normalizeBlockServer(s) == null ? '请输入有效的 HTTPS 地址' : null,
    );
    if (!context.mounted || input == null) return;
    server = normalizeBlockServer(input)!;
  }
  if (server == Pref.blockServer) return;
  if (await chooseTv(context, '视频标识和空降贡献将发送到所选服务器', ['取消', '使用 $server']) !=
      1) {
    return;
  }
  if (!context.mounted ||
      !await tvAllowLocalEndpoint(context, Uri.parse(server).host) ||
      !context.mounted) {
    return;
  }
  await GStorage.setting.put(SettingBoxKey.blockServer, server);
  AccountManager.blockServer = Pref.blockServer;
  SmartDialog.showToast('空降助手服务器已更新');
}

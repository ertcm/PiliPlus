import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/pages/tv/segment_logic.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/accounts/account_manager/account_mgr.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<String?> tvInput(
  BuildContext context,
  String title, {
  String initial = '',
  String? hint,
  String? Function(String text)? validate,
  TextInputType keyboard = TextInputType.text,
  int? maxLength,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _Input(
      title: title,
      initial: initial,
      hint: hint,
      keyboard: keyboard,
      validate: validate,
      maxLength: maxLength,
    ),
  );
}

class _Input extends StatefulWidget {
  const _Input({
    required this.title,
    required this.initial,
    this.hint,
    this.validate,
    required this.keyboard,
    this.maxLength,
  });
  final String title, initial;
  final String? hint;
  final String? Function(String text)? validate;
  final TextInputType keyboard;
  final int? maxLength;
  @override
  State<_Input> createState() => _InputState();
}

class _InputState extends State<_Input> {
  late final input = TextEditingController(text: widget.initial)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initial.length,
    );
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void submit() {
    final text = input.text.trim();
    final problem = widget.validate?.call(text);
    if (problem != null) {
      setState(() => error = problem);
    } else {
      Navigator.pop(context, text);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: TextField(
        autofocus: true,
        controller: input,
        maxLength: widget.maxLength,
        textInputAction: TextInputAction.done,
        keyboardType: widget.keyboard,
        autocorrect: false,
        enableSuggestions: false,
        onSubmitted: (_) => submit(),
        decoration: InputDecoration(
          hintText: widget.hint,
          errorText: error,
          suffixIcon: IconButton(
            onPressed: submit,
            icon: const Icon(Icons.done),
          ),
        ),
      ),
    ),
  );
}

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

Future<void> editBlockServer(BuildContext context) async {
  final i = await chooseTv(context, '服务器地址', [
    '服务器状态',
    '服务器地址',
    '重置 · ${HttpString.sponsorBlockBaseUrl}',
  ]);
  if (i == null || !context.mounted) return;
  if (i == 0) {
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
  await GStorage.setting.put(SettingBoxKey.blockServer, server);
  AccountManager.blockServer = Pref.blockServer;
  SmartDialog.showToast('空降助手服务器已更新');
}

import 'dart:async';

import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/common/dial_prefix.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/tv/text_input.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

/// Reuse the upstream HD QR flow. A request belongs only to the currently
/// displayed code. The next poll starts after the previous one completes.
class TvLogin extends StatefulWidget {
  const TvLogin({super.key});
  @override
  State<TvLogin> createState() => _TvLoginState();
}

class _TvLoginState extends State<TvLogin> {
  final login = Get.put(LoginPageController());
  static const modes = ['扫码', '密码', '短信', 'Cookie'];
  int request = 0, mode = 0, row = 0;
  int get rows => const [1, 3, 5, 2][mode];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    login.didChangeDependencies(context);
  }

  bool saving = false;
  String? url;
  String message = '';
  Timer? poll;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    request++;
    poll?.cancel();
    Get.delete<LoginPageController>();
    super.dispose();
  }

  Future<void> refresh() async {
    if (saving) return;
    final id = ++request;
    poll?.cancel();
    setState(() {
      url = null;
      message = '正在获取二维码…';
    });
    try {
      final code = (await LoginHttp.getHDcode()).data;
      if (!mounted || id != request) return;
      setState(() {
        url = code.url;
        message = '等待扫码';
      });
      final expiry = DateTime.now().add(const Duration(minutes: 3));
      Future<void> check() async {
        if (!mounted || id != request) return;
        try {
          final result = await LoginHttp.codePoll(code.authCode);
          if (!mounted || id != request) return;
          if (result['status'] == true) {
            setState(() {
              saving = true;
              message = '正在登录…';
            });
            final data = result['data'];
            await login.setAccount(
              data['token_info'] ?? data,
              data['cookie_info']['cookies'],
            );
            if (mounted) Navigator.pop(context);
            return;
          }
          if (result['code'] == 86038 || DateTime.now().isAfter(expiry)) {
            setState(() {
              url = null;
              message = '二维码已过期，请刷新';
            });
            return;
          }
          setState(
            () => message = result['code'] == 86090 ? '已扫码，请在手机上确认' : '等待扫码',
          );
          poll = Timer(const Duration(seconds: 2), check);
        } catch (_) {
          if (mounted && id == request) {
            setState(() {
              saving = false;
              message = '登录未完成，请刷新后重试';
              url = null;
            });
          }
        }
      }

      poll = Timer(const Duration(seconds: 2), check);
    } catch (_) {
      if (mounted && id == request) setState(() => message = '二维码加载失败，请刷新');
    }
  }

  void changeMode(int next) {
    if (saving || next == mode) return;
    poll?.cancel();
    request++;
    setState(() {
      mode = next;
      row = 0;
      url = null;
      message = '';
    });
    if (mode == 0) refresh();
  }

  Future<void> _edit(
    String label,
    TextEditingController controller, {
    bool secret = false,
    bool number = false,
  }) async {
    final value = await tvInput(
      context,
      label,
      initial: controller.text,
      secret: secret,
      trim: false,
      keyboard: number ? TextInputType.number : TextInputType.text,
      formatters: [
        if (number) FilteringTextInputFormatter.digitsOnly,
        if (mode == 3) FilteringTextInputFormatter.deny(RegExp(r'\s')),
      ],
    );
    if (!mounted || value == null) return;
    setState(() {
      if (controller == login.telTextController && value != controller.text) {
        _resetSms();
      }
      controller.text = value;
      if (row < rows - 1) row++;
    });
  }

  void _resetSms() {
    login.captchaKey = '';
    login.smsCodeTextController.clear();
  }

  Future<void> _submit(Future<void> Function() action) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await action();
    } catch (_) {
      SmartDialog.showToast('登录请求失败，请检查网络后重试');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _country() async {
    final index = await chooseTv(context, '国家或地区', [
      for (final c in Login.dialPrefix) '${c.cname}  +${c.countryId}',
    ], initial: Login.dialPrefix.indexOf(login.selectedCountryCodeId));
    if (mounted && index != null) {
      setState(() {
        if (login.selectedCountryCodeId != Login.dialPrefix[index]) {
          _resetSms();
        }
        login.selectedCountryCodeId = Login.dialPrefix[index];
        row = 1;
      });
    }
  }

  void _activate(int i) {
    if (saving) return;
    setState(() => row = i);
    switch ((mode, i)) {
      case (0, _):
        refresh();
      case (1, 0):
        _edit('邮箱或手机号', login.usernameTextController);
      case (1, 1):
        _edit('密码', login.passwordTextController, secret: true);
      case (1, 2):
        _submit(login.loginByPassword);
      case (2, 0):
        _country();
      case (2, 1):
        _edit('手机号', login.telTextController, number: true);
      case (2, 2):
        if (login.smsSendCooldown.value <= 0) _submit(login.sendSmsCode);
      case (2, 3):
        _edit('短信验证码', login.smsCodeTextController, number: true);
      case (2, 4):
        _submit(login.loginBySmsCode);
      case (3, 0):
        _edit('Cookie', login.cookieTextController, secret: true);
      case (3, 1):
        _submit(login.loginByCookie);
    }
  }

  void _key(TvKey key) {
    if (saving) return;
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.left:
        changeMode((mode - 1).clamp(0, 3));
      case TvKey.right:
        changeMode((mode + 1).clamp(0, 3));
      case TvKey.up:
        setState(() => row = (row - 1).clamp(0, rows - 1));
      case TvKey.down:
        setState(() => row = (row + 1).clamp(0, rows - 1));
      case TvKey.ok:
        _activate(row);
      default:
        break;
    }
  }

  Widget _field(
    int i,
    String label, {
    TextEditingController? controller,
    bool secret = false,
  }) {
    final active = row == i;
    final value = controller?.text ?? '';
    return GestureDetector(
      onTap: () => _activate(i),
      child: Container(
        width: 390,
        height: 48,
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.symmetric(horizontal: 15),
        decoration: BoxDecoration(
          color: active
              ? tvAccent(context)
              : TvLook.text.withValues(alpha: .075),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: active ? ink : TvLook.text),
              ),
            ),
            if (value.isNotEmpty)
              SizedBox(
                width: 190,
                child: Text(
                  secret ? '••••••••' : value,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: active ? ink : TvLook.hint),
                ),
              ),
            const SizedBox(width: 8),
            Icon(
              controller == null ? Icons.chevron_right : Icons.edit_outlined,
              size: 19,
              color: active ? ink : TvLook.hint,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Remote(
    onKey: _key,
    child: TvBackdrop(
      child: TvStage(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              width: 912,
              padding: const EdgeInsets.symmetric(horizontal: 43, vertical: 32),
              decoration: BoxDecoration(
                color: TvLook.card.withValues(alpha: .85),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const TvBrand(),
                      const Spacer(),
                      for (final (i, name) in modes.indexed)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: TvButton(
                            name,
                            selected: mode == i,
                            focused: false,
                            onTap: () => changeMode(i),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 27),
                  SizedBox(
                    height: 306,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        SizedBox(
                          width: 372,
                          child: FittedBox(
                            alignment: Alignment.centerLeft,
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: 372,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${modes[mode]}登录',
                                    style: const TextStyle(
                                      fontSize: 38,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 15),
                                  Text(
                                    const [
                                      '打开哔哩哔哩手机客户端，使用扫一扫\n扫描右侧二维码，在手机上确认登录。',
                                      '请输入哔哩哔哩账号和密码。登录时可能需要完成平台验证。',
                                      '选择国家或地区，输入手机号后获取验证码，再输入收到的验证码。',
                                      '仅使用你自己的 Cookie。此方式不支持部分依赖 App 接口的功能。',
                                    ][mode],
                                    style: TextStyle(
                                      height: 1.55,
                                      color: TvLook.hint,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  if (mode == 0) ...[
                                    TvButton(
                                      '刷新二维码',
                                      focused: true,
                                      onTap: refresh,
                                      icon: Icons.refresh,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      message,
                                      style: TextStyle(
                                        color: tvLabelAccent(context),
                                        fontSize: 14,
                                      ),
                                    ),
                                  ] else if (saving)
                                    Text(
                                      '请求中…',
                                      style: TextStyle(
                                        color: tvLabelAccent(context),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (mode == 0)
                          Container(
                            width: 262,
                            height: 262,
                            margin: const EdgeInsets.only(right: 60),
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: Colors.white,
                            ),
                            child: url == null
                                ? const Icon(
                                    Icons.qr_code_rounded,
                                    size: 96,
                                    color: soft,
                                  )
                                : PrettyQrView.data(
                                    data: url!,
                                    decoration: const PrettyQrDecoration(
                                      shape: PrettyQrSquaresSymbol(
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                          )
                        else
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: switch (mode) {
                              1 => [
                                _field(
                                  0,
                                  '邮箱或手机号',
                                  controller: login.usernameTextController,
                                ),
                                _field(
                                  1,
                                  '密码',
                                  controller: login.passwordTextController,
                                  secret: true,
                                ),
                                _field(2, '登录'),
                              ],
                              2 => [
                                _field(
                                  0,
                                  '${login.selectedCountryCodeId.cname}   +${login.selectedCountryCodeId.countryId}',
                                ),
                                _field(
                                  1,
                                  '手机号',
                                  controller: login.telTextController,
                                ),
                                Obx(
                                  () => _field(
                                    2,
                                    login.smsSendCooldown.value > 0
                                        ? '${login.smsSendCooldown.value} 秒后重发'
                                        : '获取验证码',
                                  ),
                                ),
                                _field(
                                  3,
                                  '验证码',
                                  controller: login.smsCodeTextController,
                                  secret: true,
                                ),
                                _field(4, '登录'),
                              ],
                              _ => [
                                _field(
                                  0,
                                  'Cookie',
                                  controller: login.cookieTextController,
                                  secret: true,
                                ),
                                _field(1, '登录'),
                              ],
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '← → 切换登录方式       ↑ ↓ 选择       确认 输入或操作       返回 退出登录页',
                      style: TextStyle(color: TvLook.hint, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

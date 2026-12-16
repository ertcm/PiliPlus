import 'dart:async';

import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Only offer a challenge returned by this app's current, foreground account.
/// The official verification page handles all interaction. No manual token input.
class TvVerification {
  TvVerification._(this._voucher, this.playback);
  final String _voucher;
  final bool playback;
  final _account = Accounts.main;
  final _viewer = Accounts.video;
  static Timer? _expiry;
  static TvVerification? _pending;
  static bool _busy = false;
  static TvVerification? get current {
    if (_pending?._account != Accounts.main ||
        _pending?._viewer != Accounts.video) {
      _clear();
    }
    return _pending;
  }

  static void _clear() {
    _expiry?.cancel();
    _pending = null;
  }

  static bool offer(Object? body, {required bool playback}) {
    if (!PlatformUtils.isTV || body is! Map) return false;
    final voucher = body['v_voucher'];
    if (voucher is! String || voucher.isEmpty || voucher.length > 4096) {
      return false;
    }
    _clear();
    _pending = TvVerification._(voucher, playback);
    _expiry = Timer(const Duration(minutes: 5), _clear);
    return true;
  }

  static Future<bool> verify(BuildContext context) async {
    final pending = current;
    if (pending == null) {
      SmartDialog.showToast('没有待处理的验证。请先重试被拦截的操作。');
      return false;
    }
    if (_busy) return false;
    _busy = true;
    try {
      final proceed = await tvConfirm(
        context,
        '风控验证',
        'B 站要求对本次${pending.playback ? "播放" : "搜索"}进行人机验证。请在官方验证页手动完成，图形操作可使用鼠标。',
        accept: '开始验证',
      );
      if (!proceed || !context.mounted || pending != current) return false;
      var passed = false;
      await RequestUtils.validate(pending._voucher, (_) {
        if (pending == current) {
          passed = true;
          _clear();
        }
      });
      if (passed) SmartDialog.showToast('验证完成，可以重试');
      return passed;
    } catch (_) {
      SmartDialog.showToast('验证未完成，请重新发起请求');
      return false;
    } finally {
      _busy = false;
    }
  }
}

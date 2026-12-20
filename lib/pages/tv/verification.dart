import 'dart:async';

import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// A successful manual search verification belongs only to this result list.
class TvSearchVerification {
  final Object _session = Accounts.mainSession;
  String? _next;
  DateTime? _expires;
  void accepted(String value) {
    if (_session != Accounts.mainSession ||
        !RegExp(r'^[A-Za-z0-9_.=-]{1,512}$').hasMatch(value)) {
      return;
    }
    _next = value;
    _expires = DateTime.now().add(const Duration(minutes: 5));
  }

  String? take() {
    final value = _next;
    _next = null;
    if (value == null ||
        _session != Accounts.mainSession ||
        !DateTime.now().isBefore(_expires!)) {
      return null;
    }
    return value;
  }
}

/// Manual official verification. Bind the response to the session as it was
/// before sending the request, even if the new login has the same UID.
class TvVerification {
  TvVerification.play(int cid) : _key = (true, cid), _accept = null {
    _begin();
  }
  TvVerification.search(Object scope, ValueChanged<String> accepted)
    : _key = (false, scope),
      _accept = accepted {
    _begin();
  }

  final (bool, Object) _key;
  bool get playback => _key.$1;
  final ValueChanged<String>? _accept;
  final Object _account = Accounts.mainSession;
  final Object _viewer = Accounts.videoSession;
  bool get _valid =>
      _account == Accounts.mainSession &&
      (!playback || _viewer == Accounts.videoSession);
  String? _voucher;
  Timer? _expiry;
  static final _pending = <(bool, Object), TvVerification>{};
  static bool _busy = false;
  final _request = Object();
  // A background quality request and a manual retry may finish out of order.
  // Keep no request payloads here, only a bounded list of scope identities.
  static final _latest = <(bool, Object), Object>{};

  void _begin() {
    _latest.remove(_key);
    if (_latest.length >= 24) _latest.remove(_latest.keys.first);
    _latest[_key] = _request;
  }

  bool get _currentRequest => _latest[_key] == _request && _valid;

  static void _prune() {
    for (final stale in _pending.values.where((v) => !v._valid).toList()) {
      stale._clear();
    }
  }

  static TvVerification? forSearch(Object scope) {
    _prune();
    return _pending[(false, scope)];
  }

  static TvVerification? forPlayback(int? cid) {
    _prune();
    return cid == null ? null : _pending[(true, cid)];
  }

  static TvVerification? get current {
    _prune();
    return _pending.values.lastOrNull;
  }

  static TvVerification? get pendingPlayback {
    _prune();
    return _pending.values.where((v) => v.playback).lastOrNull;
  }

  void _clear() {
    _expiry?.cancel();
    _expiry = null;
    _voucher = null;
    if (identical(_pending[_key], this)) _pending.remove(_key);
  }

  void resolved() {
    if (_currentRequest) _pending[_key]?._clear();
  }

  bool offer(Object? body) {
    if (!_currentRequest || body is! Map) return false;
    final voucher = body['v_voucher'];
    if (voucher is! String || voucher.trim().isEmpty || voucher.length > 4096) {
      return false;
    }
    _prune();
    _pending[_key]?._clear();
    // Only keep the most recent few challenges. Automatic page loads and
    // abandoned screens should never accumulate account data or timers.
    if (_pending.length >= 4) _pending.values.first._clear();
    _voucher = voucher;
    _pending[_key] = this;
    _expiry = Timer(const Duration(minutes: 5), _clear);
    return true;
  }

  static Future<bool> verify(
    BuildContext context, {
    TvVerification? challenge,
  }) async {
    final pending = challenge ?? current;
    if (pending == null || !pending._valid || pending._voucher == null) {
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
      if (!proceed || !context.mounted) return false;
      if (!pending._valid || pending._voucher == null) {
        SmartDialog.showToast('本次验证已失效，请重新发起请求');
        return false;
      }
      var passed = false;
      await RequestUtils.validate(pending._voucher!, (result) {
        if (pending._valid && pending._voucher != null && result.isNotEmpty) {
          pending._accept?.call(result);
          passed = true;
          pending._clear();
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

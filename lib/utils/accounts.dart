import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/mystery_unlock.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:hive_ce/hive.dart';

abstract final class Accounts {
  static late final Box<LoginAccount> account;
  static final List<Account> accountMode = List.filled(
    AccountType.values.length,
    AnonymousAccount(),
  );

  /// Cached membership for the signed-in account, independent of local UI.
  static bool get isRealMainVip =>
      main.isLogin &&
      Pref.userInfoCache?.mid == main.mid &&
      Pref.userInfoCache?.vipStatus == 1;
  static bool get isMainVip => MysteryUnlock.localVip || isRealMainVip;
  static bool get isVideoVip => main == video ? isMainVip : true;
  static Account get main => accountMode[AccountType.main.index];
  // LoginAccount equality follows the UID. A renewed login with the very
  // same UID must still invalidate unconfirmed actions and outstanding reads.
  static final _sessions = Expando<Object>();
  static Object get mainSession => _sessions[main] ??= Object();
  static Object get videoSession => _sessions[video] ??= Object();
  static Account get video => accountMode[AccountType.video.index];
  static Account get heartbeat => get(AccountType.heartbeat);
  static Account get history {
    // The private-viewing override suppresses new reports. Reading an
    // existing history must keep the same account as its management actions.
    final heartbeat = accountMode[AccountType.heartbeat.index];
    if (heartbeat is AnonymousAccount) {
      return Accounts.main;
    }
    return heartbeat;
  }
  // static set main(Account account) => set(AccountType.main, account);

  static Future<Box<LoginAccount>> openAccountBox() =>
      Hive.openBox<LoginAccount>(
        'account',
        compactionStrategy: (entries, deletedEntries) => deletedEntries > 2,
      );

  static Future<void> refresh() {
    accountMode.fillRange(0, accountMode.length, AnonymousAccount());
    for (final a in account.values) {
      for (final t in a.type) {
        accountMode[t.index] = a;
      }
    }
    return Future.wait(
      (accountMode.toSet()..removeWhere((i) => i.activated)).map(
        Request.buvidActive,
      ),
    );
  }

  static Future<void> clear() async {
    final clearing = clearSaved();
    for (int i = 0; i < AccountType.values.length; i++) {
      accountMode[i] = AnonymousAccount();
    }
    await clearing;
    await AnonymousAccount().delete();
    Request.buvidActive(AnonymousAccount());
  }

  static Future<void> clearSaved() async {
    for (final saved in account.values) {
      saved.retire();
    }
    await account.clear();
  }

  static Future<void> deleteAll(Set<Account> accounts) async {
    final isLoginMain = Accounts.main.isLogin;
    for (int i = 0; i < AccountType.values.length; i++) {
      if (accounts.any((a) => identical(a, accountMode[i]))) {
        accountMode[i] = AnonymousAccount();
      }
    }
    await Future.wait(accounts.map((i) => i.delete()));
    if (isLoginMain && !Accounts.main.isLogin) {
      await LoginUtils.onLogoutMain();
    }
  }

  static Future<void> set(AccountType key, Account account) async {
    if (account is LoginAccount && account.retired) throw StateError('登录状态已变更');
    final oldAccount = accountMode[key.index]..type.remove(key);
    accountMode[key.index] = account..type.add(key);
    await Future.wait([
      ?account.onChange(),
      if (!identical(oldAccount, account)) ?oldAccount.onChange(),
    ]);
    if (!identical(accountMode[key.index], account)) return;
    if (!account.activated) await Request.buvidActive(account);
    if (!identical(accountMode[key.index], account)) return;
    switch (key) {
      case AccountType.main:
        await (account.isLogin
            ? LoginUtils.onLoginMain()
            : LoginUtils.onLogoutMain());
        break;
      case AccountType.heartbeat:
        MineController.anonymity.value = !account.isLogin;
        break;
      default:
        break;
    }
  }

  @pragma("vm:prefer-inline")
  static Account get(AccountType key) {
    if (key == AccountType.heartbeat && TvPrivacy.current.anonymousHistory) {
      return AnonymousAccount();
    }
    return accountMode[key.index];
  }

  static Future<void> importJsonAccount(Map<String, dynamic> json) async {
    final res = json.map(
      (key, value) => MapEntry(key, LoginAccount.fromJson(value)),
    );
    for (final key in res.keys) {
      Accounts.account.get(key)?.retire();
    }
    await Accounts.account.putAll(res);
    await Accounts.refresh();
    MineController.anonymity.value = !Accounts.heartbeat.isLogin;
    if (Accounts.main.isLogin) {
      await LoginUtils.onLoginMain();
    }
  }
}

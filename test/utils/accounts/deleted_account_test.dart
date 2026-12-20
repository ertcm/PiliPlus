import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

LoginAccount _account() => LoginAccount(
  BiliCookieJar.fromJson({
    'DedeUserID': '123',
    'bili_jct': 'csrf',
  }),
  'access-key',
  'refresh-token',
  null,
  'test-device-id',
);

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('piliplus-account-test-');
    Hive.init(tempDir.path);
    GStorage.regAdapter();
    Accounts.account = await Hive.openBox<LoginAccount>('account');
  });

  setUp(() => Accounts.account.clear());

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test(
    'a delayed response cannot resurrect accounts after a local reset',
    () async {
      final old = _account();
      await old.saveLogin();
      final clearing = Accounts.clearSaved();
      expect(old.retired, isTrue);
      await old.onChange();
      await clearing;
      expect(Accounts.account.isEmpty, isTrue);
    },
  );

  test('same UID renewal survives stale saves and late logout', () async {
    final old = _account();
    await old.saveLogin();
    final renewed = _account();
    final pending = renewed.saveLogin();
    await old.onChange();
    await pending;
    await old.delete();
    expect(old.retired, isTrue);
    expect(Accounts.account.get('123'), same(renewed));
    expect(renewed.isLogin, isTrue);
  });

  test('cookie input trims fields and retains embedded equals signs', () {
    final values = BiliCookieJar.parseHeader(
      ' DedeUserID=123 ; SESSDATA=a=b=c; ; bili_jct=t; ',
    );
    expect(values, {'DedeUserID': '123', 'SESSDATA': 'a=b=c', 'bili_jct': 't'});
  });

  test('late account changes cannot recreate a deleted account', () async {
    final account = _account();
    await account.onChange();
    expect(Accounts.account.containsKey('123'), isTrue);

    final lateResponse = Completer<void>();
    final persistLateResponse = lateResponse.future.then((_) {
      account.cookieJar.saveFromResponse(
        Uri.parse('https://www.bilibili.com'),
        [Cookie('SESSDATA', 'late-cookie')..setBiliDomain()],
      );
      return account.onChange();
    });

    await account.delete();
    lateResponse.complete();
    await persistLateResponse;

    expect(Accounts.account.containsKey('123'), isFalse);
  });

  test(
    'delete tombstone is active before asynchronous deletion completes',
    () async {
      final account = _account();
      await account.onChange();

      final deletion = account.delete();
      await account.onChange();
      await deletion;

      expect(Accounts.account.containsKey('123'), isFalse);
    },
  );
}

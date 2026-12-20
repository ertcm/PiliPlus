import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/pages/tv/verification.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  void login(AccountType type) {
    Accounts.accountMode[type.index] = LoginAccount(
      BiliCookieJar.fromJson({'DedeUserID': '11', 'buvid3': 'test'}),
      null,
      null,
      null,
      'test',
    );
  }

  const challenge = {'v_voucher': 'fixture'};
  final original = Accounts.accountMode.toList();
  setUp(() {
    login(.main);
    login(.video);
    expect(TvVerification.current, isNull);
  });
  tearDown(() {
    Accounts.accountMode.setAll(0, original);
    expect(TvVerification.current, isNull);
  });

  test(
    'each search and each episode is independent and manual responses expire',
    () {
      final a = Object(), b = Object();
      final search = TvVerification.search(a, (_) {});
      final second = TvVerification.search(b, (_) {});
      final video = TvVerification.play(1);
      expect(search.offer(challenge), isTrue);
      expect(second.offer(challenge), isTrue);
      expect(video.offer(challenge), isTrue);
      expect(TvVerification.forSearch(a), same(search));
      expect(TvVerification.forSearch(b), same(second));
      expect(TvVerification.forPlayback(1), same(video));
      expect(TvVerification.forPlayback(2), isNull);
      expect(TvVerification.forPlayback(null), isNull);
      expect(TvVerification.pendingPlayback, same(video));
      video.resolved();
      expect(TvVerification.forPlayback(1), isNull);
      expect(TvVerification.current, same(second));
    },
  );

  test('a newer result supersedes both late failures and late success', () {
    final first = TvVerification.play(6);
    final second = TvVerification.play(6);
    expect(second.offer(challenge), isTrue);
    expect(first.offer(challenge), isFalse);
    first.resolved();
    expect(TvVerification.forPlayback(6), same(second));
    TvVerification.play(6).resolved();
    expect(TvVerification.forPlayback(6), isNull);
    expect(second.offer(challenge), isFalse);
  });

  test(
    'renewing an identical UID invalidates pending and in-flight verification',
    () {
      final a = TvVerification.play(40), b = TvVerification.play(41);
      expect(a.offer(challenge), isTrue);
      final query = Object();
      expect(TvVerification.search(query, (_) {}).offer(challenge), isTrue);
      login(.video);
      expect(TvVerification.forPlayback(40), isNull);
      expect(TvVerification.forSearch(query), isNotNull);
      expect(b.offer(challenge), isFalse);
      final waiting = TvVerification.search(query, (_) {});
      login(.main);
      expect(TvVerification.current, isNull);
      expect(waiting.offer(challenge), isFalse);
    },
  );

  test('invalid data is ignored and abandoned prompts are bounded', () {
    final first = TvVerification.play(1);
    for (final data in [
      null,
      {},
      'data',
      {'v_voucher': ' '},
      {'v_voucher': 42},
      {'v_voucher': 'x' * 4097},
    ]) {
      expect(first.offer(data), isFalse);
    }
    for (int i = 1; i <= 8; i++) {
      expect(TvVerification.play(i).offer(challenge), isTrue);
    }
    expect(TvVerification.forPlayback(4), isNull);
    expect(TvVerification.forPlayback(5), isNotNull);
  });

  test('a manual search result is used once on its original list only', () {
    final session = TvSearchVerification(), other = TvSearchVerification();
    session.accepted('ok-test');
    expect(other.take(), isNull);
    expect(session.take(), 'ok-test');
    expect(session.take(), isNull);
    session.accepted('invalid;value');
    expect(session.take(), isNull);
    session.accepted('ok-test');
    login(.main);
    expect(session.take(), isNull);
    session.accepted('late-test');
    expect(session.take(), isNull);
  });

  testWidgets(
    'expiry while a confirmation is displayed cannot start manual verification',
    (tester) async {
      final pending = TvVerification.play(12);
      expect(pending.offer(challenge), isTrue);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('start'))),
      );
      final ctx = tester.element(find.text('start'));
      final action = TvVerification.verify(ctx, challenge: pending);
      await tester.pumpAndSettle();
      expect(find.text('风控验证'), findsOneWidget);
      await tester.pump(const Duration(minutes: 6));
      expect(TvVerification.current, isNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await action, isFalse);
    },
  );
}

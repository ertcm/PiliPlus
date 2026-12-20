import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart' show Success;
import 'package:PiliPlus/pages/tv/tv_actions.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/tv/catalog.dart';
import 'package:PiliPlus/pages/tv/later.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models_new/video/video_detail/stat.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' show RxInt;
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';

class _Ugc extends UgcIntroController {
  @override
  int aid = 1;
  @override
  String bvid = 'BV1uPCvzzEGC';
  @override
  final cid = RxInt(5);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  late _Ugc intro;
  final pending = <Completer<Map<String, dynamic>>>[];
  final calls = <RequestOptions>[];
  const all = {'like': true, 'favorite': true, 'coin': 1, 'dislike': false};
  const none = {'like': false, 'favorite': false, 'coin': 0, 'dislike': true};
  void login(int id) {
    Accounts.accountMode[AccountType.main.index] = LoginAccount(
      BiliCookieJar.fromJson({'DedeUserID': '$id', 'buvid3': 'test'}),
      null,
      null,
      null,
      'test',
    );
  }

  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-interaction-');
    appSupportDirPath = tmpDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    Request();
    Request.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path != Api.videoRelation &&
              options.path != Api.heartBeat) {
            // The account model may start background reads on first use.
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {'code': -1},
              ),
            );
            return;
          }
          calls.add(options);
          final response = Completer<Map<String, dynamic>>();
          pending.add(response);
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: await response.future,
            ),
          );
        },
      ),
    );
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await scratch.delete(recursive: true);
  });
  setUp(() {
    pending.clear();
    calls.clear();
    login(1001);
    intro = _Ugc();
    intro.videoDetail.value.stat = VideoStat.fromJson({});
    GlobalData().coins = 40;
  });
  tearDown(() {
    for (final request in pending) {
      if (!request.isCompleted) request.complete({'code': -1});
    }
    if (!intro.isClosed) intro.onDelete();
  });
  Future<void> waitFor(int n) async {
    for (int i = 0; pending.length < n && i < 100; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(pending, hasLength(n));
  }

  void reply(int i, Map<String, dynamic> data) {
    expect(calls[i].path, Api.videoRelation);
    pending[i].complete({'code': 0, 'data': data});
  }

  testWidgets(
    'write confirmations expire with account or source, even on a same-UID login',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('source'))),
      );
      final context = tester.element(find.text('source'));
      int calls = 0;
      final result = Completer<Success<bool>>();
      bool source = true;
      Future<bool> act() => tvWrite(context, '保存', '作品', () {
        calls++;
        return result.future;
      }, current: () => source && ModalRoute.isCurrentOf(context) == true);
      Future<void> confirm() async {
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      final first = act();
      login(1001);
      await confirm();
      expect(await first, isFalse);
      expect(calls, 0);
      final second = act();
      source = false;
      await confirm();
      expect(await second, isFalse);
      expect(calls, 0);
      source = true;
      final third = act();
      await confirm();
      expect(calls, 1);
      login(1001);
      result.complete(const Success(true));
      expect(await third, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  test('watch later is scoped to the current login, not just its uid', () {
    final old = TvLater.current..observe([1], started: 0);
    expect(TvLater.current[1], isTrue);
    login(1002);
    expect(TvLater.current[1], isNull);
    login(1001);
    expect(TvLater.current, same(TvLater.current));
    expect(TvLater.current, isNot(same(old)));
    expect(TvLater.current[1], isNull);
  });
  test(
    'watch later ignores repeated OK and stale pages, keeps state on failure',
    () async {
      final state = TvLater()..observe([1, 2], started: 0);
      final result = Completer<bool>();
      int calls = 0;
      Future<bool> remove() => state.change(
        aid: 1,
        remove: true,
        write: () {
          calls++;
          return result.future;
        },
      );
      final first = remove();
      expect(await remove(), isFalse);
      expect(calls, 1);
      expect(state[1], isTrue);
      result.complete(false);
      expect(await first, isFalse);
      expect(state[1], isTrue);
      expect(state.revision, 0);
      expect(
        await state.change(aid: 1, remove: true, write: () async => true),
        isTrue,
      );
      state.observe([1], started: 0, complete: true);
      expect(state[1], isFalse);
      expect(state[2], isTrue);
      state.observe([3], started: 1);
      expect(state[2], isTrue);
      state.observe([3], started: 1, complete: true);
      expect(state[2], isNull);
      expect(state[3], isTrue);
      state.committed([4], added: true);
      expect(state.lastAddition, 2);
      expect(state[4], isTrue);
    },
  );
  test('only acknowledged heartbeats notify the library', () async {
    final writes = TvHistoryWrites();
    final changes = <TvHistoryChange>[];
    final subscription = writes.changes.listen(changes.add);
    addTearDown(subscription.cancel);
    Future<void> send(int seconds) => writes.enqueue(
      uid: 1001,
      cid: 5,
      bvid: intro.bvid,
      seconds: seconds,
      allowed: () => true,
      report: () => VideoHttp.heartBeat(
        account: Accounts.main,
        bvid: intro.bvid,
        cid: 5,
        progress: seconds,
        videoType: .ugc,
      ),
    );
    final denied = send(21);
    await waitFor(1);
    expect(calls.first.path, Api.heartBeat);
    pending.first.complete({'code': -1});
    await denied;
    await Future<void>.delayed(Duration.zero);
    expect(changes, isEmpty);
    final ok = send(22);
    await waitFor(2);
    pending.last.complete({'code': 0});
    await ok;
    await Future<void>.delayed(Duration.zero);
    expect(changes, [(uid: 1001, cid: 5, bvid: intro.bvid, seconds: 22)]);
  });
  for (final unfinished in [true, false]) {
    test(
      'watch later follows reported seeks and completion for the same part, unfinished=$unfinished',
      () {
        final state = TvLater.current..observe([1, 2, 3], started: 0);
        final feed = TvFeed(Channel.mine, 1, unfinished: unfinished)
          ..page = 3
          ..items.addAll([
            TvItem(
              'A',
              aid: 1,
              bvid: intro.bvid,
              cid: 5,
              duration: 55,
              mid: 12,
              by: 'UP',
              progress: 22000,
            ),
            const TvItem('B', aid: 2),
            const TvItem('C', aid: 3),
          ]);
        bool update(int seconds, {int uid = 1001, int cid = 5, String? bv}) =>
            feed.applyLaterProgress((
              uid: uid,
              cid: cid,
              bvid: bv ?? intro.bvid,
              seconds: seconds,
            ));
        expect(update(23, uid: 1002), isFalse);
        expect(update(23, cid: 6), isFalse);
        expect(update(23, bv: 'BV1xx411c7mD'), isFalse);
        expect(update(0), isFalse);
        expect(feed.items.first.progress, 22000);
        expect(update(42), isTrue);
        expect(update(12), isTrue);
        expect(feed.items.first.progress, 12000);
        expect(feed.items.first.queueEntry?.progress, 12000);
        expect(feed.items.first.by, 'UP');
        expect(update(-1), isTrue);
        expect(feed.items.first.finished, isTrue);
        expect(feed.items.first.badge, '已看完');
        expect(feed.items.first.progressRatio, 1);
        expect(feed.items.first.autoProgress, 0);
        expect(feed.reconcileLater(state, 2), unfinished ? 1 : null);
        expect(state[1], isTrue);
        if (!unfinished) {
          expect(update(15), isTrue);
          expect(feed.items.first.finished, isFalse);
          expect(feed.items.first.badge, isNull);
        }
        state.committed([1, 2], added: false);
        expect(feed.reconcileLater(state, feed.items.length - 1), 0);
        expect(feed.items.single.title, 'C');
        expect(feed.nextPage, 2);
        state.committed([3], added: false);
        expect(feed.reconcileLater(state, 0), 0);
        expect(feed.items, isEmpty);
      },
    );
  }
  test(
    'history and recommendations retire even on same-UID role replacement',
    () async {
      final main = Accounts.main, roles = Accounts.accountMode;
      final rec = AccountType.recommend.index,
          beat = AccountType.heartbeat.index;
      final oldRec = roles[rec], oldBeat = roles[beat];
      addTearDown(() {
        roles[rec] = oldRec;
        roles[beat] = oldBeat;
      });
      roles[beat] = roles[rec] = main;
      final history = TvFeed(Channel.mine, 0), live = TvFeed(Channel.mine, 8);
      final home = TvFeed(Channel.home, 0);
      login(1001);
      roles[rec] = Accounts.main;
      roles[AccountType.main.index] = main;
      expect(history.currentAccount, isTrue);
      expect(home.currentAccount, isFalse);
      roles[beat] = roles[rec];
      for (final feed in [home, history, live]) {
        expect(feed.currentAccount, isFalse);
        await feed.load();
        expect(feed.error, contains('账号已切换'));
        expect(feed.page, 1);
        expect(feed.busy, isFalse);
        expect(feed.items, isEmpty);
      }
      expect(TvFeed(Channel.mine, 0).currentAccount, isTrue);
    },
  );

  test('a replaced login cannot update the old watch later grid', () {
    final old = TvFeed(Channel.mine, 1)
      ..items.add(TvItem('A', aid: 1, bvid: intro.bvid));
    login(1001);
    expect(
      old.applyLaterProgress((
        uid: 1001,
        cid: 5,
        bvid: intro.bvid,
        seconds: 27,
      )),
      isFalse,
    );
    final state = TvLater.current..committed([1], added: false);
    expect(old.reconcileLater(state, 0), isNull);
    expect(old.items, hasLength(1));
  });

  test('the newest request wins when the older view returns late', () async {
    final old = intro.queryAllStatus();
    await waitFor(1);
    final newer = intro.queryAllStatus();
    await waitFor(2);
    reply(1, none);
    await newer;
    expect(intro.interactionKnown, isTrue);
    reply(0, all);
    await old;
    expect(intro.hasDislike.value, isTrue);
    expect(intro.hasLike.value, isFalse);
    expect(intro.coinNum.value, 0);
    expect(intro.hasFav.value, isFalse);
    expect(intro.getStat()!.like, 0);
  });
  for (final transition in [
    'another video',
    'another user',
    'reset',
    'closed',
    'session renewal',
  ]) {
    test('status returning after $transition is ignored', () async {
      final old = intro.queryAllStatus();
      await waitFor(1);
      switch (transition) {
        case 'another video':
          intro
            ..bvid = 'BV1xx411c7mD'
            ..aid = 2;
        case 'another user':
          login(1002);
        case 'reset':
          intro.resetInteraction();
        case 'closed':
          intro.onDelete();
        case 'session renewal':
          login(1001);
      }
      reply(0, all);
      await old;
      expect(intro.hasTriple, isFalse);
      expect(intro.interactionKnown, isFalse);
    });
  }
  test(
    'switching parts within one UGC keeps shared status, a new work does not',
    () async {
      final request = intro.queryAllStatus();
      await waitFor(1);
      intro.cid.value = 10;
      reply(0, all);
      await request;
      expect(intro.interactionKnown, isTrue);
      expect(intro.hasTriple, isTrue);
      expect(intro.getStat()!.favorite, 1);
      intro.aid = 3;
      expect(intro.interactionKnown, isFalse);
      intro.resetInteraction();
      expect(intro.coinNum.value, 0);
      expect(intro.hasLike.value, isFalse);
      expect(intro.hasFav.value, isFalse);
    },
  );
  test('incomplete status cannot turn on costly actions', () async {
    final request = intro.queryAllStatus();
    await waitFor(1);
    reply(0, {'like': true, 'favorite': false});
    await request;
    expect(intro.interactionKnown, isFalse);
    expect(intro.hasLike.value, isFalse);
  });
  test(
    'a second OK is ignored until the first action finishes, even on errors',
    () async {
      int count = 0;
      final first = Completer<void>();
      final future = intro.handleAction(() => first.future);
      await intro.handleAction(() => count++);
      expect(count, 0);
      first.complete();
      await future;
      await expectLater(
        intro.handleAction(() => throw StateError('failed')),
        throwsStateError,
      );
      expect(intro.isProcessing, isFalse);
      await intro.handleAction(() => count++);
      expect(count, 1);
    },
  );

  testWidgets(
    'one reported coin is counted once and partial triple never marks a missing favourite',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(builder: FlutterSmartDialog.init(), home: const SizedBox()),
      );
      intro.applyTriple(liked: true, paid: true, collected: false, coins: 1);
      expect(intro.hasTriple, isFalse);
      expect(intro.coinNum.value, 1);
      expect(intro.getStat()!.coin, 1);
      expect(GlobalData().coins, 39);
      expect(intro.hasFav.value, isFalse);
      intro.applyTriple(liked: true, paid: true, collected: true, coins: 1);
      expect(intro.hasTriple, isTrue);
      expect(intro.getStat()!.favorite, 1);
      expect(intro.getStat()!.like, 1);
      expect(GlobalData().coins, 39);
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 3));
      }
      expect(tester.takeException(), isNull);
    },
  );
}

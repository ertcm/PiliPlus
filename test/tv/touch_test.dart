import 'package:PiliPlus/pages/tv/touch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TouchFixture {
  int revision = 1, boosts = 0, releases = 0, toggles = 0, plays = 0;
  bool enabled = true;
  final jumps = <int>[], steps = <int>[];
  Widget widget({bool live = false}) => MaterialApp(
    home: Material(
      child: TvTouch(
        live: live,
        sample: () =>
            enabled ? (source: revision, position: 40, duration: 180) : null,
        jump: jumps.add,
        boost: () {
          boosts++;
          return (
            speed: 2.0,
            restore: () {
              releases++;
            },
          );
        },
        toggle: () {
          toggles++;
        },
        play: () {
          plays++;
        },
        seek: steps.add,
        child: const ColoredBox(color: Colors.black),
      ),
    ),
  );
}

void main() {
  const middle = Offset(390, 290);
  Future<TestGesture> drag(WidgetTester tester) async {
    final touch = await tester.startGesture(middle);
    await touch.moveBy(const Offset(45, 0));
    await tester.pump(const Duration(milliseconds: 55));
    await touch.moveBy(const Offset(180, 0));
    await tester.pump(const Duration(milliseconds: 30));
    return touch;
  }

  testWidgets(
    'a horizontal swipe commits once and only for the original episode',
    (tester) async {
      final t = _TouchFixture();
      await tester.pumpWidget(t.widget());
      final valid = await drag(tester);
      expect(find.textContaining('跳转至'), findsOneWidget);
      expect(t.jumps, isEmpty);
      await valid.up();
      expect(t.jumps.single, inInclusiveRange(65, 100));
      final stale = await drag(tester);
      t.revision++;
      await stale.up();
      final denied = await drag(tester);
      t.enabled = false;
      await denied.up();
      expect(t.jumps, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'pointer cancellation, a paused app and live broadcasts cannot commit seeks',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final t = _TouchFixture();
      await tester.pumpWidget(t.widget());
      await (await drag(tester)).cancel();
      final paused = await drag(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await paused.up();
      await tester.pumpWidget(t.widget(live: true));
      await (await drag(tester)).up();
      expect(t.jumps, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'hold boost is restored once on release, cancellation, HOME and disposal',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final t = _TouchFixture();
      await tester.pumpWidget(t.widget());
      Future<TestGesture> hold() async {
        final touch = await tester.startGesture(middle);
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.textContaining('临时倍速'), findsOneWidget);
        return touch;
      }

      await (await hold()).up();
      expect(t.releases, 1);
      await (await hold()).cancel();
      expect(t.releases, 2);
      final third = await hold();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(t.releases, 3);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await third.up();
      expect(t.releases, 3);
      final fourth = await hold();
      await tester.pumpWidget(const SizedBox());
      expect(t.releases, 4);
      await fourth.up();
      expect(t.boosts, 4);
      expect(t.releases, 4);
      expect(t.toggles, 0);
    },
  );

  testWidgets('a new page cancels the hold and ignores later touch events', (
    tester,
  ) async {
    final t = _TouchFixture();
    await tester.pumpWidget(t.widget());
    final touch = await tester.startGesture(middle);
    await tester.pump(const Duration(milliseconds: 650));
    expect(t.boosts, 1);
    Navigator.of(tester.element(find.byType(TvTouch)))
        .push(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
    await tester.pumpAndSettle();
    expect(t.releases, 1);
    await touch.up();
    expect(t.releases, 1);
    expect(t.toggles, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a double tap uses the touched third of the video and locking blocks it',
    (tester) async {
      final t = _TouchFixture();
      await tester.pumpWidget(t.widget());
      Future<void> twice(double x) async {
        await tester.tapAt(Offset(x, 250));
        await tester.pump(const Duration(milliseconds: 70));
        await tester.tapAt(Offset(x, 250));
        await tester.pump(const Duration(milliseconds: 380));
      }

      await twice(40);
      await twice(740);
      await twice(390);
      expect(t.steps, [-1, 1]);
      expect(t.plays, 1);
      await tester.tapAt(middle);
      await tester.pump(const Duration(milliseconds: 420));
      expect(t.toggles, 1);
      await tester.tap(find.byIcon(Icons.lock_open));
      await tester.pump();
      await twice(390);
      expect(t.plays, 1);
      expect(t.toggles, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

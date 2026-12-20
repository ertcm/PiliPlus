import 'package:PiliPlus/pages/tv/exit_history.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'exit history excludes unrelated causes, malformed data and free text',
    () {
      final list = tvFormatExitHistory([
        {
          'time': DateTime(2026, 1, 3, 12, 3, 4).millisecondsSinceEpoch,
          'kind': 'anr',
        },
        {
          'time': DateTime(2026, 1, 4, 8, 7, 6).millisecondsSinceEpoch,
          'kind': 'native',
          'message': 'untrusted',
        },
        {'time': 555, 'kind': 'user'},
        {'time': 0, 'kind': 'memory'},
        {'time': 99999999999999999, 'kind': 'crash'},
        {'time': 'arbitrary', 'kind': 'init'},
        null,
        42,
      ]);
      expect(
        list,
        '2026-01-04 08:07:06    原生代码崩溃\n2026-01-03 12:03:04    应用无响应',
      );
    },
  );

  test('only known playback engines are shown in reports', () {
    final rows = tvFormatExitHistory([
      {'kind': 'native', 'time': 1, 'engine': 'exo'},
      {'kind': 'memory', 'time': 2, 'engine': 'mpv'},
      {
        'kind': 'anr',
        'time': 3,
        'engine': 'private',
        'description': 'sensitive',
      },
      {
        'kind': 'init',
        'time': 4,
        'engine': {'token': 'private'},
      },
    ]);
    expect(rows, contains('原生代码崩溃 · ExoPlayer'));
    expect(rows, contains('系统内存不足 · mpv'));
    expect(rows, isNot(contains('private')));
    expect(rows, isNot(contains('sensitive')));
  });

  test('an old player releasing cannot clear its successor’s mark', () async {
    const channel = MethodChannel('piliplus.tv/device');
    final mock =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final events = <Object?>[];
    addTearDown(() => mock.setMockMethodCallHandler(channel, null));
    mock.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'exitPlayer');
      events.add(call.arguments);
      if (events.length == 1) throw PlatformException(code: 'throttled');
      return null;
    });
    final a = TvExitSession(), b = TvExitSession();
    await a.start(exo: true);
    await b.start(exo: false);
    await a.end();
    await b.end();
    await b.end();
    expect(events, ['exo', 'mpv', null]);
  });

  test('only the latest twelve are shown', () {
    final rows = List.generate(
      50,
      (i) => {
        'time': DateTime(2026, 1, 1, 0, i).millisecondsSinceEpoch,
        'kind': 'memory',
      },
    );
    final lines = tvFormatExitHistory(rows).split('\n');
    expect(lines, hasLength(12));
    expect(lines.last, '2026-01-01 00:38:00    系统内存不足');
  });

  test(
    'missing, unavailable and empty exit histories are distinguished',
    () async {
      const channel = MethodChannel('piliplus.tv/device');
      final mock =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => mock.setMockMethodCallHandler(channel, null));
      expect(await tvExitHistory(), contains('无法读取'));
      mock.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'exitHistory' ? [] : null,
      );
      expect(await tvExitHistory(), contains('未记录'));
      mock.setMockMethodCallHandler(
        channel,
        (_) => throw PlatformException(code: 'bad', message: 'private'),
      );
      expect(await tvExitHistory(), tvFormatExitHistory(null));
    },
  );
}

import 'dart:async';

import 'package:PiliPlus/pages/tv/update_manifest.dart';
import 'package:PiliPlus/pages/tv/update_page.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('update manifest fallback', () {
    final original = Uri.parse(tvGithubFeed);
    final api = Uri.parse(tvGithubContents);
    final manifest = {
      'versionName': '2.3.2',
      'package': 'tv',
      'versionCode': 20300002,
      'sha256': 'a' * 64,
      'apk': 'tv.apk',
    };

    test(
      'healthy default uses a single request and rejects a wrong package',
      () async {
        final urls = <Uri>[];
        Future<Object?> read(Uri uri) async {
          urls.add(uri);
          return manifest;
        }

        expect((await tvReadManifest(original, 'tv', read)).code, 20300002);
        await expectLater(
          tvReadManifest(original, 'other', read),
          throwsFormatException,
        );
        expect(urls, [original, original]);
      },
    );

    testWidgets('stalled Raw switches once and ignores a late response', (
      tester,
    ) async {
      final urls = <Uri>[];
      final delayed = Completer<Object?>();
      final result = tvReadManifest(original, 'tv', (uri) async {
        urls.add(uri);
        if (uri == original) return delayed.future;
        return manifest;
      });
      await tester.pump(const Duration(seconds: 3));
      expect(urls, [original]);
      await tester.pump(const Duration(seconds: 1));
      expect(urls, [original, api]);
      expect((await result).apk, original.resolve('tv.apk'));
      delayed.completeError(TimeoutException('late'));
      await tester.pump();
      expect(urls, [original, api]);
    });

    test(
      'the API cannot bypass validation and custom feeds stay private',
      () async {
        final custom = Uri.parse('https://example.org/tv.json');
        final urls = <Uri>[];
        Future<Object?> read(Uri uri) async {
          urls.add(uri);
          if (uri == api) return {...manifest, 'sha256': 'bad'};
          throw TimeoutException('offline');
        }

        await expectLater(
          tvReadManifest(original, 'tv', read),
          throwsFormatException,
        );
        await expectLater(
          tvReadManifest(custom, 'tv', read),
          throwsA(isA<TimeoutException>()),
        );
        expect(urls, [original, api, custom]);
      },
    );
  });

  test('update metadata rejects missing fields and dates outside the platform range', () {
    final now = DateTime.utc(2026, 12, 16);
    expect(tvCheckDue(now, 9223372036854775807), isTrue);
    expect(tvCheckDue(now, -9223372036854775808), isTrue);
    final valid = {
      'versionName': '1.0',
      'package': 'tv',
      'versionCode': 12,
      'sha256': 'a' * 64,
      'apk': 'tv.apk',
    };
    for (final change in [
      {'apk': '  '},
      {'versionCode': 0},
      {'versionName': ''},
      {'size': 536870913},
    ]) {
      expect(
        () => TvRelease.from(
          {...valid, ...change},
          Uri.parse(tvGithubFeed),
          'tv',
        ),
        throwsFormatException,
      );
    }
    expect(
      const TvDownloadProgress(1048576, 0, copying: true).message,
      contains('读取安装包'),
    );
  });
  testWidgets(
    'large text and disabled notifications still show background controls',
    (tester) async {
      final task = Completer<TvVerifiedApk>();
      TvLook.font = 1.15;
      addTearDown(() => TvLook.font = 1);
      await tester.pumpWidget(
        MaterialApp(
          home: TvUpdatePage(
            title: '正在更新',
            notes: '',
            online: true,
            resume: true,
            background: true,
            abort: () {},
            install: (_, _) async => null,
            prepare: (report, _) {
              report(
                TvDownloadProgress(
                  1048576,
                  73400320,
                  speed: 131072,
                  running: true,
                  detail: '4 秒后切换下载源并重试（3/3）',
                  source: 'a' * 120,
                  notifications: false,
                ),
              );
              return task.future;
            },
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('通知未开启'), findsOneWidget);
      expect(find.text('暂停并保留进度'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      task.complete((version: '2', path: '/tmp/file', sha: 'test'));
      await tester.pump();
    },
  );
  test('TV releases use the version name alone and keep the Android code for verification', () {
    const asset =
        'https://github.com/ertcm/PiliPlus/releases/download/tv-v2.3.0/PiliPlus-TV-2.3.0.apk';
    final release = TvRelease.from(
      {
        'package': 'tv',
        'versionName': '2.3.0',
        'versionCode': 20300000,
        'apk': 'https://raw.example/PiliPlus-TV-2.3.0.apk',
        'mirrors': [asset],
        'sha256': 'a' * 64,
      },
      Uri.parse(tvGithubFeed),
      'tv',
    );
    expect(release.name, '2.3.0');
    expect(release.code, greaterThan(20261223));
    expect(
      release.matchesPackage({'code': 20300000, 'sha256': 'a' * 64}),
      isTrue,
    );
    expect(
      release.matchesPackage({'code': 20261223, 'sha256': 'a' * 64}),
      isFalse,
    );
    expect(tvDownloadUrls(release, 0, '', official: true), [
      Uri.parse(asset),
      release.apk,
    ]);
    expect(tvDownloadUrls(release, 2, '', official: true), [Uri.parse(asset)]);
    expect(tvDownloadUrls(release, 2, '', official: false), [release.apk]);
  });

  test('only automatic official updates add a commit-pinned Contents API mirror', () {
    final revision = 'a' * 40;
    const name = 'PiliPlus-TV-2.3.2.apk';
    List<Uri> sources(int mode, String ref, {bool official = true}) {
      final release = TvRelease(
        '2.3.2',
        20300002,
        Uri.parse(
          'https://raw.githubusercontent.com/ertcm/PiliPlus/$ref/$name',
        ),
        'b' * 64,
        '',
      );
      return tvDownloadUrls(release, mode, '', official: official);
    }

    final automatic = sources(0, revision);
    expect(automatic.first.host, 'github.com');
    expect(
      automatic[1].toString(),
      'https://api.github.com/repos/ertcm/PiliPlus/contents/$name?ref=$revision',
    );
    expect(automatic.last.host, 'raw.githubusercontent.com');
    expect(sources(0, 'main'), hasLength(2));
    expect(sources(1, revision), [automatic.last]);
    expect(sources(2, revision), [automatic.first]);
    expect(sources(0, revision, official: false), [automatic.last]);
  });

  test('a mismatched file cannot produce a GitHub release URL', () {
    final release = TvRelease(
      '2.3.1',
      20300001,
      Uri.parse('https://raw.example/PiliPlus-TV-2.3.0.apk'),
      'b' * 64,
      '',
    );
    expect(tvDownloadUrls(release, 2, '', official: true), [release.apk]);
  });

  test('only official feeds derive Releases URLs and modes respect selection', () {
    final release = TvRelease.from(
      {
        'package': 'tv',
        'versionName': '2.2.1',
        'versionCode': 16,
        'apk': 'https://raw.example/PiliPlus-TV-2.2.1-16.apk',
        'sha256': 'a' * 64,
        'mirrors': [
          'http://unsafe/x',
          'https://mirror.example/x',
          'https://mirror.example/x',
        ],
      },
      Uri.parse(tvGithubFeed),
      'tv',
    );
    List<Uri> sources(int mode, {bool official = true}) => tvDownloadUrls(
      release,
      mode,
      'https://user.example/releases/',
      official: official,
    );
    final automatic = sources(0);
    expect(automatic.map((u) => u.host), [
      'github.com',
      'raw.example',
      'mirror.example',
    ]);
    expect(
      automatic.first.path,
      '/ertcm/PiliPlus/releases/download/tv-v2.2.1-16/PiliPlus-TV-2.2.1-16.apk',
    );
    expect(sources(1), [release.apk]);
    expect(sources(2), [automatic.first]);
    expect(
      sources(3).first.toString(),
      'https://user.example/releases/PiliPlus-TV-2.2.1-16.apk',
    );
    expect(sources(0, official: false), automatic.skip(1));
    expect(
      tvDownloadUrls(release, 3, 'http://unsafe', official: false),
      automatic.skip(1),
    );
  });

  testWidgets('short menu refreshes once, held menu only opens shortcuts', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Remote(
          onKey: (key) => events.add(key.name),
          onMenuHold: () => events.add('held'),
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyM);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyM);
    expect(events, ['menu', 'held']);
    const menu = LogicalKeyboardKey.contextMenu;
    await tester.sendKeyDownEvent(menu);
    await tester.sendKeyRepeatEvent(menu);
    await tester.sendKeyRepeatEvent(menu);
    await tester.sendKeyUpEvent(menu);
    await tester.pump(const Duration(milliseconds: 700));
    expect(events, ['menu', 'held', 'held']);
    await tester.sendKeyEvent(menu);
    expect(events.last, 'menu');
  });

  for (final pause in [false, true]) {
    testWidgets('active update reports rate and ETA, pause=$pause', (
      tester,
    ) async {
      final file = Completer<TvVerifiedApk>();
      var aborted = false, background = false, installed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => TvUpdatePage(
                  title: '更新',
                  notes: '',
                  online: true,
                  resume: true,
                  background: true,
                  onBackground: () => background = true,
                  abort: () => aborted = true,
                  prepare: (report, _) {
                    report(
                      const TvDownloadProgress(
                        1048576,
                        4194304,
                        speed: 524288,
                        source: 'example.org',
                        running: true,
                      ),
                    );
                    return file.future;
                  },
                  install: (_, _) async {
                    installed = true;
                    return null;
                  },
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.textContaining('512.0 KB/s'), findsOneWidget);
      expect(find.textContaining('预计还需 6 秒'), findsOneWidget);
      expect(find.textContaining('example.org'), findsOneWidget);
      if (pause) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      file.complete((path: 'next.apk', version: '16', sha: 'verified'));
      await tester.pumpAndSettle();
      expect(aborted, pause);
      expect(background, !pause);
      expect(installed, isFalse);
      expect(find.byType(TvUpdatePage), findsNothing);
    });
  }

  testWidgets('narrow bylines preserve the date beside a long author', (
    tester,
  ) async {
    final stamp = DateTime(2026, 2, 3, 23, 1).millisecondsSinceEpoch ~/ 1000;
    expect(tvPublishedDate(null), isNull);
    expect(tvPublishedDate(0), isNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 130,
            child: TvByline('a very long name for a creator', stamp),
          ),
        ),
      ),
    );
    expect(find.text('2026-02-03'), findsOneWidget);
    expect(
      tester.getTopRight(find.text('2026-02-03')).dx,
      lessThanOrEqualTo(465),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'update progress, verified file, failed default install and manual chooser',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final file = Completer<TvVerifiedApk>();
      final attempts = <bool>[];
      late ValueChanged<TvDownloadProgress> report;
      await tester.pumpWidget(
        MaterialApp(
          home: TvUpdatePage(
            title: '更新',
            notes: '新版本',
            online: true,
            abort: () {},
            prepare: (progress, cancelled) {
              report = progress;
              return file.future;
            },
            install: (sha, chooser) async {
              expect(sha, 'verified');
              attempts.add(chooser);
              if (!chooser) {
                throw PlatformException(code: 'INSTALL', message: '启动失败');
              }
              return '已打开';
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      report(const TvDownloadProgress(1048576, 0));
      await tester.pump();
      expect(find.text('已下载 1.0 MB'), findsOneWidget);
      report(const TvDownloadProgress(1048576, 4194304));
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .25,
      );
      report(const TvDownloadProgress(4194304, 4194304, verifying: true));
      await tester.pump();
      expect(find.text('正在校验安装包'), findsOneWidget);
      expect(attempts, isEmpty);
      file.complete((
        path: '/cache/tv-updates/next.apk',
        version: '2+15',
        sha: 'verified',
      ));
      await tester.pumpAndSettle();
      expect(attempts, [false]);
      expect(find.text('/cache/tv-updates/next.apk'), findsOneWidget);
      expect(find.textContaining('启动失败'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(attempts, [false, true]);
      expect(find.text('已打开'), findsOneWidget);
    },
  );

  testWidgets('cancelling an active update prevents a late installer launch', (
    tester,
  ) async {
    final file = Completer<TvVerifiedApk>();
    late bool Function() cancelled;
    var aborted = false, installed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => TvUpdatePage(
                title: '更新',
                notes: '',
                online: true,
                abort: () {
                  aborted = true;
                },
                prepare: (_, check) {
                  cancelled = check;
                  return file.future;
                },
                install: (_, chooser) async {
                  installed = true;
                  return null;
                },
              ),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载安装包'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(aborted, isTrue);
    expect(cancelled(), isTrue);
    file.complete((path: '/x', version: '1', sha: 'test'));
    await tester.pumpAndSettle();
    expect(installed, isFalse);
    expect(find.byType(TvUpdatePage), findsNothing);
  });

  testWidgets('rejected packages never expose an installer', (tester) async {
    var installed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: TvUpdatePage(
          title: '检查',
          notes: '',
          online: false,
          abort: () {},
          prepare: (_, check) async => throw const FormatException('签名不一致'),
          install: (_, chooser) async {
            installed = true;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(installed, isFalse);
    expect(find.text('签名不一致'), findsOneWidget);
    expect(find.text('安装（选择安装器）'), findsNothing);
  });
  testWidgets(
    'held seek advances without OS repeats and stops on up or reversal',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final taps = <TvKey>[], repeats = <TvKey>[];
      var ends = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Remote(
            onKey: taps.add,
            onRepeat: repeats.add,
            onRelease: () {
              ends++;
            },
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      const right = LogicalKeyboardKey.arrowRight,
          left = LogicalKeyboardKey.arrowLeft;
      await tester.sendKeyDownEvent(right);
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, [TvKey.right]);
      expect(repeats, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
      expect(repeats, List.filled(6, TvKey.right));
      await tester.sendKeyRepeatEvent(right);
      expect(repeats.length, 6);
      await tester.sendKeyDownEvent(left);
      expect(ends, 1);
      await tester.sendKeyUpEvent(right);
      await tester.pump(const Duration(milliseconds: 450));
      expect(repeats.last, TvKey.left);
      await tester.sendKeyUpEvent(left);
      await tester.pump(const Duration(seconds: 2));
      expect(ends, 2);
      expect(repeats.length, 7);
      await tester.sendKeyEvent(right);
      expect(taps, [TvKey.right, TvKey.left, TvKey.right]);
      expect(ends, 3);
      await tester.pump(const Duration(seconds: 1));
      expect(repeats.length, 7);
    },
  );

  test('featured layout leaves enough room for complete text lines', () {
    final before = TvLook.font;
    addTearDown(() => TvLook.font = before);
    for (final font in [.85, 1.0, 1.15]) {
      TvLook.font = font;
      for (final size in [
        const Size(1024, 576),
        const Size(1092, 504),
        const Size(1086, 458),
      ]) {
        for (final columns in [3, 4, 5]) {
          final width = (size.width - 107 - 16 - 17 * (columns - 1)) / columns;
          final fit = tvShowcaseFit(size.height - 68, width);
          expect(fit.lines, greaterThanOrEqualTo(1));
          final text = 14 + (fit.lines * 19 + 16) * font;
          expect(
            68 + fit.height + 56 + width * 9 / 16 + text,
            lessThanOrEqualTo(size.height),
          );
          if (columns == 4) expect(fit.lines, greaterThan(0));
        }
      }
    }
  });

  testWidgets('TV focus follows theme changes without losing the remote', (
    tester,
  ) async {
    final keys = <TvKey>[];
    Future<Color> render(Color primary) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: ColorScheme.dark(primary: primary)),
          home: Remote(
            onKey: keys.add,
            child: TvBackdrop(
              child: TvStage(
                child: Center(
                  child: TvButton(
                    '播放',
                    focused: true,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      final button = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byType(TvButton),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return (button.decoration! as BoxDecoration).color!;
    }

    final pink = await render(const Color(0xffff80ac));
    final mint = await render(const Color(0xff64efcd));
    expect(pink, isNot(mint));
    expect(keys, [TvKey.ok, TvKey.ok]);
    expect(mint.computeLuminance(), greaterThan(ink.computeLuminance()));
  });

  testWidgets('TV stage preserves a readable canvas across display sizes', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [
      Size(640, 360),
      Size(1920, 1080),
      Size(780, 360),
      Size(1280, 720),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        const MaterialApp(
          home: TvStage(child: SizedBox.expand(key: Key('stage'))),
        ),
      );
      await tester.pump();
      final canvas = tester.getSize(find.byKey(const Key('stage')));
      expect(canvas.width, greaterThanOrEqualTo(1023.99));
      expect(canvas.height, greaterThanOrEqualTo(503.99));
      expect(canvas.aspectRatio, closeTo(size.aspectRatio, .001));
    }
  });

  testWidgets('system overlays cancel a held key without a stray tap', (
    tester,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Remote(
          onKey: (key) => events.add(key.name),
          onHold: () => events.add('held'),
          onRepeat: (_) => events.add('repeat'),
          onRelease: () => events.add('released'),
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.arrowRight,
    ]) {
      await tester.sendKeyDownEvent(key);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(seconds: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.sendKeyUpEvent(key);
    }
    expect(events, ['right', 'released']);
  });

  testWidgets('back cancels a pending long press', (tester) async {
    final keys = <TvKey>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Remote(
          onKey: keys.add,
          onHold: () => fail('A dismissed card cannot open a menu'),
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    expect(keys, [TvKey.back]);
  });

  testWidgets('hold opens card actions without starting playback', (
    tester,
  ) async {
    final keys = <TvKey>[];
    var holds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Remote(
          onKey: keys.add,
          onHold: () => holds++,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    expect(holds, 1);
    expect(keys, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(keys, [TvKey.ok]);
  });

  test('TV center, media and keyboard keys use the same actions', () {
    expect(tvKey(LogicalKeyboardKey.select), TvKey.ok);
    expect(tvKey(LogicalKeyboardKey.enter), TvKey.ok);
    expect(tvKey(LogicalKeyboardKey.mediaPlayPause), TvKey.toggle);
    expect(tvKey(LogicalKeyboardKey.mediaFastForward), TvKey.right);
    expect(tvKey(LogicalKeyboardKey.contextMenu), TvKey.menu);
    expect(tvKey(LogicalKeyboardKey.audioVolumeUp), isNull);
  });

  testWidgets(
    'held arrows repeat, held OK fires once, Android back is consumed',
    (tester) async {
      final keys = <TvKey>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Remote(onKey: keys.add, child: const SizedBox.expand()),
        ),
      );
      await tester.pump();
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.enter,
      ]) {
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyRepeatEvent(key);
        await tester.sendKeyUpEvent(key);
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(keys, [TvKey.down, TvKey.down, TvKey.ok, TvKey.back]);
    },
  );

  testWidgets(
    'a dense danmaku list builds visible labels and jumps to a time group',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1080, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final built = <int>{};
      int? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Remote(
              onKey: (k) async {
                if (k == TvKey.ok) {
                  result = await chooseTvIndexed(
                    context,
                    '弹幕列表',
                    9122,
                    (i) {
                      built.add(i);
                      return 'message $i';
                    },
                    initial: 520,
                    jumps: const [
                      (index: 0, title: '00:00'),
                      (index: 500, title: '00:10'),
                      (index: 7013, title: '02:00'),
                    ],
                  );
                }
              },
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await tester.pump();
      await press(LogicalKeyboardKey.enter);
      expect(find.text('message 520'), findsOneWidget);
      await press(LogicalKeyboardKey.contextMenu);
      expect(find.text('按时间定位'), findsOneWidget);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.enter);
      expect(find.text('message 7013'), findsOneWidget);
      expect(find.textContaining('7014 / 9122'), findsOneWidget);
      expect(built.length, lessThan(80));
      await press(LogicalKeyboardKey.enter);
      expect(result, 7013);
    },
  );

  testWidgets('a long picker scrolls to selection and hands focus back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(960, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final keys = <TvKey>[];
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Remote(
            onKey: (key) async {
              keys.add(key);
              if (key == TvKey.ok) {
                result = await chooseTv(
                  context,
                  '选集',
                  List.generate(40, (i) => 'Episode $i'),
                  initial: 28,
                );
              }
            },
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('Episode 29'), findsOneWidget);
    expect(find.textContaining('30 / 40'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.textContaining('30 / 40'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(find.textContaining('30 / 40'), findsOneWidget);
    expect(keys, [TvKey.ok]);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, 29);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(keys, [TvKey.ok, TvKey.left]);
  });
}

import 'dart:io';

import 'package:PiliPlus/pages/tv/update_manifest.dart';
import 'package:PiliPlus/pages/tv/update_page.dart';
import 'package:PiliPlus/pages/tv/updates.dart';
import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory scratch;
  const channel = MethodChannel('piliplus.tv/device');
  final release = TvRelease(
    '2.2.1',
    16,
    Uri.https('example.invalid', '/update.apk'),
    'a' * 64,
    '新版本',
  );
  const package = 'com.example.piliplus.tv';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() async {
    scratch = await Directory.systemTemp.createTemp('tv-update-');
    tmpDirPath = appSupportDirPath = scratch.path;
    downloadPath = defDownloadPath;
    await GStorage.init();
    PackageInfo.setMockInitialValues(
      appName: 'TV',
      packageName: package,
      version: '2.2.1',
      buildNumber: '15',
      buildSignature: '',
    );
    final cache = await Directory('${scratch.path}/tv-updates').create();
    await File('${cache.path}/next.apk').writeAsString('stub');
  });
  tearDownAll(() async {
    await Hive.close();
    await scratch.delete(recursive: true);
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    TvLook.font = 1;
  });

  for (final state in [
    'verified',
    'public',
    'wrong digest',
    'wrong code',
    'invalid package',
  ]) {
    testWidgets('check completed package after process restart • $state', (
      tester,
    ) async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'checkPackage':
            if (state == 'invalid package') {
              throw PlatformException(code: 'PACKAGE');
            }
            return {
              'sha256': state == 'wrong digest' ? 'b' * 64 : release.sha,
              'code': state == 'wrong code' ? 17 : 16,
              'version': release.name,
              if (state == 'public') 'path': '/sdcard/Download/PiliPlus-TV.apk',
            };
          case 'updateState':
            return <String, dynamic>{};
          case 'installPackage':
            expect(call.arguments['sha256'], release.sha);
            expect(call.arguments['chooser'], isTrue);
            return '已请求安装';
          default:
            return null;
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => tvUpdate(context, pending: release),
              child: const Text('检查更新'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      expect(calls, contains('checkPackage'));
      expect(calls, isNot(contains('updateStart')));
      expect(calls, isNot(contains('installPackage')));
      if (state == 'verified' || state == 'public') {
        expect(find.text('安装（选择安装器）'), findsOneWidget);
        final path = state == 'public'
            ? '/sdcard/Download/PiliPlus-TV.apk'
            : 'tv-updates/next.apk';
        expect(find.textContaining(path), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(calls, contains('installPackage'));
        expect(find.text('已请求安装'), findsOneWidget);
      } else {
        expect(find.text('下载安装包'), findsOneWidget);
        final before = GStorage.setting.get('tv.downloadMode');
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
        await tester.pumpAndSettle();
        expect(find.textContaining('本次下载渠道'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.textContaining('清单原始地址'), findsOneWidget);
        expect(GStorage.setting.get('tv.downloadMode'), before);
        expect(find.text('安装（选择安装器）'), findsNothing);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(TvUpdatePage), findsNothing);
    });
  }
}

import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Retry only the failed stage. The recovery UI must work before Hive, GetX,
/// themes, accounts and the normal navigation tree are ready.
Future<void> tvPrepare(
  String stage,
  Future<void> Function() prepare, {
  Future<void> Function(String)? recovery,
}) async {
  while (true) {
    try {
      await prepare();
      return;
    } catch (_) {
      if (recovery != null) {
        await recovery(stage);
        continue;
      }
      final retry = Completer<void>();
      runApp(
        TvStartupFailure(
          key: UniqueKey(),
          stage: stage,
          retry: retry.complete,
        ),
      );
      await retry.future;
    }
  }
}

class TvStartupFailure extends StatefulWidget {
  const TvStartupFailure({super.key, required this.stage, required this.retry});
  final String stage;
  final VoidCallback retry;
  @override
  State<TvStartupFailure> createState() => _TvStartupFailureState();
}

class _TvStartupFailureState extends State<TvStartupFailure> {
  bool exit = false, waiting = false;

  void _retry() {
    if (waiting) return;
    setState(() => waiting = true);
    widget.retry();
  }

  void _key(TvKey key) {
    if (key == TvKey.back || key == TvKey.ok && exit) {
      SystemNavigator.pop();
    } else if (key == TvKey.ok) {
      _retry();
    } else if (!waiting && (key == TvKey.left || key == TvKey.right)) {
      setState(() => exit = key == TvKey.right);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.brown,
        brightness: Brightness.dark,
      ),
    ),
    home: Material(
      color: canvas,
      child: Remote(
        onKey: _key,
        child: TvStage(
          child: Center(
            child: SizedBox(
              width: 620,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'PiliPlus TV',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: soft,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    '暂时无法读取${widget.stage}',
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '请检查电视剩余空间和存储设备。重试会保留账号、设置和离线视频。',
                    style: TextStyle(fontSize: 18, color: soft, height: 1.5),
                  ),
                  const SizedBox(height: 32),
                  if (waiting)
                    const Text('正在重试…')
                  else
                    Row(
                      children: [
                        TvButton(
                          '重试',
                          icon: Icons.refresh_rounded,
                          focused: !exit,
                          onTap: _retry,
                        ),
                        const SizedBox(width: 16),
                        TvButton(
                          '退出',
                          focused: exit,
                          onTap: SystemNavigator.pop,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

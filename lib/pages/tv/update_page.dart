import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvDownloadProgress {
  const TvDownloadProgress(this.received, this.total, {this.verifying = false});
  final int received, total;
  final bool verifying;

  double? get fraction =>
      verifying || total <= 0 ? null : (received / total).clamp(0.0, 1.0);
  int? get percent => fraction == null ? null : (fraction! * 100).floor();
  String get message {
    if (verifying) return '正在校验安装包';
    String mb(int n) => (n / 1048576).toStringAsFixed(1);
    if (total <= 0) return received == 0 ? '准备下载' : '已下载 ${mb(received)} MB';
    return '$percent%     ${mb(received)} / ${mb(total)} MB';
  }
}

typedef TvVerifiedApk = ({String version, String path, String sha});

class TvUpdatePage extends StatefulWidget {
  const TvUpdatePage({
    super.key,
    required this.title,
    required this.notes,
    required this.online,
    required this.prepare,
    required this.install,
    required this.abort,
  });
  final String title, notes;
  final bool online;
  final Future<TvVerifiedApk> Function(
    ValueChanged<TvDownloadProgress> progress,
    bool Function() cancelled,
  )
  prepare;
  final Future<String?> Function(String sha, bool chooser) install;
  final VoidCallback abort;

  @override
  State<TvUpdatePage> createState() => _TvUpdatePageState();
}

class _TvUpdatePageState extends State<TvUpdatePage> {
  final scroll = ScrollController();
  TvDownloadProgress? progress;
  TvVerifiedApk? apk;
  String? status;
  bool installing = false, cancelled = false, closeSelected = false;
  bool get active => progress != null;

  @override
  void initState() {
    super.initState();
    if (!widget.online) _start();
  }

  @override
  void dispose() {
    if (active) widget.abort();
    scroll.dispose();
    super.dispose();
  }

  String _error(Object e) => switch (e) {
    PlatformException() => e.message ?? '系统无法处理安装包',
    FormatException() => e.message,
    _ => '更新失败，请检查网络、文件和剩余空间',
  };

  Future<void> _start() async {
    if (active || installing || cancelled) return;
    setState(() {
      status = null;
      closeSelected = false;
      progress = TvDownloadProgress(0, 0, verifying: !widget.online);
    });
    try {
      final result = await widget.prepare((p) {
        if (mounted && !cancelled) setState(() => progress = p);
      }, () => cancelled || !mounted);
      if (!mounted || cancelled) return;
      setState(() {
        apk = result;
        progress = null;
        status = '校验通过，可以安装';
      });
      if (widget.online &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        await _install(false);
      }
    } catch (e) {
      if (mounted && !cancelled) {
        setState(() {
          status = _error(e);
          progress = null;
        });
      }
    } finally {
      if (cancelled && mounted) Navigator.pop(context);
    }
  }

  Future<void> _install(bool chooser) async {
    if (installing || apk == null) return;
    setState(() {
      installing = true;
      status = chooser ? '正在打开安装器选择器' : '正在打开系统安装器';
    });
    try {
      final message = await widget.install(apk!.sha, chooser);
      if (mounted) setState(() => status = message ?? '请在系统安装界面确认');
    } catch (e) {
      if (mounted) setState(() => status = '${_error(e)}，请尝试选择安装器');
    } finally {
      if (mounted) setState(() => installing = false);
    }
  }

  void _close() {
    if (installing || cancelled) return;
    if (active) {
      setState(() => cancelled = true);
      widget.abort();
    } else {
      Navigator.pop(context);
    }
  }

  void _action() {
    if (installing || cancelled) return;
    if (active || closeSelected) {
      _close();
      return;
    }
    if (apk == null) {
      _start();
    } else {
      _install(true);
    }
  }

  void _key(TvKey key) {
    if (key == TvKey.back) {
      _close();
      return;
    }
    if (key == TvKey.ok) {
      _action();
      return;
    }
    if (active || installing) return;
    if (key == TvKey.left || key == TvKey.right) {
      setState(() => closeSelected = key == TvKey.right);
    } else if ((key == TvKey.up || key == TvKey.down) && scroll.hasClients) {
      scroll.jumpTo(
        (scroll.offset + (key == TvKey.down ? 90 : -90)).clamp(
          0.0,
          scroll.position.maxScrollExtent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = tvAccent(context);
    return Remote(
      onKey: _key,
      child: Material(
        type: MaterialType.transparency,
        child: TvStage(
          child: Center(
            child: Container(
              width: 680,
              constraints: const BoxConstraints(maxHeight: 420),
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: canvas,
                borderRadius: BorderRadius.circular(23),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    apk == null ? widget.title : '安装包已就绪    ${apk!.version}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (apk == null && !active && widget.notes.isNotEmpty)
                    Flexible(
                      child: SingleChildScrollView(
                        controller: scroll,
                        child: Text(
                          widget.notes,
                          style: const TextStyle(color: soft, height: 1.5),
                        ),
                      ),
                    ),
                  if (progress case final p?) ...[
                    Text(
                      cancelled ? '正在取消' : p.message,
                      style: TextStyle(color: accent, fontSize: 18),
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: p.fraction,
                      color: accent,
                      backgroundColor: Colors.white12,
                      minHeight: 7,
                    ),
                  ],
                  if (apk case final file?) ...[
                    const Text('安装包路径（应用缓存）', style: TextStyle(color: soft)),
                    const SizedBox(height: 8),
                    Text(file.path, style: const TextStyle(height: 1.45)),
                  ],
                  if (status != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      status!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: accent),
                    ),
                  ],
                  const SizedBox(height: 26),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (!active) ...[
                        TvButton(
                          apk != null
                              ? '安装（选择安装器）'
                              : status != null
                              ? '重试'
                              : '下载安装包',
                          focused: !closeSelected && !installing,
                          onTap: () {
                            closeSelected = false;
                            _action();
                          },
                          icon: apk != null
                              ? Icons.install_mobile
                              : Icons.download_rounded,
                        ),
                        const SizedBox(width: 14),
                      ],
                      TvButton(
                        active ? '取消' : '返回',
                        focused: active || closeSelected,
                        onTap: _close,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

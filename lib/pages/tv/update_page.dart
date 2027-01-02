import 'dart:async';

import 'package:PiliPlus/pages/tv/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class TvDownloadProgress {
  const TvDownloadProgress(
    this.received,
    this.total, {
    this.verifying = false,
    this.speed = 0,
    this.source = '',
    this.detail = '',
    this.running = false,
    this.notifications = true,
    this.copying = false,
  });
  final int received, total;
  final int speed;
  final String source, detail;
  final bool running, notifications, copying;
  final bool verifying;

  String get estimate {
    if (speed <= 0 || verifying) return '';
    final rate = speed >= 1048576
        ? '${(speed / 1048576).toStringAsFixed(1)} MB/s'
        : '${(speed / 1024).toStringAsFixed(1)} KB/s';
    if (total <= received) return rate;
    final seconds = ((total - received) / speed).ceil();
    final time = seconds >= 3600
        ? '${seconds ~/ 3600} 小时 ${seconds % 3600 ~/ 60} 分'
        : seconds >= 60
        ? '${seconds ~/ 60} 分 ${seconds % 60} 秒'
        : '$seconds 秒';
    return '$rate    ·    预计还需 $time';
  }

  double? get fraction =>
      verifying || total <= 0 ? null : (received / total).clamp(0.0, 1.0);
  int? get percent => fraction == null ? null : (fraction! * 100).floor();
  String get message {
    if (verifying) return '正在校验安装包';
    String mb(int n) => (n / 1048576).toStringAsFixed(1);
    if (copying) return '正在读取安装包    ${mb(received)} MB';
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
    this.channel,
    this.changeChannel,
    this.resume = false,
    this.background = false,
    this.onBackground,
  });
  final String Function()? channel;
  final Future<void> Function()? changeChannel;
  final String title, notes;
  final bool online;
  final Future<TvVerifiedApk> Function(
    ValueChanged<TvDownloadProgress> progress,
    bool Function() cancelled,
  )
  prepare;
  final Future<String?> Function(String sha, bool chooser) install;
  final VoidCallback abort;
  final bool resume, background;
  final VoidCallback? onBackground;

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
  bool get canLeave => active && widget.background && progress!.running;
  bool detached = false;

  @override
  void initState() {
    super.initState();
    if (!widget.online || widget.resume) _start();
  }

  @override
  void dispose() {
    if (active && !canLeave && !cancelled) widget.abort();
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
      }, () => cancelled || detached || !mounted);
      if (!mounted || cancelled || detached) return;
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
      if (mounted && !cancelled && !detached) {
        setState(() {
          status = _error(e);
          progress = null;
        });
      }
    } finally {
      if (cancelled && mounted) {
        final route = ModalRoute.of(context);
        if (route?.isCurrent == true) {
          Navigator.pop(context);
        } else if (route != null && route.isActive) {
          Navigator.of(context).removeRoute(route);
        }
      }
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

  void _close({bool pause = false}) {
    if (installing || cancelled || detached) return;
    if (canLeave && !pause) {
      detached = true;
      widget.onBackground?.call();
      Navigator.pop(context);
      return;
    }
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
      _close(pause: closeSelected);
      return;
    }
    if (apk == null) {
      _start();
    } else {
      _install(true);
    }
  }

  Future<void> _change() async {
    if (active || apk != null || widget.channel == null) return;
    await widget.changeChannel?.call();
    if (mounted) setState(() {});
  }

  void _key(TvKey key) {
    if (key == TvKey.menu) {
      _change();
      return;
    }
    if (key == TvKey.back) {
      _close();
      return;
    }
    if (key == TvKey.ok) {
      _action();
      return;
    }
    if ((active && !canLeave) || installing) return;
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
                  if (apk == null && !active && widget.channel != null)
                    GestureDetector(
                      onTap: _change,
                      child: Text(
                        '本次渠道    ${widget.channel!()}    ·    菜单键切换',
                        style: const TextStyle(fontSize: 17),
                      ),
                    ),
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
                      cancelled ? (canLeave ? '正在暂停' : '正在取消') : p.message,
                      style: TextStyle(color: accent, fontSize: 18),
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: p.fraction,
                      color: accent,
                      backgroundColor: Colors.white12,
                      minHeight: 7,
                    ),
                    if (p.running) ...[
                      const SizedBox(height: 14),
                      if (p.estimate.isNotEmpty)
                        Text(p.estimate, style: const TextStyle(fontSize: 16)),
                      if (p.detail.isNotEmpty && !p.verifying)
                        Text(p.detail, style: const TextStyle(fontSize: 16)),
                      if (p.source.isNotEmpty)
                        Text(
                          '下载源    ${p.source}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: soft, height: 1.7),
                        ),
                      Text(
                        p.notifications
                            ? '返回后继续下载，可从「检查更新」查看进度。'
                            : '通知未开启。返回后继续下载，可在「检查更新」查看进度。',
                        style: const TextStyle(color: soft, height: 1.6),
                      ),
                    ],
                  ],
                  if (apk case final file?) ...[
                    Text(
                      file.path.contains('/Download/')
                          ? '安装包已保存，可从文件管理器打开'
                          : '安装包在应用缓存，可从「检查更新」导出至 Download',
                      style: const TextStyle(color: soft),
                    ),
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
                      if (canLeave) ...[
                        TvButton(
                          '后台下载',
                          focused: !closeSelected,
                          onTap: _close,
                        ),
                        const SizedBox(width: 14),
                      ],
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
                        canLeave
                            ? '暂停并保留进度'
                            : active
                            ? '取消'
                            : '返回',
                        focused: active && !canLeave || closeSelected,
                        onTap: () => _close(pause: true),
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

import 'dart:async';
import 'dart:io';

/// Connection attempts may overlap. Only the winning, authenticated socket
/// reaches HttpClient, so racing routes never sends an extra HTTP request.
class TvCommunityTransport {
  TvCommunityTransport({required this.ipv4Only, this.proxy, this.context});

  final bool ipv4Only;
  final ({String host, int port})? proxy;
  final SecurityContext? context;

  // A shared client can serve concurrent requests. Keep connection stages
  // attached to the request which created the socket, not a global listener.
  static final _stageKey = Object();
  static Future<T> observe<T>(
    Future<T> Function() request,
    void Function(String) stage,
  ) => runZoned(request, zoneValues: {_stageKey: stage});

  HttpClient createClient({
    void Function(String)? stage,
    InternetAddressType? family,
  }) {
    final client = HttpClient(context: context)
      ..idleTimeout = const Duration(seconds: 15);
    final route = proxy;
    if (route != null) {
      client.findProxy = (_) => 'PROXY ${route.host}:${route.port}';
    }
    client.connectionFactory = (uri, proxyHost, proxyPort) async {
      final tunnel = proxyHost != null;
      final host = proxyHost ?? uri.host;
      final port = proxyPort ?? uri.port;
      final secure = !tunnel && uri.isScheme('https');
      return open(
        host,
        port,
        secure: secure,
        family: family,
        stage: stage ?? Zone.current[_stageKey] as void Function(String)?,
        tunnel: tunnel,
      );
    };
    return client;
  }

  ConnectionTask<Socket> open(
    String host,
    int port, {
    required bool secure,
    bool tunnel = false,
    InternetAddressType? family,
    void Function(String)? stage,
    Future<List<InternetAddress>> Function(String, InternetAddressType)? lookup,
  }) {
    final result = Completer<Socket>();
    final tasks = <ConnectionTask<Socket>>{};
    final families = [
      if (family != InternetAddressType.IPv6) InternetAddressType.IPv4,
      if (!ipv4Only && family != InternetAddressType.IPv4)
        InternetAddressType.IPv6,
    ];
    void stop() {
      for (final pending in tasks.toList()) {
        pending.cancel();
      }
      tasks.clear();
    }

    Future<void> connect(InternetAddress ip, int delay) async {
      if (delay > 0) await Future<void>.delayed(Duration(milliseconds: delay));
      if (result.isCompleted) return;
      stage?.call('TCP');
      final task = await Socket.startConnect(ip, port);
      tasks.add(task);
      try {
        if (result.isCompleted) task.cancel();
        Socket socket = await task.socket;
        if (!result.isCompleted && secure) {
          stage?.call('TLS');
          // Keep the original hostname for SNI and certificate validation.
          socket = await SecureSocket.secure(
            socket,
            host: host,
            context: context,
          );
        }
        if (result.isCompleted) {
          socket.destroy();
          return;
        }
        if (tunnel) stage?.call('代理隧道');
        tasks.remove(task);
        result.complete(socket);
        stop();
      } finally {
        tasks.remove(task);
      }
    }

    Object? lastError;
    Future<void> attempt(InternetAddress ip, int delay) async {
      try {
        await connect(ip, delay);
      } catch (e) {
        if (lastError is! HandshakeException) lastError = e;
      }
    }

    Future<void> resolve(InternetAddressType type) async {
      try {
        final ips =
            await (lookup?.call(host, type) ??
                InternetAddress.lookup(host, type: type));
        if (result.isCompleted) return;
        final choices = ips
            .where((ip) => ip.type == type)
            .toSet()
            .take(2)
            .toList();
        final offset = families.length > 1 && type == InternetAddressType.IPv6
            ? 250
            : 0;
        await Future.wait([
          for (final (i, ip) in choices.indexed) attempt(ip, offset + i * 450),
        ]);
      } on SocketException catch (e) {
        lastError ??= e;
      }
    }

    stage?.call('DNS');
    unawaited(
      Future.wait(families.map(resolve)).then<void>(
        (_) {
          if (!result.isCompleted) {
            result.completeError(
              lastError ?? const SocketException('No usable address'),
            );
          }
        },
        onError: (Object e) {
          if (!result.isCompleted) result.completeError(e);
        },
      ),
    );
    return ConnectionTask.fromSocket(result.future, () {
      if (!result.isCompleted) {
        result.completeError(const SocketException('Connection cancelled'));
        stop();
      }
    });
  }

  /// Probe the same TLS context, proxy and routing policy as the API. Never
  /// include addresses, request parameters or response bodies in the report.
  Future<String> probe(Uri uri, InternetAddressType type) async {
    final label = type == InternetAddressType.IPv4 ? 'IPv4' : 'IPv6';
    final elapsed = Stopwatch()..start();
    final timings = <String>[];
    var phase = 'DNS';
    var start = 0;
    void advance(String next) {
      final now = elapsed.elapsedMilliseconds;
      if (phase == next) return;
      timings.add('$phase ${now - start}ms');
      phase = next;
      start = now;
    }

    final client = createClient(stage: advance, family: type)
      ..connectionTimeout = const Duration(seconds: 20);
    String report(String status) {
      if (phase != '完成') advance('结束');
      return '$label   $status\n${timings.join('   ')}';
    }

    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 21));
      request.followRedirects = false;
      advance('HTTP');
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      advance('完成');
      return report('HTTP ${response.statusCode}');
    } on HandshakeException {
      return report('TLS 证书或握手失败');
    } on TimeoutException {
      return report('$phase 超时');
    } on SocketException catch (e) {
      return report(
        e.message.contains('timed out') ? '$phase 超时' : '$phase 失败',
      );
    } catch (_) {
      return report('$phase 失败');
    } finally {
      client.close(force: true);
    }
  }

  Future<String> diagnose(Uri uri) async {
    final rows = await Future.wait([
      probe(uri, InternetAddressType.IPv4),
      if (!ipv4Only) probe(uri, InternetAddressType.IPv6),
    ]);
    return [
      proxy == null ? '直连 · ${uri.host}' : '已启用代理 · 测试到代理的连接及 HTTPS 隧道',
      ...rows,
      if (ipv4Only) 'Flutter 遵循「仅使用 IPv4」，未测试 IPv6',
    ].join('\n\n');
  }
}

import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/tv_community_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stalled IPv6 DNS never blocks working IPv4', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(listener.close);
    final pending = Completer<List<InternetAddress>>();
    final attempts = <InternetAddressType>[];
    listener.listen((peer) => peer.destroy());
    final task = TvCommunityTransport(ipv4Only: false).open(
      'localhost',
      listener.port,
      secure: false,
      lookup: (_, type) {
        attempts.add(type);
        if (type == InternetAddressType.IPv6) return pending.future;
        return Future.value([InternetAddress.loopbackIPv4]);
      },
    );
    final socket = await task.socket.timeout(const Duration(seconds: 2));
    socket.destroy();
    expect(attempts, [InternetAddressType.IPv4, InternetAddressType.IPv6]);
    pending.complete([]);
  });

  test(
    'second IPv4 address recovers a refused route with IPv6 disabled',
    () async {
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(listener.close);
      listener.listen((peer) => peer.destroy());
      final task = TvCommunityTransport(ipv4Only: true).open(
        'localhost',
        listener.port,
        secure: false,
        lookup: (_, type) {
          expect(type, InternetAddressType.IPv4);
          return Future.value([
            InternetAddress('127.0.0.2'),
            InternetAddress.loopbackIPv4,
          ]);
        },
      );
      final socket = await task.socket.timeout(const Duration(seconds: 3));
      expect(socket.remoteAddress.address, '127.0.0.1');
      socket.destroy();
    },
  );

  test('cancelled DNS cannot create late connections', () async {
    final pending = Completer<List<InternetAddress>>();
    final stages = <String>[];
    final task = TvCommunityTransport(ipv4Only: true).open(
      'localhost',
      443,
      secure: true,
      stage: stages.add,
      lookup: (_, _) => pending.future,
    );
    final result = expectLater(task.socket, throwsA(isA<SocketException>()));
    task.cancel();
    pending.complete([InternetAddress.loopbackIPv4]);
    await result;
    expect(stages, ['DNS']);
  });

  test('proxy tunnel uses configured endpoint and never leaks query', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final received = <String>[];
    server.listen((request) async {
      received.add(request.method);
      request.response.statusCode = 403;
      await request.response.close();
    });
    final transport = TvCommunityTransport(
      ipv4Only: true,
      proxy: (host: '127.0.0.1', port: server.port),
    );
    final report = await transport.diagnose(
      Uri.parse('https://example.invalid/api/status/uptime'),
    );
    expect(received, ['CONNECT']);
    expect(report, contains('代理'));
    expect(report, isNot(contains('127.0.0.1')));
    expect(report, contains('未测试 IPv6'));
  });

  test(
    'connection stage observers stay separate during concurrent requests',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) => r.response.close());
      final client = TvCommunityTransport(ipv4Only: true).createClient();
      addTearDown(() => client.close(force: true));
      final uri = Uri.parse('http://127.0.0.1:${server.port}/');
      final labels = [<String>[], <String>[]];
      await Future.wait([
        for (final label in labels)
          TvCommunityTransport.observe(() async {
            final response = await (await client.getUrl(uri)).close();
            await response.drain<void>();
          }, label.add),
      ]);
      for (final label in labels) {
        expect(label, ['DNS', 'TCP']);
      }
    },
  );
}

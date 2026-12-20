import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models_new/live/live_trace/data.dart';
import 'package:PiliPlus/pages/live_room/live_trace_session.dart';
import 'package:PiliPlus/tcp/live.dart';
import 'package:PiliPlus/pages/tv/playback_logic.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _frame(List<int> bytes, {int op = 5, int proto = 0}) {
  final header = PackageHeader(protocolVer: proto, operationCode: op, seq: 1);
  return Uint8List.fromList([...header.toBytes(bytes.length), ...bytes]);
}

Uint8List _event(int id) =>
    _frame(utf8.encode(jsonEncode({'cmd': 'test', 'id': id})));

LiveTraceReq _request() => LiveTraceReq(
  parentAreaId: 1,
  areaId: 3,
  roomId: 11,
  liveBuvid: 'test',
  ruid: 17,
  liveUuid: 'test-session',
);
LiveTraceResp _response(int seconds) => LiveTraceResp(
  interval: seconds,
  timestamp: 0,
  secretKey: '',
  secretRule: const [],
);

void main() {
  test('recover a running room once, never on initial failure, pause or background', () {
    int now = 0;
    final room = TvLiveRecovery(clock: () => now)
      ..requested = true
      ..progress(Duration.zero);
    expect(room.take(visible: true), isFalse);
    room.progress(const Duration(seconds: 1));
    expect(room.hasPlayed, isTrue);
    expect(room.take(visible: false), isFalse);
    room.requested = false;
    expect(room.take(visible: true), isFalse);
    room.requested = true;
    expect(room.take(visible: true), isTrue);
    expect(room.take(visible: true), isFalse);
    room.requested = true;
    now = 29999;
    expect(room.take(visible: true), isFalse);
    now++;
    expect(room.take(visible: true), isTrue);
  });
  test('truncated, zero-sized or overlapping live headers never advance', () {
    for (var i = 0; i < 16; i++) {
      expect(PackageHeaderRes.fromBytesData(Uint8List(i)), isNull);
    }
    final frame = _event(2);
    final header = ByteData.sublistView(frame);
    for (final (size, offset) in [
      (0, 0),
      (12, 16),
      (16, 12),
      (17, 22),
      (frame.length + 1, 16),
    ]) {
      header
        ..setUint32(0, size)
        ..setUint16(4, offset);
      expect(PackageHeaderRes.fromBytesData(frame), isNull);
    }
  });
  test('large chat batches and invalid JSON do not drop later frames', () {
    final ids = <int>[];
    final session = LiveMessageStream(
      roomId: 7,
      uid: 0,
      resolve: () async => null,
      onMessage: (event) => ids.add(event['id']),
    );
    final items = BytesBuilder(copy: false);
    for (var i = 0; i < 2400; i++) {
      items.add(_event(i));
      if (i == 900) items.add(_frame(utf8.encode('{...')));
    }
    session.onData(
      Uint8List.fromList([
        ..._frame(zlib.encode(items.takeBytes()), proto: 2),
        ..._frame([0, 0, 0, 1], op: 3),
        ..._frame([0, 1, 2], proto: 2),
        ..._event(2400),
        0,
        1,
      ]),
    );
    expect(ids, List.generate(2401, (i) => i));
    session
      ..close()
      ..onData(_event(2401));
    expect(ids.last, 2400);
  });
  test(
    'one subscription per room, fallback server and explicit close',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final receive = Completer<int>();
      final disconnected = Completer<void>();
      final calls = <String>[];
      final uri = Uri.parse('ws://127.0.0.1:${server.port}');
      server.listen((req) async {
        calls.add(req.uri.path);
        if (req.uri.path == '/bad') {
          req.response.statusCode = 503;
          await req.response.close();
          return;
        }
        final socket = await WebSocketTransformer.upgrade(req);
        try {
          await for (final data in socket) {
            final header = PackageHeaderRes.fromBytesData(data);
            if (header?.operationCode == 7) {
              socket
                ..add(_frame(utf8.encode('{"code":0}'), op: 8, proto: 1))
                ..add(_event(29));
            }
          }
        } finally {
          if (!disconnected.isCompleted) disconnected.complete();
        }
      });
      final session = LiveMessageStream(
        roomId: 12,
        uid: 0,
        resolve: () async => (
          token: 'test',
          servers: [uri.resolve('/bad'), uri.resolve('/live')],
        ),
        onMessage: (obj) => receive.complete(obj['id']),
      );
      try {
        await Future.wait([session.init(), session.init()]);
        expect(await receive.future.timeout(const Duration(seconds: 6)), 29);
        expect(calls, ['/bad', '/live']);
        session
          ..close()
          ..close();
        await disconnected.future.timeout(const Duration(seconds: 4));
      } finally {
        session.close();
        await server.close(force: true);
      }
    },
  );

  testWidgets('stopping while a token is pending suppresses retry and events', (
    tester,
  ) async {
    final pending = Completer<LiveEndpoint?>();
    var calls = 0;
    final session = LiveMessageStream(
      roomId: 7,
      uid: 0,
      resolve: () {
        calls++;
        return pending.future;
      },
      onMessage: (_) => fail('Room closed'),
    );
    final start = session.init();
    await session.init();
    session.close();
    pending.complete(null);
    await start;
    await tester.pump(const Duration(minutes: 3));
    expect(calls, 1);
  });
  testWidgets('failed room retries back off and are cancelled when covered', (
    tester,
  ) async {
    var calls = 0;
    final session = LiveMessageStream(
      roomId: 7,
      uid: 0,
      resolve: () async {
        calls++;
        if (calls == 2) throw const SocketException('offline');
        return null;
      },
      onMessage: (_) {},
    );
    await session.init();
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 2);
    await tester.pump(const Duration(seconds: 3));
    expect(calls, 2);
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 3);
    session.close();
    await tester.pump(const Duration(minutes: 1));
    expect(calls, 3);
  });
  testWidgets('closed heartbeat never sends after delayed cookie lookup', (
    tester,
  ) async {
    final pending = Completer<LiveTraceReq?>();
    final session = LiveTraceSession();
    var sends = 0;
    final first = session.start(
      allowed: () => true,
      prepare: () => pending.future,
      send: (req, previous) async {
        sends++;
        return _response(5);
      },
    );
    session.stop();
    pending.complete(_request());
    await first;
    await tester.pump(const Duration(seconds: 20));
    expect(sends, 0);
  });
  testWidgets(
    'old and slow responses can neither overlap nor restart a newer trace',
    (tester) async {
      final session = LiveTraceSession();
      final first = Completer<LiveTraceResp?>();
      final second = Completer<LiveTraceResp?>();
      var sends = 0;
      var allowed = true;
      Future<void> start() => session.start(
        allowed: () => allowed,
        prepare: () async => _request(),
        send: (req, previous) async {
          sends++;
          if (sends == 1) return first.future;
          if (sends == 3) return second.future;
          return _response(10);
        },
      );
      final sending = start();
      await tester.pump();
      session.stop();
      await start();
      await start();
      first.complete(_response(1));
      await sending;
      await tester.pump(const Duration(seconds: 9));
      expect(sends, 2);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(minutes: 10));
      expect(sends, 3);
      second.complete(_response(0));
      await tester.pump();
      await tester.pump(const Duration(seconds: 59));
      expect(sends, 3);
      allowed = false;
      await tester.pump(const Duration(minutes: 5));
      expect(sends, 3);
      session.stop();
    },
  );
}

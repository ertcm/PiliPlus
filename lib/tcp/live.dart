import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class PackageHeader {
  final int protocolVer;
  final int operationCode;
  final int seq;

  @override
  String toString() {
    return 'PackageHeader{protocolVer: $protocolVer, operationCode: $operationCode, seq: $seq}';
  }

  const PackageHeader({
    required this.protocolVer,
    required this.operationCode,
    required this.seq,
  });

  Uint8List toBytes(int contentSize) {
    final bytes = ByteData(0x10)
      ..setInt32(0, 0x10 + contentSize, Endian.big)
      ..setInt16(4, 0x10, Endian.big)
      ..setInt16(6, protocolVer, Endian.big)
      ..setInt32(8, operationCode, Endian.big)
      ..setInt32(12, seq, Endian.big);
    return bytes.buffer.asUint8List();
  }
}

class PackageHeaderRes extends PackageHeader {
  PackageHeaderRes({
    required this.totalSize,
    required this.headerSize,
    required super.protocolVer,
    required super.operationCode,
    required super.seq,
  });
  final int totalSize;
  final int headerSize;

  static PackageHeaderRes? fromBytesData(Uint8List data) {
    if (data.length < 16) return null;
    final byteData = ByteData.sublistView(data);

    final totalSize = byteData.getUint32(0, Endian.big);
    final headerSize = byteData.getUint16(4, Endian.big);
    if (headerSize < 16 || totalSize < headerSize || totalSize > data.length) {
      return null;
    }
    final protocolVer = byteData.getUint16(6, Endian.big);
    final operationCode = byteData.getUint32(8, Endian.big);
    final seq = byteData.getUint32(12, Endian.big);

    return PackageHeaderRes(
      totalSize: totalSize,
      headerSize: headerSize,
      protocolVer: protocolVer,
      operationCode: operationCode,
      seq: seq,
    );
  }

  @override
  String toString() {
    return 'PackageHeaderRes{totalSize: $totalSize, headerSize: $headerSize, protocolVer: $protocolVer, operationCode: $operationCode, seq: $seq}';
  }
}

abstract class Message {
  String toJsonStr();
}

class AuthMessage implements Message {
  int roomid;
  int uid;
  int protover;
  String platform;
  int type;
  String key;

  AuthMessage({
    required this.roomid,
    required this.uid,
    required this.protover,
    required this.platform,
    required this.type,
    required this.key,
  });

  @override
  String toJsonStr() {
    final message = {
      'roomid': roomid,
      'uid': uid,
      'protover': protover,
      'platform': platform,
      'type': type,
      'key': key,
    };
    return jsonEncode(message);
  }
}

abstract class AbstractPackage<T> {
  PackageHeader header;
  T body;
  Uint8List marshal();
  AbstractPackage({required this.header, required this.body});
}

//认证包
class AuthPackage extends AbstractPackage<Message> {
  AuthPackage({required super.header, required super.body});

  @override
  Uint8List marshal() {
    final json = utf8.encode(body.toJsonStr());
    final buffer = BytesBuilder()
      ..add(header.toBytes(json.length))
      ..add(json);
    return buffer.toBytes();
  }
}

//心跳包
class HeartbeatPackage extends AbstractPackage<dynamic> {
  HeartbeatPackage({required super.header, super.body});

  @override
  Uint8List marshal() {
    return header.toBytes(0);
  }
}

typedef LiveEndpoint = ({String token, List<Uri> servers});

/// One playback session owns one connection, including retries. Closing it
/// invalidates pending token requests and handshakes as well as the socket.
class LiveMessageStream {
  LiveMessageStream({
    required this.resolve,
    required this.roomId,
    required this.uid,
    required this.onMessage,
  });

  final Future<LiveEndpoint?> Function() resolve;
  final int roomId, uid;
  final void Function(Map<String, dynamic>) onMessage;
  static final _zlib = ZLibDecoder();
  bool _started = false;
  bool _closed = false;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeat;
  Timer? _deadline;
  Timer? _retry;
  int _failures = 0;

  Future<void> init() async {
    if (_started || _closed) return;
    _started = true;
    await _connect();
  }

  Future<void> _connect() async {
    if (_closed) return;
    try {
      final endpoint = await resolve();
      if (_closed) return;
      if (endpoint != null && endpoint.token.isNotEmpty) {
        for (final server in endpoint.servers.toSet()) {
          if (_closed) return;
          try {
            final channel = _channel = WebSocketChannel.connect(server);
            // Listen before waiting for ready. A failed handshake can report
            // an error through both futures and the stream.
            var ready = false;
            void lost() {
              if (ready && identical(_channel, channel)) _reconnect();
            }

            _subscription = channel.stream.listen(
              (dynamic data) {
                if (identical(_channel, channel) && data is Uint8List) {
                  onData(data);
                }
              },
              onDone: lost,
              onError: (Object _) => lost(),
            );
            await channel.ready.timeout(const Duration(seconds: 8));
            if (_closed || !identical(_channel, channel)) return;
            ready = true;
            channel.sink.add(
              AuthPackage(
                header: const PackageHeader(
                  protocolVer: 1,
                  operationCode: 7,
                  seq: 1,
                ),
                body: AuthMessage(
                  roomid: roomId,
                  uid: uid,
                  protover: 3,
                  platform: 'web',
                  type: 2,
                  key: endpoint.token,
                ),
              ).marshal(),
            );
            _expectResponse(const Duration(seconds: 12));
            return;
          } catch (_) {
            _disconnect();
          }
        }
      }
    } catch (_) {
      // A missing token or temporary outage should not interrupt the video.
    }
    _reconnect();
  }

  void _expectResponse(Duration delay) {
    _deadline?.cancel();
    _deadline = Timer(delay, _reconnect);
  }

  void _reconnect() {
    if (_closed || _retry != null) return;
    _disconnect();
    final seconds = 2 << _failures;
    if (_failures < 4) _failures++;
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      _connect();
    });
  }

  void _authenticated() {
    _failures = 0;
    _expectResponse(const Duration(seconds: 75));
    int seq = 1;
    _heartbeat ??= Timer.periodic(const Duration(seconds: 30), (_) {
      try {
        _channel?.sink.add(
          HeartbeatPackage(
            header: PackageHeader(protocolVer: 1, operationCode: 2, seq: seq++),
          ).marshal(),
        );
      } catch (_) {
        _reconnect();
      }
    });
  }

  // The gateway may bundle multiple events in one compressed or plain frame.
  // Validate each extent before advancing and keep processing after bad JSON.
  void onData(Uint8List data, {bool compressed = false}) {
    int offset = 0;
    while (!_closed && offset < data.length) {
      final header = PackageHeaderRes.fromBytesData(
        Uint8List.sublistView(data, offset),
      );
      if (header == null) return;
      final body = Uint8List.sublistView(
        data,
        offset + header.headerSize,
        offset + header.totalSize,
      );
      offset += header.totalSize;
      try {
        switch (header.operationCode) {
          case 3:
            if (_heartbeat != null) {
              _expectResponse(const Duration(seconds: 75));
            }
          case 8:
            final auth = jsonDecode(utf8.decode(body));
            if (auth is! Map || auth['code'] != 0) {
              _reconnect();
              return;
            }
            _authenticated();
          case 5:
            if (header.protocolVer == 0 || header.protocolVer == 1) {
              final json = jsonDecode(utf8.decode(body));
              if (json is Map<String, dynamic>) onMessage(json);
            } else if (!compressed &&
                (header.protocolVer == 2 || header.protocolVer == 3)) {
              final decoded = header.protocolVer == 2
                  ? _zlib.convert(body)
                  : Request.brotli.convert(body);
              onData(
                decoded is Uint8List ? decoded : Uint8List.fromList(decoded),
                compressed: true,
              );
            }
        }
      } catch (_) {
        // Unknown/partial events occur independently of other messages.
      }
    }
  }

  void _disconnect() {
    _deadline?.cancel();
    _heartbeat?.cancel();
    _heartbeat = null;
    final old = _channel;
    _channel = null;
    _subscription?.cancel().ignore();
    _subscription = null;
    old?.sink.close().ignore();
  }

  void close() {
    _closed = true;
    _retry?.cancel();
    _disconnect();
  }
}

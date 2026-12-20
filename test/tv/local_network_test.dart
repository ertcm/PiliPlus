import 'package:PiliPlus/pages/tv/local_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only local destinations opt into LAN access when saving a server', () {
    for (final host in [
      '10.10.0.1',
      '172.16.0.2',
      '172.31.255.255',
      '192.168.0.1',
      '169.254.1.3',
      'router',
      'tv.local.',
      'cache.LAN',
      'proxy.home.arpa',
      'fc03::21',
      'fd7f::1',
      'fe80::2',
      '::ffff:192.168.1.9',
    ]) {
      expect(tvIsLanEndpoint(host), isTrue, reason: host);
    }
    for (final host in [
      '',
      '127.0.0.1',
      '127.0.0.2',
      '::1',
      'localhost',
      'demo.localhost.',
      '172.15.255.255',
      '172.32.0.0',
      '192.169.0.1',
      'bsb.prts.cc',
      'api.bilibili.com',
      'service.local.example',
      '2001:db8::5',
      '::ffff:8.8.8.8',
    ]) {
      expect(tvIsLanEndpoint(host), isFalse, reason: host);
    }
  });
}

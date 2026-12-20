import 'package:PiliPlus/utils/connectivity_utils.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Ethernet TVs use the Wi-Fi playback profile, including over a VPN', () {
    const home = ConnectivityUtils.usesWifiProfile;
    expect(home([ConnectivityResult.ethernet]), isTrue);
    expect(home([ConnectivityResult.vpn, ConnectivityResult.ethernet]), isTrue);
    expect(home([ConnectivityResult.mobile, ConnectivityResult.wifi]), isTrue);
    expect(home([ConnectivityResult.mobile]), isFalse);
    expect(home([ConnectivityResult.none]), isFalse);
  });
}

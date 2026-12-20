import 'dart:io' show Platform;

import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:nm/nm.dart';

abstract final class ConnectivityUtils {
  /// Ethernet is common on Android TVs. Use the same quality and codec
  /// preferences as Wi-Fi, including when a VPN is reported alongside it.
  static bool usesWifiProfile(Iterable<ConnectivityResult> links) =>
      links.contains(ConnectivityResult.wifi) ||
      links.contains(ConnectivityResult.ethernet);

  static Future<bool> get isWiFi async {
    try {
      if (Platform.isLinux) {
        final client = NetworkManagerClient();
        try {
          await client.connect();
          return switch (client.metered) {
            NetworkManagerMetered.yes ||
            NetworkManagerMetered.guessYes => false,
            _ => true,
          };
        } finally {
          await client.close();
        }
      }
      return PlatformUtils.isMobile &&
          usesWifiProfile(await Connectivity().checkConnectivity());
    } catch (_) {
      return true;
    }
  }
}

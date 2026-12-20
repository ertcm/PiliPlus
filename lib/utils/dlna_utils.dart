import 'package:dlna_dart/dlna.dart';

/// dlna_dart handles legacy Lebo paths directly. Older entries can still
/// contain the dot prefix formerly needed to make Uri.resolve accept them.
void normalizeLegacyDlnaControlUrls(DLNADevice device) {
  for (final service in device.info.serviceList) {
    final path = service['controlURL'];
    if (path is String && path.startsWith('./_urn:schemas-upnp-org:service:')) {
      service['controlURL'] = path.substring(2);
    }
  }
}

import 'package:flutter/foundation.dart';
import 'package:PiliPlus/utils/parse_int.dart';

class Cover {
  String? url;
  late double ratio;

  Cover({required this.ratio});

  Cover.fromJson(Map<String, dynamic> json) {
    final path = json['url'] ?? json['src'];
    url = path is String ? path : null;
    final height = safeToInt(json['height']) ?? 0;
    final width = safeToInt(json['width']) ?? 0;
    if (height > 0 && width > 0) {
      ratio = clampDouble(height / width, 0.68, 2.7);
    } else {
      ratio = 1;
    }
  }
}

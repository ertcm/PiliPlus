import 'package:PiliPlus/models/common/enum_with_label.dart';

enum SuperResolutionType with EnumWithLabel {
  disable('禁用'),
  efficiency('效率'),
  quality('画质'),
  ;

  @override
  final String label;
  const SuperResolutionType(this.label);

  static bool isAnime(int? pgcType) => pgcType == 1 || pgcType == 4;

  /// mpv is reused between routes. A manually selected mode follows the
  /// current video across parts and quality changes, never a live stream.
  static SuperResolutionType forSource({
    required bool hardware,
    required bool live,
    required int? pgcType,
    required SuperResolutionType saved,
    SuperResolutionType? manual,
  }) {
    if (live || !hardware) return .disable;
    return manual ?? (isAnime(pgcType) ? saved : SuperResolutionType.disable);
  }
}

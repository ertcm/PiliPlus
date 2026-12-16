/// Access decisions use metadata, never the title of a work.
({bool paid, bool preview}) tvPgcAccess(Map json) {
  final labels = <String>[];
  void collect(Object? value) {
    if (value is String) {
      labels.add(value);
    } else if (value is List) {
      for (final v in value) {
        collect(v);
      }
    } else if (value is Map) {
      for (final k in ['text', 'badge', 'name', 'label']) {
        collect(value[k]);
      }
    }
  }

  for (final key in [
    'badge',
    'badge_info',
    'badge_infos',
    'badges',
    'badge_ep',
    'ep_badge',
    'index_show',
    'index_show_desc',
    'button_text',
  ]) {
    collect(json[key]);
  }
  final label = labels.join(' ');
  bool active(Object? v) => v == 1 || v == true || v == '1';
  final rights = json['rights'];
  final free = RegExp('限免|限时免费|免费播').hasMatch(label);
  final preview =
      active(json['is_preview']) ||
      active(json['is_trailer']) ||
      RegExp('预告|即将上线|即将开播|即将上映|敬请期待|未开播|未上映').hasMatch(label);
  final pay =
      active(json['is_pay']) ||
      active(json['is_paid']) ||
      rights is Map && active(rights['pay']) ||
      RegExp('付费|单片购买|单点购买|点播券|购买观看|租赁').hasMatch(label);
  return (paid: pay && !free, preview: preview);
}

bool tvShowPgc(
  ({bool paid, bool preview}) value,
  bool showPaid,
  bool showPreview,
) => (!value.paid || showPaid) && (!value.preview || showPreview);

String tvDanmakuText(String text, int attr, bool enabled) =>
    enabled && (attr & 4) != 0 ? '👍 $text' : text;

int tvRelativeStep(int duration, int elapsedMs, int seconds) {
  if (duration <= 0 || elapsedMs <= 0 || seconds <= 0) return 0;
  return (duration * elapsedMs / (1000 * seconds)).round().clamp(0, duration);
}

/// A quarter-second tick keeps the acceleration independent of the remote's
/// key-repeat rate. Sum full stages so a delayed event never discards time.
({int distance, int factor}) tvAcceleratedSeek(
  int duration,
  int elapsedMs,
  int step,
) {
  if (duration <= 0 || elapsedMs < 0 || step <= 0) {
    return (distance: 0, factor: 1);
  }
  var remaining = elapsedMs ~/ 250 + 1;
  var distance = 0;
  var factor = 1;
  // Reach the final speed later for long recordings without skipping short clips.
  final cap = (duration ~/ (step * 32)).clamp(2, 512);
  while (remaining > 0) {
    final atCap = factor * 2 > cap;
    final ticks = atCap ? remaining : remaining.clamp(1, 4);
    distance += ticks * step * factor;
    remaining -= ticks;
    if (remaining > 0) factor *= 2;
  }
  return (distance: distance.clamp(0, duration), factor: factor);
}

int? safeToInt(dynamic value) => switch (value) {
  int _ => value,
  String _ => int.tryParse(value),
  num _ when value.isFinite => value.toInt(),
  _ => null,
};

double? parseDimension(dynamic value) {
  if (value is num && value.isFinite && value > 0) {
    return value.toDouble();
  }
  return null;
}

/// Split before validating. Removing arbitrary non-digits can join unrelated IDs.
({Set<int> ids, int invalid}) parseBlockedUids(String input) {
  final ids = <int>{};
  var invalid = 0;
  for (final token in input.split(RegExp(r'[\s,，;；、]+'))) {
    if (token.isEmpty) continue;
    final mid = RegExp(r'^[0-9]{1,19}$').hasMatch(token)
        ? int.tryParse(token)
        : null;
    if (mid == null || mid <= 0) {
      invalid++;
    } else {
      ids.add(mid);
    }
  }
  return (ids: ids, invalid: invalid);
}

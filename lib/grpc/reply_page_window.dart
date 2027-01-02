final class ReplyPageWindow {
  ReplyPageWindow(String? offset) {
    if (offset != null && offset.isNotEmpty) _seen.add(offset);
  }
  final Set<String> _seen = {};
  int _left = 2;
  bool canAdvance(String next, {required bool end}) {
    if (end || next.isEmpty || _left == 0 || !_seen.add(next)) return false;
    _left--;
    return true;
  }
}

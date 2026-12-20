import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/models/user/danmaku_block.dart';

class RuleFilter {
  static final _regExp = RegExp(r'^/(.*)/$');

  List<String> dmFilterString = [];
  List<RegExp> dmRegExp = [];
  Set<String> dmUid = {};

  int count = 0;

  RuleFilter(this.dmFilterString, this.dmRegExp, this.dmUid, [int? count]) {
    this.count =
        count ?? dmFilterString.length + dmRegExp.length + dmUid.length;
  }

  static String cacheKey(int owner) => 'tv.dmShield.$owner';

  static RegExp? parsePattern(String raw, {bool wrapped = true}) {
    final source = wrapped ? _regExp.matchAsPrefix(raw)?.group(1) ?? raw : raw;
    if (source.isEmpty) return null;
    try {
      return RegExp(source, caseSensitive: false);
    } on FormatException {
      return null;
    }
  }

  RuleFilter.fromRuleTypeEntries(List<List<SimpleRule>> rules) {
    dmFilterString = rules[0]
        .map((e) => e.filter)
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    dmRegExp = rules[1]
        .map((e) => parsePattern(e.filter))
        .whereType<RegExp>()
        .toList();
    dmUid = rules[2].map((e) => e.filter).where((s) => s.isNotEmpty).toSet();
    count = dmFilterString.length + dmRegExp.length + dmUid.length;
  }

  RuleFilter.empty();

  bool remove(DanmakuElem elem) {
    return dmUid.contains(elem.midHash) ||
        dmFilterString.any((i) => elem.content.contains(i)) ||
        dmRegExp.any((i) => i.hasMatch(elem.content));
  }
}

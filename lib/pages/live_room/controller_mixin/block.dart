part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveBlockMixin on _LiveMedalMixin {
  late final List<String> _keywordList = [];
  late final Set<int> _shieldUids = {};

  bool _readingRules = false;
  bool _gotRules = false;

  Future<void> _fetchBlockRules() async {
    if (_readingRules || _gotRules || !_sameUser) return;
    _readingRules = true;
    try {
      final res = await LiveHttp.getLiveInfoByUser(roomId);
      if (!_sameUser || _gotRules) return;
      if (res case Success(:final response)) {
        _gotRules = true;
        final medal = response.medal;
        if (medal != null) {
          _handleMedalInfo(medal, isInit: true);
        }

        final shieldInfo = response.shieldInfo;
        if (shieldInfo == null) return;
        if (shieldInfo.keywordList case final keywordList?) {
          _keywordList.assignAll(keywordList.where((v) => v.isNotEmpty));
        }
        if (shieldInfo.shieldUserList case final shieldUserList?) {
          _shieldUids.assignAll(shieldUserList.map((e) => e.uid));
        }
      }
    } catch (_) {
      // Optional account preferences must not block the live video.
    } finally {
      _readingRules = false;
    }
  }

  void updateBlockRules(List<String> keywords, Iterable<int> uids) {
    _gotRules = true;
    _keywordList.assignAll(keywords.where((v) => v.isNotEmpty));
    _shieldUids.assignAll(uids);
  }

  bool isBlocked(String text, Object uid) {
    return _keywordList.any(text.contains) || _shieldUids.contains(uid);
  }
}

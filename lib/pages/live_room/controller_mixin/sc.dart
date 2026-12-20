part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveSCMixin on GetxController, _LiveDataMixin {
  late final fsSC = Rxn<SuperChatItem>();
  late final enableFSSC = Pref.enableFullScreenSC;
  late final fsSCScale = Pref.fullScreenSCScale;
  late final fsSCOpacity = Pref.fullScreenSCOpacity;

  final superChatType = Pref.superChatType;
  late final showSuperChat = superChatType != SuperChatType.disable;
  late final RxList<SuperChatItem> superChatMsg = <SuperChatItem>[].obs;

  late final RxInt pageIndex = 0.obs;
  PageController? pageController;

  @override
  void onInit() {
    if (showSuperChat) pageController = PageController();
    super.onInit();
  }

  final _removedChatIds = <int>{};

  void removeSuperChats(Iterable<int> ids) {
    _removedChatIds.addAll(ids);
    while (_removedChatIds.length > _kMaxChatCount) {
      _removedChatIds.remove(_removedChatIds.first);
    }
    superChatMsg.removeWhere((item) => _removedChatIds.contains(item.id));
    if (_removedChatIds.contains(fsSC.rawValue?.id)) fsSC.value = null;
  }

  bool addSuperChat(SuperChatItem item) {
    if (item.deleted ||
        _removedChatIds.contains(item.id) ||
        superChatMsg.any((e) => e.id == item.id)) {
      return false;
    }
    superChatMsg.insert(0, item);
    if (PlatformUtils.isTV && superChatMsg.length > _kMaxChatCount) {
      superChatMsg.removeLast();
    }
    return true;
  }

  void mergeSuperChats(Iterable<SuperChatItem> items) {
    final seen = {..._removedChatIds, for (final item in superChatMsg) item.id};
    superChatMsg.addAll(
      items.where((item) => !item.deleted && seen.add(item.id)),
    );
    if (PlatformUtils.isTV && superChatMsg.length > _kMaxChatCount) {
      superChatMsg.removeRange(_kMaxChatCount, superChatMsg.length);
    }
  }

  Future<void> getSuperChatMsg(bool Function() current) async {
    try {
      final res = await LiveHttp.superChatMsg(roomId);
      if (!current()) return;
      if (res.dataOrNull?.list case final list? when list.isNotEmpty) {
        mergeSuperChats(list);
      }
    } catch (_) {
      // This panel has an explicit reload action.
    }
  }

  void clearSC() {
    superChatMsg.removeWhere((e) => e.expired);
  }

  @override
  void onClose() {
    pageController?.dispose();
    pageController = null;
    if (showSuperChat) {
      superChatMsg.clear();
      if (enableFSSC) fsSC.value = null;
    }
    super.onClose();
  }
}

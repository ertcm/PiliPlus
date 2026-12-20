part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveDMMixin
    on GetxController, _LiveDataMixin, _LiveSCMixin, _LiveBlockMixin {
  List<RichTextItem>? savedDanmaku;

  int builtLength = 0;
  final messages = <dynamic>[].obs;
  bool get shouldRefresh => builtLength != messages.length;

  bool autoScroll = true;
  late final disableAutoScroll = false.obs;
  late final ScrollController scrollController;

  @override
  void onInit() {
    scrollController = ScrollController()..addListener(_scrollListener);
    super.onInit();
  }

  Future<void> prefetchDM(bool Function() current) async {
    try {
      final res = await LiveHttp.liveRoomDmPrefetch(roomId: roomId);
      if (!current()) return;
      if (res case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          messages.addAll(
            response.where((item) => !isBlocked(item.text, item.extra.mid)),
          );
          scrollToBottom();
        }
      }
    } catch (_) {
      // Old chat history is optional.
    }
  }

  void refreshMsgIfNeeded() {
    if (shouldRefresh) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isClosed) messages.refresh();
      });
    }
  }

  void scrollToBottom() {
    EasyThrottle.throttle(
      'liveDm$roomId',
      const Duration(milliseconds: 500),
      () => WidgetsBinding.instance.addPostFrameCallback(_scrollToBottom),
    );
  }

  void _scrollToBottom([_]) {
    if (!isClosed && scrollController.hasClients) {
      scrollController.animateTo(
        scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 500),
        curve: Curves.linearToEaseOut,
      );
    }
  }

  void handleJumpToBottom() {
    disableAutoScroll.value = false;
    if (shouldRefresh) {
      messages.refresh();
      WidgetsBinding.instance.addPostFrameCallback(_jumpToBottom);
    } else {
      _jumpToBottom();
    }
  }

  void _jumpToBottom([_]) {
    if (!isClosed && scrollController.hasClients) {
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
    }
  }

  void _scrollListener() {
    final userScrollDirection = scrollController.position.userScrollDirection;
    if (userScrollDirection == .forward) {
      disableAutoScroll.value = true;
    } else if (userScrollDirection == .reverse) {
      final pos = scrollController.position;
      if (pos.maxScrollExtent - pos.pixels <= 100 && disableAutoScroll.value) {
        disableAutoScroll.value = false;
        refreshMsgIfNeeded();
      }
    }
  }

  @override
  void onClose() {
    messages.clear();
    savedDanmaku?.clear();
    savedDanmaku = null;
    scrollController
      ..removeListener(_scrollListener)
      ..dispose();
    super.onClose();
  }
}

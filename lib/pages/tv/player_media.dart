part of 'player.dart';

extension _RoomTools on TvPlayerState {
  Future<void> _superChats() async {
    final room = live;
    if (room == null || panelOpen || !mounted) return;
    if (!room.showSuperChat) {
      SmartDialog.showToast('请在「直播设置」中开启醒目留言，再重新进入直播间');
      return;
    }
    _hide();
    _panelWidth = tvChoicePanelWidth;
    try {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.black26,
        builder: (_) => Obx(
          () => TvChatRail(
            persist: room.superChatType == SuperChatType.persist,
            items: [
              for (final item in room.superChatMsg)
                if (!item.deleted &&
                    item.roomid == room.roomId &&
                    !room.isBlocked(item.message, item.uid))
                  (
                    id: item.id,
                    author: item.userInfo.uname,
                    price: item.price,
                    message: item.message,
                    start: item.startSime,
                    end: item.endTime,
                  ),
            ],
            reload: () async {
              final id = room.roomId;
              final result = await LiveHttp.superChatMsg(id);
              if (!mounted || room.isClosed || room.roomId != id) return;
              if (!result.isSuccess) throw StateError('留言加载失败');
              room.mergeSuperChats(result.data.list ?? const []);
            },
            read: (item) =>
                _read('${item.author}   ·   ¥${item.price}', item.message),
          ),
        ),
      );
    } finally {
      _panelWidth = null;
      if (mounted) _show();
    }
  }
}

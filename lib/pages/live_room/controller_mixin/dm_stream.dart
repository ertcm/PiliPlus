part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveDMStreamMixin
    on
        GetxController,
        _LiveDMTrimMixin,
        _LiveSCMixin,
        _LiveDMMixin,
        _LiveBlockMixin {
  LiveMessageStream? _msgStream;
  LiveMessageStream? get msgStream => _msgStream;

  late final RxString title = ''.obs;
  late final RxnString onlineCount = RxnString();
  late final RxnString watchedShow = RxnString();
  Widget get watchedWidget => Obx(() {
    if (watchedShow.value case final watchedShow?) {
      return Text(
        watchedShow,
        style: const TextStyle(
          fontSize: 12,
          color: Colors.white,
        ),
      );
    }
    return const SizedBox.shrink();
  });

  void startLiveMsgStream() {
    if (!_visibleRoom || _msgStream != null) return;
    final id = roomId;
    final session = _msgStream = LiveMessageStream(
      roomId: id,
      uid: Accounts.heartbeat.mid,
      resolve: () async {
        final info = (await LiveHttp.liveRoomGetDanmakuToken(roomId: id))
            .dataOrNull;
        if (info == null || !_visibleRoom || roomId != id) return null;
        return (
          token: info.token,
          servers: [
            for (final host in info.hostList)
              Uri(
                scheme: 'wss',
                host: host.host,
                port: host.wssPort,
                path: '/sub',
              ),
          ],
        );
      },
      onMessage: _danmakuListener,
    );
    // Only phone layouts have a scrolling conversation list. The TV only
    // needs messages that will be painted and the separate Super Chat panel.
    bool current() =>
        identical(_msgStream, session) && _visibleRoom && roomId == id;
    if (!PlatformUtils.isTV && messages.isEmpty) prefetchDM(current);
    if (showSuperChat && superChatMsg.isEmpty) getSuperChatMsg(current);
    session.init();
  }

  void addDm(dynamic msg, [DanmakuContentItem<DanmakuExtra>? item]) {
    if (PlatformUtils.isTV) return;
    _trimDm();

    if (plPlayerController.showDanmaku) {
      if (item != null && plPlayerController.enableShowLiveDanmaku.value) {
        danmakuController?.addDanmaku(item);
      }
      if (autoScroll && !disableAutoScroll.value) {
        messages.add(msg);
        scrollToBottom();
        return;
      }
    }

    messages.addOnly(msg);
  }

  @pragma('vm:notify-debugger-on-exception')
  void _danmakuListener(Map<String, dynamic> obj) {
    if (!_visibleRoom) return;
    try {
      switch (obj['cmd']) {
        case 'DANMU_MSG':
          if (PlatformUtils.isTV &&
              (_readingRules ||
                  !plPlayerController.showDanmaku ||
                  !plPlayerController.enableShowLiveDanmaku.value ||
                  plPlayerController.danmakuOpacity.value <= 0 ||
                  danmakuController == null)) {
            return;
          }
          final info = obj['info'];
          final first = info[0];
          final content = first[15];
          final user = content['user'];
          // final midHash = first[7];
          final uid = user['uid'] as int;
          final msg = info[1];
          if (isBlocked(msg, uid)) {
            return;
          }
          final Map<String, dynamic> extra = jsonDecode(content['extra']);
          final checkInfo = info[9];
          final liveExtra = LiveDanmaku(
            id: extra['id_str'],
            mid: uid,
            dmType: extra['dm_type'],
            ts: checkInfo['ts'],
            ct: checkInfo['ct'],
          );
          final overlay = DanmakuContentItem<DanmakuExtra>(
            msg,
            color: DanmakuOptions.blockColorful
                ? Colors.white
                : DmUtils.decimalToColor(extra['color']),
            type: DmUtils.getPosition(extra['mode']),
            selfSend: isMainLogin && uid == mid,
            extra: liveExtra,
          );
          if (PlatformUtils.isTV) {
            danmakuController?.addDanmaku(overlay);
            return;
          }
          final name = user['base']['name'];
          BaseEmote? uemote;
          if (first[13] case Map<String, dynamic> map) {
            uemote = BaseEmote.fromJson(map);
          }
          Owner? reply;
          final replyMid = extra['reply_mid'];
          if (replyMid != null && replyMid != 0) {
            reply = Owner(
              mid: replyMid,
              name: extra['reply_uname'],
            );
          }
          addDm(
            DanmakuMsg(
              name: name,
              text: msg,
              emots: (extra['emots'] as Map<String, dynamic>?)?.map(
                (k, v) => MapEntry(k, BaseEmote.fromJson(v)),
              ),
              uemote: uemote,
              extra: liveExtra,
              reply: reply,
              medalInfo: GlobalData().showMedal
                  ? UinfoMedal.lightMedal(user['medal'])
                  : null,
            ),
            overlay,
          );
          break;
        case 'SUPER_CHAT_MESSAGE' when showSuperChat:
          final item = SuperChatItem.fromJson(obj['data'], roomId);
          if (isBlocked(item.message, item.uid) || !addSuperChat(item)) return;
          addDm(item);
          if (!enableFSSC) return;
          if (Platform.isAndroid && AndroidHelper.isPipMode) return;
          if (plPlayerController.showDanmaku &&
              (isFullScreen || plPlayerController.isDesktopPip)) {
            fsSC.value = item.copyWith(
              endTime: math.min(
                item.endTime,
                DateTime.now().millisecondsSinceEpoch ~/ 1000 + 10,
              ),
            );
          }
          break;
        case 'SUPER_CHAT_MESSAGE_DELETE' when showSuperChat:
          if (obj['data']?['ids'] case final List ids) {
            removeSuperChats(
              ids.map((e) => int.tryParse(e.toString())).whereType<int>(),
            );
          }
          break;
        case 'WATCHED_CHANGE':
          watchedShow.value = obj['data']['text_large'];
          break;
        case 'ONLINE_RANK_COUNT':
          onlineCount.value = NumUtils.numFormat(obj['data']['count']);
          break;
        case 'ROOM_CHANGE':
          title.value = obj['data']['title'];
          break;
        case 'MESSAGEBOX_USER_MEDAL_CHANGE':
          if (_sameUser) {
            final json = obj['data']['uinfo_medal'];
            final updateRuid = json['ruid'];
            final medalRuid = medal.rawValue?.ruid;
            if (medalRuid == updateRuid ||
                (medalRuid == null && updateRuid == ruid)) {
              medal.value = .fromJson(json);
            }
          }
          break;
      }
    } catch (e, s) {
      if (kDebugMode) {
        Utils.reportError(e, s);
      }
    }
  }

  void stopLiveMsgStream() {
    _msgStream?.close();
    _msgStream = null;
  }
}

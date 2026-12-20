part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveDataMixin on GetxController {
  final isLoaded = false.obs;

  int? ruid;
  int get roomId;
  String get liveUrl => 'https://live.bilibili.com/$roomId';
  late final int mid;
  late final Object _accountSession;
  late final bool isMainLogin;
  late final Account heartbeat;
  bool get isHeartbeatLogin => heartbeat.isLogin;

  DanmakuController<DanmakuExtra>? danmakuController;
  PlPlayerController get plPlayerController;

  late final RxBool isVertical = false.obs;
  late final roomInfoH5 = Rxn<RoomInfoH5Data>();
  late List<LiveQuality> acceptQnList = [];
  late final Rxn<LiveQuality> currentQn = Rxn<LiveQuality>(
    PlatformUtils.isMobile || Platform.isLinux
        ? null
        : .fromCode(Pref.liveQuality),
  );

  bool tvCovered = false;
  bool tvInBackground = false;
  bool get _visibleRoom => !isClosed && !tvCovered && !tvInBackground;
  bool get _sameUser =>
      _visibleRoom &&
      isMainLogin &&
      _accountSession == Accounts.mainSession &&
      Accounts.main.mid == mid &&
      Accounts.main.isLogin;

  bool? isPlaying;
  String? videoUrl;
  late bool isFullScreen = false;

  @override
  void onInit() {
    final mainAccount = Accounts.main;
    heartbeat = Accounts.heartbeat;
    _accountSession = Accounts.mainSession;
    isMainLogin = mainAccount.isLogin;
    mid = mainAccount.mid;
    super.onInit();
  }

  @override
  void onClose() {
    danmakuController = null;
    super.onClose();
  }
}

part of 'package:PiliPlus/pages/live_room/controller.dart';

mixin _LiveTraceMixin on GetxController, _LiveDataMixin {
  final _trace = LiveTraceSession();
  bool _traceWanted = false;

  bool get _canTrace =>
      _visibleRoom &&
      _traceWanted &&
      heartbeat.isLogin &&
      identical(heartbeat, Accounts.heartbeat) &&
      !Pref.historyPause;

  void _startLiveTraceTimer() {
    _traceWanted = true;
    _startTraceIfReady();
  }

  void _startTraceIfReady() {
    if (!isLoaded.value || !_canTrace) return;
    final id = roomId, owner = ruid;
    final info = roomInfoH5.rawValue?.roomInfo;
    final parent = info?.parentAreaId, area = info?.areaId;
    if (owner == null || parent == null || area == null) return;
    _trace.start(
      allowed: () => _canTrace && roomId == id,
      prepare: () async {
        final cookies = await heartbeat.cookieJar.loadForRequest(
          Uri.parse(HttpString.baseUrl),
        );
        final buvid = cookies
            .firstWhereOrNull((c) => c.name == 'LIVE_BUVID')
            ?.value;
        if (buvid == null || buvid.isEmpty) return null;
        return LiveTraceReq(
          parentAreaId: parent,
          areaId: area,
          roomId: id,
          liveBuvid: buvid,
          ruid: owner,
        );
      },
      send: (req, previous) async {
        final state = previous == null
            ? await LiveHttp.liveTraceE(traceReq: req, heartbeat: heartbeat)
            : await LiveHttp.liveTraceX(
                traceReq: req,
                traceResp: previous,
                heartbeat: heartbeat,
              );
        return state.dataOrNull;
      },
    );
  }

  void _stopLiveTraceTimer() {
    _traceWanted = false;
    _trace.stop();
  }
}

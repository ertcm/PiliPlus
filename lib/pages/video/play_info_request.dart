import 'package:dio/dio.dart' show CancelToken;

/// One play-info query per episode. A menu opened during startup joins the
/// same query. A covered route can discard an unfinished query without
/// forgetting completed metadata, even if the same episode is opened again.
class PlayInfoRequest {
  CancelToken? _token;
  Future<bool>? _pending;
  bool _ready = false;

  Future<bool> ensure(Future<bool> Function(CancelToken) load) {
    if (_ready) return Future.value(true);
    final pending = _pending;
    if (pending != null) return pending;
    final token = _token = CancelToken();
    return _pending = Future.sync(() => load(token))
        .then((loaded) {
          if (token.isCancelled) return false;
          return _ready = loaded;
        }, onError: (Object _) => false)
        .whenComplete(() {
          if (identical(token, _token)) {
            _token = null;
            _pending = null;
          }
        });
  }

  void interrupt() {
    final token = _token;
    _pending = null;
    _token = null;
    token?.cancel();
  }

  void reset() {
    interrupt();
    _ready = false;
  }
}

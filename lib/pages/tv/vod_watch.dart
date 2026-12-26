/// One tick per 500 ms of requested foreground playback. The recovery budget
/// spans all reopens. A trickle of bytes cannot extend the first-frame limit.
class TvVodWatch {
  int attempts = 0;
  int _ticks = 0,
      _age = 0,
      _bufferTicks = 0,
      _videoStall = 0,
      _idle = 0,
      _still = 0,
      _stable = 0;
  int _position = -1, _buffer = 0;
  bool get stable => _stable >= 6;
  void reset() {
    attempts = _ticks = 0;
    reopened();
  }

  void reopened() {
    _age = _bufferTicks = _videoStall = _idle = _still = _stable = _buffer = 0;
    _position = -1;
  }

  bool retry() {
    if (_ticks >= 48 || attempts >= 3) return false;
    attempts++;
    return true;
  }

  String? tick({
    required bool ready,
    required bool frame,
    required int position,
    required int buffer,
    required bool buffering,
    required bool recovering,
    bool videoBuffered = false,
  }) {
    final moved = _position >= 0 && _position != position;
    _idle = moved || buffer > _buffer ? 0 : _idle + 1;
    _still = ready && !moved ? _still + 1 : 0;
    _position = position;
    _buffer = buffer;
    _age++;
    _bufferTicks = buffering ? _bufferTicks + 1 : 0;
    // Selected decoder, play intent and >= 5s of playable media, yet the
    // renderer stays in BUFFERING. Changing CDN cannot fix a stuck codec.
    _videoStall = buffering && videoBuffered && !moved && !recovering
        ? _videoStall + 1
        : 0;
    if (!recovering && !buffering && frame && ready && moved) {
      _stable++;
      if (stable) _ticks = attempts = 0;
      return null;
    }
    _stable = 0;
    if (++_ticks >= 48) return 'BUDGET_TIMEOUT';
    if (recovering) return null;
    if (_videoStall >= (frame ? 6 : 10)) return 'FRAME_STALL';
    if (!frame && _age >= 16) return 'FRAME_TIMEOUT';
    if (ready && _still >= 6) return 'READY_STALL';
    if (buffering && (_idle >= 10 || _bufferTicks >= 20)) {
      return 'BUFFERING_TIMEOUT';
    }
    return null;
  }
}

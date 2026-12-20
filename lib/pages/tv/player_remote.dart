part of 'player.dart';

extension _RemoteControls on TvPlayerState {
  List<int> get _buttonIds => tvControlOrder(
    GStorage.setting.get('tv.buttons'),
  ).where(_buttons.containsKey).toList();
  List<_Action> get _controls {
    final buttons = _buttons;
    return [for (final id in _buttonIds) buttons[id]!];
  }

  String get _remoteHint {
    if (selected != null && _buttonIds.elementAtOrNull(selected!) == 2) {
      return '确认 开关弹幕     长按确认 弹幕设置';
    }
    if (authorFocus) {
      return _canFollow
          ? '确认 关注设置     ← 主页     ↑ 菜单     ↓ 进度条'
          : '确认 查看主页     ↑ 菜单     ↓ 进度条';
    }
    final up = tvPref('tv.key.0', 0) != 0
        ? '快捷键'
        : _hasAuthor
        ? (_canFollow ? '关注' : '主页')
        : '菜单';
    final down = tvPref('tv.key.1', 0) != 0 ? '快捷键' : '控制栏';
    return '左右 调整进度     确认 播放 / 暂停     ↑ $up     ↓ $down';
  }

  int get _downTarget => math.max(0, _buttonIds.indexOf(tvPref('tv.down', 0)));
  bool _shortcut(int key) {
    if (key < 0 || panelOpen) return false;
    final id = tvPref('tv.key.$key', 0);
    if (id == 0) return false;
    final actions = <int, VoidCallback>{
      1: _menu,
      2: () => _show(control: _downTarget),
      3: _play,
      4: _danmaku,
      5: _quality,
      12: _info,
      13: _sleep,
      if (!streaming) ...{
        6: _speed,
        7: _episodes,
        8: _comments,
        if (hasBlocks) 9: _segments,
        10: () => _switchEpisode(false),
        11: () => _switchEpisode(true),
        14: _subtitles,
        if (_buttons.containsKey(8)) 15: _interact,
        if (_buttons.containsKey(11)) 16: _videoDetails,
      },
    };
    final action = actions[id];
    if (action != null) {
      action();
    } else {
      SmartDialog.showToast('当前视频不支持该操作');
    }
    return true;
  }

  List<String> _metrics() {
    final core = player.videoPlayerController;
    num? fps, speed, drops;
    String? decoder, host;
    if (core is TvMedia3) {
      final m = core.metrics;
      decoder = m['decoder'] as String?;
      fps = m['fps'] as num?;
      drops = m['dropped'] as num?;
      speed = m['bps'] as num?;
      host = m['host'] as String?;
    } else if (core is NativePlayer) {
      String? property(String key) {
        try {
          final v = core.getProperty(key);
          return v.isEmpty ? null : v;
        } catch (_) {
          return null;
        }
      }

      fps = num.tryParse(property('estimated-vf-fps') ?? '');
      speed = num.tryParse(property('cache-speed') ?? '');
      drops = num.tryParse(property('frame-drop-count') ?? '');
      final hardware = property('hwdec-current');
      final codec = property('video-format') ?? property('video-codec');
      decoder = [
        if (codec != null) codec.toUpperCase(),
        if (hardware == 'no')
          '软件解码'
        else if (hardware != null)
          '硬件解码 · $hardware',
      ].join(' / ');
      host = Uri.tryParse(video?.videoUrl ?? live?.videoUrl ?? '')?.host;
    }
    return [
      if (core is TvMedia3)
        'ExoPlayer · ${core.renderLabel} · ${core.decoderLabel}'
      else if (core is NativePlayer)
        player.tvSoftwareSession ? tvEngineLabels[tvSoftwareEngine] : 'mpv',
      if (decoder != null && decoder.isNotEmpty) '解码器  $decoder',
      [
        if (fps != null && fps.isFinite) '${fps.toStringAsFixed(1)} fps',
        if (drops != null) '丢帧  $drops',
        if (speed != null) '${(speed / 1024).toStringAsFixed(0)} KB/s',
      ].join('    '),
      if (host != null && host.isNotEmpty) 'CDN  $host',
    ]..removeWhere((line) => line.isEmpty);
  }

  Widget _persistentInfo() => Positioned(
    top: showClock ? 42 : 14,
    right: 20,
    child: IgnorePointer(
      child: StreamBuilder<int>(
        stream: Stream.periodic(const Duration(seconds: 2), (v) => v),
        builder: (_, _) {
          final data = player.videoPlayerController?.state;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                [
                  '${data?.width ?? 0} × ${data?.height ?? 0}   ${player.playbackSpeed}×',
                  ..._metrics(),
                ].join('\n'),
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 14, color: Colors.white),
              ),
            ),
          );
        },
      ),
    ),
  );
}

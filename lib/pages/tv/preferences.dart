import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/tv_preferences.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;

T tvPref<T>(String key, T fallback) {
  final value = GStorage.setting.get(key);
  return value is T ? value : fallback;
}

typedef TvNetworkOptions = ({bool ipv4, TvHttpProxy? proxy, bool media});

TvNetworkOptions get tvConfiguredNetwork {
  final proxy = tvPref(SettingBoxKey.enableSystemProxy, false)
      ? tvParseProxy(
          '${tvPref(SettingBoxKey.systemProxyHost, '')}:${tvPref(SettingBoxKey.systemProxyPort, '')}',
        )
      : null;
  return (
    ipv4: tvPref('tv.ipv4', false), proxy: proxy,
    // Existing API-only proxy configurations keep their original scope.
    media: proxy != null && tvPref('tv.proxyMedia', false),
  );
}

// Snapshot once when request adapters are initialized. A network change must
// not enable half of the next configuration before the requested restart.
final tvActiveNetwork = tvConfiguredNetwork;
TvHttpProxy? get tvMediaProxy =>
    tvActiveNetwork.media ? tvActiveNetwork.proxy : null;

const tvDefaultEngine = 1;
const tvSoftwareEngine = 2;
const tvEngineLabels = ['mpv', 'ExoPlayer', 'mpv · 兼容软解'];
int get tvPreferredEngine {
  final id = tvPref('tv.engine', tvDefaultEngine);
  return id >= 0 && id < tvEngineLabels.length ? id : tvDefaultEngine;
}

const tvBalanceLevels = ['关', '低', '中', '高'];
const tvRenderModes = ['SurfaceView', 'TextureView', '兼容纹理'];
int get tvRenderMode =>
    tvPref('tv.render', 0).clamp(0, tvRenderModes.length - 1);
String get tvRenderName => tvRenderModes[tvRenderMode];

/// Starting ExoPlayer or browsing the home grid must not load the optional
/// native mpv library. Check once per process before creating an mpv player.
class TvMpvLibrary {
  TvMpvLibrary(this._initialize);
  final int Function() _initialize;
  int? _version;
  bool get available => _version != 0;
  bool get useExo =>
      !available ||
      tvPreferredEngine == tvDefaultEngine ||
      tvActiveNetwork.ipv4 ||
      tvActiveNetwork.media;
  bool get forceSoftware => !useExo && tvPreferredEngine == tvSoftwareEngine;
  String get engineLabel =>
      tvEngineLabels[useExo ? tvDefaultEngine : tvPreferredEngine];

  bool ensureLoaded() {
    if (_version == null) {
      try {
        final api = _initialize();
        _version = api > 0 ? api : 0;
      } catch (_) {
        _version = 0;
      }
    }
    return available;
  }

  bool selectExo() => useExo || !ensureLoaded();
  String? get version => switch (_version) {
    final int v when v > 0 => '${v >> 16}.${v & 0xffff}',
    _ => null,
  };
}

final tvMpv = TvMpvLibrary(() {
  MediaKit.ensureInitialized();
  return NativePlayer.apiVersion;
});
bool get tvUsesExo => tvMpv.useExo;

const tvButtons = [
  '播放 / 暂停',
  '选集',
  '弹幕',
  '画质',
  '倍速',
  '评论',
  '空降助手',
  '发弹幕',
  '互动',
  '醒目留言',
  '更多设置',
  '视频详情页',
  '上一集',
  '下一集',
];
const tvShortcuts = [
  '默认',
  '更多设置',
  '控制栏',
  '播放 / 暂停',
  '弹幕开关',
  '画质',
  '倍速',
  '选集',
  '评论',
  '空降助手',
  '上一集',
  '下一集',
  '播放信息',
  '定时关闭',
  '字幕',
  '视频互动',
  '视频详情页',
];

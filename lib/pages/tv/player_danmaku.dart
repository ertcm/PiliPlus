part of 'player.dart';

extension _PlayerDanmaku on TvPlayerState {
  Future<void> _danmakuSettings() async {
    if (panelOpen || !mounted) return;
    final global = !player.tempPlayerConf;
    final enabled = player.enableShowDanmakuAdaptive;
    final toggle = TvDmControl.flag(
      '弹幕开关',
      enabled.value,
      (v) => enabled.value = v,
      initial: true,
    );
    final opacity = TvDmControl(
      '不透明度',
      (player.danmakuOpacity.value * 100).round(),
      0,
      100,
      100,
      (v) => player.danmakuOpacity.value = v / 100,
      step: 5,
      unit: '%',
    );
    final controls = [
      toggle,
      TvDmControl(
        '显示区域',
        (DanmakuOptions.danmakuShowArea * 100).round(),
        10,
        100,
        50,
        (v) => DanmakuOptions.danmakuShowArea = v / 100,
        step: 5,
        unit: '%',
      ),
      TvDmControl(
        '弹幕行高',
        (DanmakuOptions.danmakuLineHeight * 10).round(),
        10,
        30,
        16,
        (v) => DanmakuOptions.danmakuLineHeight = v / 10,
        divisor: 10,
      ),
      TvDmControl(
        '全屏字体大小',
        (DanmakuOptions.danmakuFontScaleFS * 100).round(),
        50,
        250,
        120,
        (v) => DanmakuOptions.danmakuFontScaleFS = v / 100,
        step: 5,
        unit: '%',
      ),
      opacity,
      TvDmControl(
        '字体粗细',
        DanmakuOptions.danmakuFontWeight + 1,
        1,
        9,
        6,
        (v) => DanmakuOptions.danmakuFontWeight = v - 1,
      ),
      TvDmControl(
        '描边粗细',
        (DanmakuOptions.danmakuStrokeWidth * 10).round(),
        0,
        50,
        15,
        (v) => DanmakuOptions.danmakuStrokeWidth = v / 10,
        step: 5,
        divisor: 10,
      ),
      TvDmControl(
        '滚动弹幕时长',
        DanmakuOptions.danmakuDuration.round(),
        1,
        50,
        7,
        (v) => DanmakuOptions.danmakuDuration = v.toDouble(),
        unit: ' 秒',
      ),
      TvDmControl(
        '静态弹幕时长',
        DanmakuOptions.danmakuStaticDuration.round(),
        1,
        50,
        4,
        (v) => DanmakuOptions.danmakuStaticDuration = v.toDouble(),
        unit: ' 秒',
      ),
      if (!streaming)
        TvDmControl(
          '智能云屏蔽',
          DanmakuOptions.danmakuWeight,
          0,
          11,
          0,
          (v) => DanmakuOptions.danmakuWeight = v,
          unit: ' 级',
        ),
      TvDmControl.flag(
        '滚动弹幕固定速度',
        DanmakuOptions.danmakuFixedV,
        (v) => DanmakuOptions.danmakuFixedV = v,
      ),
      TvDmControl.flag(
        '海量弹幕',
        DanmakuOptions.danmakuMassiveMode,
        (v) => DanmakuOptions.danmakuMassiveMode = v,
      ),
      TvDmControl.flag(
        '固定转滚动',
        DanmakuOptions.danmakuStatic2Scroll,
        (v) => DanmakuOptions.danmakuStatic2Scroll = v,
      ),
      for (final (type, name) in const [
        (2, '滚动'),
        (5, '顶部'),
        (4, '底部'),
        (6, '彩色'),
        (7, '高级'),
      ])
        TvDmControl.flag(
          '屏蔽$name弹幕',
          DanmakuOptions.blockTypes.contains(type),
          (v) {
            if (v) {
              DanmakuOptions.blockTypes.add(type);
            } else {
              DanmakuOptions.blockTypes.remove(type);
            }
            DanmakuOptions.blockColorful = DanmakuOptions.blockTypes.contains(
              6,
            );
          },
        ),
    ];

    var dirty = false;
    _hide();
    _panelWidth = TvDanmakuPanel.panelWidth;
    try {
      await showDialog<void>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (_) => TvDanmakuPanel(
          controls: controls,
          global: global,
          onChanged: (control) {
            dirty = true;
            if (control == opacity || control == toggle) return;
            player.danmakuController?.updateOption(
              DanmakuOptions.get(
                notFullscreen: false,
                speed: streaming ? 1.0 : player.playbackSpeed,
              ),
            );
          },
        ),
      );
      if (dirty && global && mounted) {
        await DanmakuOptions.save(player.danmakuOpacity.value);
        await GStorage.setting.put(
          streaming
              ? SettingBoxKey.enableShowLiveDanmaku
              : SettingBoxKey.enableShowDanmaku,
          enabled.value,
        );
      }
    } finally {
      _panelWidth = null;
      if (mounted) _hide();
    }
  }
}

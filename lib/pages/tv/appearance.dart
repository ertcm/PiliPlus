part of 'home.dart';

extension _Appearance on _TvHomeState {
  String get _chosenColor =>
      colorThemeTypes.elementAtOrNull(Pref.customColor)?.label ??
      '#${Pref.customColor.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  Future<void> _setTheme({int? seed, required bool dynamic}) async {
    if (dynamic && !await MyApp.initPlatformState()) {
      SmartDialog.showToast('系统未提供动态取色，请指定颜色');
      return;
    }
    if (seed != null) {
      await GStorage.setting.put(SettingBoxKey.customColor, seed);
    }
    await GStorage.setting.put(SettingBoxKey.dynamicColor, dynamic);
    Get.updateMyAppTheme();
    if (mounted) _refreshOptions();
  }

  Future<void> _chooseColor() async {
    final value = await showDialog<int>(
      context: context,
      builder: (_) => const _Palette(),
    );
    if (value != null && mounted) await _setTheme(seed: value, dynamic: false);
  }

  void _readAppearance() {
    TvLook.mode = tvPref('tv.mode', 0).clamp(0, 2);
    TvLook.font = tvPref('tv.font', 1.0).clamp(.85, 1.15);
    TvLook.scale = tvPref('tv.scale', 1.0).clamp(.85, 1.1);
    TvLook.applyInterface(tvPref(TvInterfaceProfile.key, 0));
    TvLook.images = TvLook.quality(tvPref('tv.images', -1));
  }

  void _look(String key, Object value) {
    GStorage.setting.put(key, value);
    _readAppearance();
  }

  List<_Option> get _appearance => [
    (
      label: '动态取色',
      value: Pref.dynamicColor ? '已开启' : '已关闭',
      action: () => _setTheme(dynamic: !Pref.dynamicColor),
    ),
    (
      label: '应用主题',
      value: Pref.dynamicColor ? '动态取色' : _chosenColor,
      action: _chooseColor,
    ),
    _choice(
      '主题模式',
      TvLook.mode,
      [0, 1, 2],
      (v) => ['深色模式', '浅色模式', '纯黑模式'][v],
      (v) => _look('tv.mode', v),
    ),
    _choice(
      '字体缩放',
      TvLook.font,
      [.85, .9, 1.0, 1.05, 1.10, 1.15],
      (v) => '${(v * 100).round()}%',
      (v) => _look('tv.font', v),
    ),
    _choice(
      '界面缩放',
      TvLook.scale,
      [.85, .9, .95, 1.0, 1.05, 1.1],
      (v) => '${(v * 100).round()}%',
      (v) => _look('tv.scale', v),
    ),
    _choice(
      '运行模式',
      TvLook.interfaceMode,
      [0, 1, 2],
      (v) => v == 0
          ? '自动 · ${TvLook.profile.compact(0) ? '精简' : '标准'}'
          : TvInterfaceProfile.choices[v],
      (v) => _look(TvInterfaceProfile.key, v),
    ),
    _choice(
      '图片质量',
      tvPref('tv.images', -1).clamp(-1, 2),
      [-1, 0, 1, 2],
      (v) => v == -1
          ? '跟随运行模式 · ${TvLook.compact ? '流畅' : '标准'}'
          : ['流畅', '标准', '高清'][v],
      (v) => _look('tv.images', v),
    ),
    _switch(
      '全屏显示',
      tvPref('tv.full', true),
      'tv.full',
      onChanged: (v) {
        if (v) {
          hideSystemBar();
        } else {
          showSystemBar();
        }
      },
    ),
    _flag('避开屏幕缺口', 'tv.safe'),
  ];
}

class _Palette extends StatefulWidget {
  const _Palette();
  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  static const columns = 5;
  late final preset = colorThemeTypes.elementAtOrNull(Pref.customColor);
  late final current = preset == null ? 0 : Pref.customColor + 1;
  late final seed = preset?.color ?? Color(Pref.customColor);
  late int selected = current;
  late final schemes = [
    for (final color in [seed, ...colorThemeTypes.map((e) => e.color)])
      color.asColorSchemeSeed(
        Pref.schemeVariant,
        TvLook.light ? Brightness.light : Brightness.dark,
      ),
  ];

  String _name(int i) => i == 0 ? '自定义' : colorThemeTypes[i - 1].label;

  Future<Color?> _input(BuildContext context, Color color) async {
    final value = await tvInput(
      context,
      '输入颜色值',
      initial: tvColorHex(color).substring(1),
      hint: '如 FF7299',
      validate: (value) =>
          RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(value) ? null : '请输入六位十六进制颜色值',
    );
    return value == null
        ? null
        : Color(0xff000000 | int.parse(value.replaceFirst('#', ''), radix: 16));
  }

  Future<void> _choose(int i) async {
    final result = i == 0
        ? await showDialog<int>(
            context: context,
            barrierColor: const Color(0xd9090c10),
            builder: (_) => TvColorWheel(initial: seed, input: _input),
          )
        : i - 1;
    if (mounted && result != null) Navigator.pop(context, result);
  }

  void _key(TvKey key) {
    switch (key) {
      case TvKey.back:
        Navigator.pop(context);
      case TvKey.ok:
        _choose(selected);
      default:
        final step = switch (key) {
          TvKey.up => -columns,
          TvKey.down => columns,
          TvKey.left when selected % columns > 0 => -1,
          TvKey.right when selected % columns < columns - 1 => 1,
          _ => 0,
        };
        final next = selected + step;
        if (next != selected && next >= 0 && next < schemes.length) {
          setState(() => selected = next);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = schemes[selected];
    final accent = tvAccent(context);
    return Remote(
      onKey: _key,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 550,
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
            decoration: tvPanel(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '应用主题',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                Container(
                  height: 54,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: preview.primary,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.palette_outlined, color: preview.onPrimary),
                      const SizedBox(width: 10),
                      Text(
                        selected == 0
                            ? '自定义  ${tvColorHex(seed)}'
                            : _name(selected),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: preview.onPrimary,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.play_circle_fill_rounded,
                        color: preview.onPrimary,
                        size: 30,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, size) => GridView.builder(
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent:
                            size.maxHeight / (schemes.length / columns).ceil(),
                      ),
                      itemCount: schemes.length,
                      itemBuilder: (_, i) {
                        final focused = selected == i;
                        return GestureDetector(
                          onTap: () => _choose(i),
                          child: Container(
                            margin: const EdgeInsets.all(2),
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: focused
                                  ? accent.withValues(alpha: .14)
                                  : null,
                              border: Border.all(
                                color: focused ? accent : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox.square(
                                    dimension: 42,
                                    child: ColorPalette(
                                      colorScheme: schemes[i],
                                      selected:
                                          !Pref.dynamicColor && current == i,
                                      showBgColor: false,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _name(i),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: focused ? accent : Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  selected == 0
                      ? '确认打开取色球     返回取消'
                      : '方向键预览     确认应用并关闭动态取色     返回取消',
                  style: const TextStyle(fontSize: 14, color: soft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

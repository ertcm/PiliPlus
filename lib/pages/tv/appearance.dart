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
    TvLook.mode = tvPref('tv.mode', 0);
    TvLook.font = tvPref('tv.font', 1.0);
    TvLook.scale = tvPref('tv.scale', 1.0);
    TvLook.images = tvPref('tv.images', 1);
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
    (
      label: '首页精选大图',
      value: GStorage.setting.get('tvShowcase', defaultValue: true) == true
          ? '已开启'
          : '已关闭',
      action: () {
        GStorage.setting.put(
          'tvShowcase',
          GStorage.setting.get('tvShowcase', defaultValue: true) != true,
        );
        _refreshOptions();
      },
    ),
    _choice(
      '视频网格',
      density,
      [3, 4, 5],
      (n) => '每行 $n 个',
      (n) => GStorage.setting.put('tvColumns', n),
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
      '图片质量',
      TvLook.images,
      [0, 1, 2],
      (v) => ['流畅', '标准', '高清'][v],
      (v) => _look('tv.images', v),
    ),
  ];
}

class _Palette extends StatefulWidget {
  const _Palette();
  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  static const columns = 5;
  late int selected = Pref.customColor.clamp(0, colorThemeTypes.length);
  Future<void> _choose(int i) async {
    int? result = i;
    if (i == colorThemeTypes.length) {
      result = await showDialog<int>(
        context: context,
        builder: (_) => const _HexInput(),
      );
    }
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
        if (next >= 0 && next <= colorThemeTypes.length) {
          setState(() => selected = next);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = colorThemeTypes.elementAtOrNull(selected);
    final swatch = current?.color ?? tvAccent(context);
    final foreground =
        ThemeData.estimateBrightnessForColor(swatch) == Brightness.light
        ? ink
        : Colors.white;
    return Remote(
      onKey: _key,
      child: TvStage(
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 506,
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
            decoration: tvPanel(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '指定颜色',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 16),
                Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    color: swatch,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.palette_outlined, color: foreground),
                      const SizedBox(width: 10),
                      Text(
                        current?.label ?? '自定义颜色',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: foreground,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.play_circle_fill_rounded,
                        color: foreground,
                        size: 32,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, size) => GridView.builder(
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent:
                            size.maxHeight /
                            ((colorThemeTypes.length + 1) / columns).ceil(),
                      ),
                      itemCount: colorThemeTypes.length + 1,
                      itemBuilder: (_, i) {
                        final focused = selected == i;
                        final color = colorThemeTypes.elementAtOrNull(i)?.color;
                        return GestureDetector(
                          onTap: () => _choose(i),
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: focused ? 59 : 50,
                              height: focused ? 59 : 50,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: focused
                                      ? Colors.white
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: color ?? Colors.white12,
                                ),
                                child: color == null
                                    ? const Icon(
                                        Icons.add_rounded,
                                        color: Colors.white,
                                      )
                                    : !Pref.dynamicColor &&
                                          Pref.customColor == i
                                    ? Icon(
                                        Icons.check_rounded,
                                        color:
                                            ThemeData.estimateBrightnessForColor(
                                                  color,
                                                ) ==
                                                Brightness.light
                                            ? ink
                                            : Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '方向键预览     确认应用并关闭动态取色     返回取消',
                  style: TextStyle(fontSize: 14, color: soft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HexInput extends StatefulWidget {
  const _HexInput();
  @override
  State<_HexInput> createState() => _HexInputState();
}

class _HexInputState extends State<_HexInput> {
  final input = TextEditingController();
  bool invalid = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = input.text.trim().replaceFirst(RegExp('^#'), '');
    if (!RegExp(r'^[A-Fa-f0-9]{6}$').hasMatch(raw)) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, 0xff000000 | int.parse(raw, radix: 16));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: TextField(
      autofocus: true,
      controller: input,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: '自定义颜色',
        hintText: '如 FF7299',
        errorText: invalid ? '请输入六位十六进制颜色值' : null,
        suffixIcon: IconButton(
          onPressed: _submit,
          icon: const Icon(Icons.done),
        ),
      ),
    ),
  );
}

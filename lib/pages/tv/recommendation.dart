part of 'home.dart';

extension _RecommendOptions on _TvHomeState {
  _Option _keywordRule({required bool zone, bool dynamics = false}) {
    final title = dynamics
        ? '动态关键词过滤'
        : zone
        ? '分区关键词过滤'
        : '标题关键词过滤';
    final raw = dynamics
        ? Pref.banWordForDyn
        : zone
        ? Pref.banWordForZone
        : Pref.banWordForRecommend;
    return (
      label: title,
      value: raw.isEmpty ? '未设置' : raw,
      action: () async {
        final value = await tvInput(
          context,
          title,
          initial: raw,
          maxLength: 360,
          hint: '多个关键词用 | 分隔，留空清除',
          validate: tvRuleError,
        );
        if (!mounted || value == null || value == raw) return;
        final pattern = RegExp(value, caseSensitive: false);
        GStorage.setting.put(
          dynamics
              ? SettingBoxKey.banWordForDyn
              : zone
              ? SettingBoxKey.banWordForZone
              : SettingBoxKey.banWordForRecommend,
          value,
        );
        if (dynamics) {
          DynamicsDataModel.banWordForDyn = pattern;
          DynamicsDataModel.enableFilter = value.isNotEmpty;
        } else if (zone) {
          VideoHttp.zoneRegExp = pattern;
          VideoHttp.enableFilter = value.isNotEmpty;
        } else {
          RecommendFilter.rcmdRegExp = pattern;
          RecommendFilter.enableFilter = value.isNotEmpty;
        }
        _refreshOptions();
      },
    );
  }

  _Option _threshold(
    String label,
    int current,
    List<int> choices,
    String suffix,
    String key,
    ValueChanged<int> apply,
  ) {
    String display(int value) => value <= 0 ? '不限' : '≥ $value$suffix';
    return (
      label: label,
      value: display(current),
      action: () async {
        final selected = await chooseTv(
          context,
          label,
          [
            ...choices.map(display),
            '自定义',
          ],
          initial: choices.contains(current)
              ? choices.indexOf(current)
              : choices.length,
        );
        if (selected == null || !mounted) return;
        int? value;
        if (selected == choices.length) {
          final bound = label == '点赞率' ? 100 : 2147483647;
          final raw = await tvInput(
            context,
            '$label（$suffix）',
            initial: current.toString(),
            keyboard: TextInputType.number,
            maxLength: 10,
            validate: (s) {
              final n = int.tryParse(s);
              return n == null || n < 0 || n > bound
                  ? '请输入 0 到 $bound 之间的整数'
                  : null;
            },
          );
          value = int.tryParse(raw ?? '');
        } else {
          value = choices[selected];
        }
        if (!mounted || value == null) return;
        GStorage.setting.put(key, value);
        apply(value);
        _refreshOptions();
      },
    );
  }

  List<_Option> get _recommendOptions => [
    _choice(
      '首页推荐来源',
      tvRecommendationSource,
      RcmdSource.values,
      (v) => v.label,
      (v) {
        GStorage.setting.putAll({
          SettingBoxKey.appRcmd: v == RcmdSource.app,
          SettingBoxKey.rcmdSource: v.index,
        });
      },
    ),
    _switch(
      '保留首页推荐刷新',
      Pref.enableSaveLastData,
      SettingBoxKey.enableSaveLastData,
    ),
    _switch('显示上次看到位置提示', Pref.savedRcmdTip, SettingBoxKey.savedRcmdTip),
    _threshold(
      '点赞率',
      Pref.minLikeRatioForRecommend,
      [0, 1, 2, 3, 4],
      '%',
      SettingBoxKey.minLikeRatioForRecommend,
      (v) => RecommendFilter.minLikeRatioForRecommend = v,
    ),
    _keywordRule(zone: false),
    _keywordRule(zone: true),
    _threshold(
      '视频时长',
      Pref.minDurationForRcmd,
      [0, 30, 60, 90, 120, 300],
      ' 秒',
      SettingBoxKey.minDurationForRcmd,
      (v) => RecommendFilter.minDurationForRcmd = v,
    ),
    _threshold(
      '播放量',
      Pref.minPlayForRcmd,
      [0, 50, 100, 500, 1000, 10000],
      ' 次',
      SettingBoxKey.minPlayForRcmd,
      (v) => RecommendFilter.minPlayForRcmd = v,
    ),
    _switch(
      '已关注UP豁免推荐过滤',
      Pref.exemptFilterForFollowed,
      SettingBoxKey.exemptFilterForFollowed,
      onChanged: (v) => RecommendFilter.exemptFilterForFollowed = v,
    ),
    _switch(
      '过滤器也应用于详情页相关视频',
      Pref.applyFilterToRelatedVideos,
      SettingBoxKey.applyFilterToRelatedVideos,
      onChanged: (v) => RecommendFilter.applyFilterToRelatedVideos = v,
    ),
  ];
}

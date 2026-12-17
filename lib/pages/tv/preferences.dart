import 'package:PiliPlus/utils/storage.dart';

T tvPref<T>(String key, T fallback) {
  final value = GStorage.setting.get(key);
  return value is T ? value : fallback;
}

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

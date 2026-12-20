import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/pages/tv/vtt.dart';
import 'package:PiliPlus/utils/subtitle_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BCC carries rounded milliseconds across minute and hour, skipping malformed rows', () {
    final items = [
      {
        'from': 59.9996,
        'to': '61.031',
        'content': ' a < b & c > d \r\n\r\n 第二行',
      },
      {'from': 2, 'to': 5, 'content': 42},
      {'from': -1, 'to': 2, 'content': '坏行'},
      {'from': 3, 'to': double.nan, 'content': '空'},
      {'from': 3599.9999, 'to': 3600.002, 'content': '节目'},
    ];
    final video = SubtitleUtils.json2Vtt(items);
    expect(video, contains('00:01:00.000 --> 00:01:01.031'));
    expect(video, contains('01:00:00.000 --> 01:00:00.002'));
    expect(
      SubtitleUtils.json2Srt(items),
      contains('2\n01:00:00,000 --> 01:00:00,002'),
    );
    expect(tvVttCues(video), [
      (60000, 61031, 'a < b & c > d\n第二行'),
      (3600000, 3600002, '节目'),
    ]);
  });
  test('full-length BCC uses the same conversion as a short track', () async {
    final cues = [
      for (int i = 0; i < 2400; i++)
        {'from': i, 'to': i + 1, 'content': '第 $i 句 <原文>'},
    ];
    final raw = jsonEncode({'body': cues});
    final bytes = Uint8List.fromList(utf8.encode(raw));
    expect(await SubtitleUtils.decode(bytes), SubtitleUtils.json2Vtt(cues));
    expect(
      await SubtitleUtils.decode(bytes, format: .srt),
      SubtitleUtils.json2Srt(cues),
    );
    expect(await SubtitleUtils.decode(bytes, format: .json), raw);
    for (final value in ['<html/>', '{"body":null}', '{"body":[]}']) {
      await expectLater(
        SubtitleUtils.decode(Uint8List.fromList(utf8.encode(value))),
        throwsFormatException,
      );
    }
  });
  test('overlapping subtitles stay readable until each track ends', () {
    expect(
      tvVttCues(
        '00:02,100 --> 00:03,000\n短\n\n00:01.0 --> 00:04.0\n长\n\n'
        '00:04.00 --> 00:05.00 align:end\n<u>末尾</u> 3 < 4 > 2',
      ),
      [
        (1000, 2100, '长'),
        (2100, 3000, '长\n短'),
        (3000, 4000, '长'),
        (4000, 5000, '末尾 3 < 4 > 2'),
      ],
    );
    expect(tvVttCues('00:00.5 --> 00:01.0\n上\n\n00:00.5 --> 00:01.0\n下'), [
      (500, 1000, '上\n下'),
    ]);
    expect(
      tvVttCues(
        '00:00.013 --> 00:60.001\n越界\n\n'
        'NOTE not a cue\n00:01.0 --> 00:02.0\n忽略',
      ),
      isEmpty,
    );
  });
  test('only usable JSON cues can replace a cached file', () {
    bool usable(String data) =>
        SubtitleUtils.hasCues(Uint8List.fromList(utf8.encode(data)));
    expect(usable('<html>Bad response</html>'), isFalse);
    expect(usable('{"body":[]}'), isFalse);
    expect(
      usable('{"body":[null,{"from":10,"to":9,"content":"过期"}]}'),
      isFalse,
    );
    expect(usable('{"body":[{"from":0,"to":1,"content":"可用"}]}'), isTrue);
    expect(() => SubtitleUtils.json2Vtt([]), throwsFormatException);
  });
  test(
    'machine-generated tracks can be marked by type without a language prefix',
    () {
      int index(int mode) => tvSubtitleIndex(
        ['zh-CN', 'en'],
        aiTracks: [true, false],
        preferred: 'zh',
        mode: mode,
        muted: false,
      );
      expect(index(1), 2);
      expect(index(2), 2);
      expect(
        tvSubtitleIndex(
          ['zh'],
          aiTracks: [true],
          preferred: 'zh',
          mode: 2,
          muted: true,
        ),
        0,
      );
    },
  );
}

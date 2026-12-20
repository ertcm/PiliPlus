import 'dart:async';

import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mainUrl =
      'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/18/a.m4s?a=A%2fb&b=x+y';
  const backup = 'https://backup.example.invalid/video.m4s?ticket=a%2Fb%3D';
  test(
    'invalid or empty loudness measurements cannot replace a usable filter',
    () {
      for (final bad in <dynamic>[
        {},
        null,
        {'other': 55},
        {'target_i': double.infinity},
        {'measured_i': 'bad'},
        {'measured_i': null},
      ]) {
        expect(Volume.fromCache(bad), isNull);
      }
      expect(Volume.fromCache({'target_i': -17})!.targetI, -17);
    },
  );

  PlayUrlModel sample(List<int> codes) => PlayUrlModel.fromJson({
    'dash': {
      'video': [
        for (final code in codes)
          {'id': code, 'baseUrl': mainUrl, 'codecs': 'avc1'},
      ],
    },
    'support_formats': [
      for (final code in [64, 80, 120, 125]) {'quality': code},
    ],
  });

  testWidgets(
    'first frame does not wait for unused qualities and late results are fenced',
    (tester) async {
      final model = sample([32, 125, 80]);
      expect(model.missingVideoQualityBelowHighest, 120);
      final barrier = Completer<List<VideoItem>>();
      var released = false, active = true;
      int? tried;
      final request =
          VideoUtils.supplementQualities(model, 80, (code) {
            tried = code;
            return barrier.future;
          }, current: () => active).then((_) {
            released = true;
          });
      await tester.pump();
      expect(tried, 120);
      expect(released, isTrue);
      active = false;
      barrier.complete(sample([120]).dash!.video!);
      await tester.pump();
      await request;
      expect(model.dash!.video!.availableVideoQualities, {32, 125, 80});
    },
  );

  testWidgets(
    'prefer needed quality, bound wait on slow replies and keep codec alternatives',
    (tester) async {
      final model = sample([125, 32]);
      final barrier = Completer<List<VideoItem>>();
      int? tried;
      var released = false;
      final request =
          VideoUtils.supplementQualities(model, 80, (code) {
            tried = code;
            return barrier.future;
          }, current: () => true).then((_) {
            released = true;
          });
      await tester.pump(const Duration(milliseconds: 2999));
      expect(tried, 80);
      expect(released, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(released, isTrue);
      await request;
      expect(model.dash!.video, hasLength(2));
      final extra = sample([80, 80, 32]).dash!.video!;
      extra[1].codecs = 'av01';
      barrier.complete(extra);
      await tester.pump();
      expect(model.dash!.video!.map((v) => v.id), [125, 80, 80, 32]);
      expect(
        VideoUtils.findTargetVideo(model.dash!.video!, 80, null, [], [
          .AV1,
        ]).$4.codecs,
        'av01',
      );
    },
  );

  test('missing quality failure still permits playback and no extra fetch when complete', () async {
    final model = sample([125, 32]);
    await VideoUtils.supplementQualities(
      model,
      80,
      (_) async => throw const FormatException(),
      current: () => true,
    );
    expect(model.dash!.video, hasLength(2));
    int queries = 0;
    await VideoUtils.supplementQualities(sample([125, 120, 80, 64]), 80, (
      _,
    ) async {
      queries++;
      return null;
    }, current: () => true);
    expect(queries, 0);
    model.lastPlayTime = '5000';
    expect(model.lastPlayTime, 5000);
  });

  test('a damaged optional stream or field leaves working DASH alternatives selectable', () {
    final model = PlayUrlModel.fromJson({
      'quality': '80',
      'timelength': '251004',
      'last_play_time': '1500',
      'accept_quality': [120, 80, '64', null, {}],
      'accept_description': 'bad',
      'support_formats': [
        null,
        {
          'quality': '64',
          'display_desc': '高清',
          'codecs': [null, 'avc1'],
        },
      ],
      'dash': {
        'duration': '251',
        'minBufferTime': 2,
        'video': [
          null,
          {},
          {
            'id': 80,
            'base_url': '',
            'backup_url': [null],
          },
          {
            'id': '64',
            'base_url': 42,
            'backupUrl': ['', null, backup],
            'bandwidth': '440000',
            'frameRate': 30,
            'codecs': 'avc1',
          },
        ],
        'flac': {
          'audio': {'id': null},
        },
        'dolby': 0,
        'audio': [
          {},
          null,
          {
            'id': 30216,
            'baseUrl': mainUrl,
            'backup_url': [1, null],
          },
        ],
      },
      'volume': {'measured_tp': 'broken'},
      'language': {
        'items': [
          42,
          {},
          {'lang': 'eng', 'production_type': '2'},
        ],
      },
      'clip_info_list': [
        null,
        {'start': 0, 'end': 2, 'clipType': 'CLIP_TYPE_OP'},
        {'start': -1, 'end': 3},
      ],
    });
    final dash = model.dash!;
    expect(dash.minBufferTime, 2.0);
    expect(dash.duration, 251);
    expect(model.acceptQuality, [120, 80, 64]);
    expect(model.timeLength, 251004);
    expect(model.lastPlayTime, 1500);
    expect(model.language!.items!.single.title, 'eng（AI）');
    expect(model.volume, isNull);
    expect(model.clipInfoList!.single.segment, [0, 2000]);
    final source = VideoUtils.findTargetVideo(
      dash.video!,
      80,
      model.acceptQuality,
      model.supportFormats!,
      [.AVC],
    );
    expect(source.$4.playUrls.single, backup);
    expect(source.$4.frameRate, '30');
    expect(source.$4.bandWidth, 440000);
    expect(source.$4.quality.shortDesc, '高清');
    expect(dash.audio!.single.playUrls.single, mainUrl);
  });

  test('an unavailable DASH row is not advertised, while progressive part positions stay intact', () {
    final model = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          {'id': 80, 'baseUrl': 'file:///not-media'},
          {'id': 64, 'base_url': 'https://user@example.invalid/foo'},
        ],
      },
      'durl': [
        {'order': 1, 'length': '2000', 'url': '//cdn.example.invalid/one.mp4'},
        null,
        {
          'order': 3,
          'length': 3000,
          'backup_url': [null, backup],
        },
      ],
    });
    expect(model.dash!.video, isEmpty);
    expect(model.durl, hasLength(3));
    expect(model.durl!.first.length, 2000);
    expect(
      model.durl!.first.playUrls.single,
      'https://cdn.example.invalid/one.mp4',
    );
    expect(model.durl![1].playUrls, isEmpty);
    expect(model.durl!.last.playUrls.single, backup);
  });

  test('stream selection prepares all tracks or fails without partially replacing media', () {
    VideoUtils.cdnService = CDNService.baseUrl;
    VideoUtils.disableAudioCDN = false;
    final dash = PlayUrlModel.fromJson({
      'dash': {
        'video': [
          {'id': 80, 'baseUrl': mainUrl, 'codecs': 'avc1'},
        ],
        'audio': [
          {'id': 30216, 'baseUrl': backup},
        ],
      },
    });
    final selected = VideoUtils.resolveStreams(
      dash,
      quality: 120,
      audioQuality: 30216,
      codecs: [.AVC],
    );
    expect(selected.video.id, 80);
    expect(selected.audio!.code, 30216);
    expect(selected.videoUrl, mainUrl);
    expect(selected.audioUrl, backup);
    expect(selected.parts, isEmpty);
    for (final rows in [
      [],
      [
        {'url': mainUrl},
        null,
        {'url': backup},
      ],
    ]) {
      final broken = PlayUrlModel.fromJson({'durl': rows});
      expect(
        () => VideoUtils.resolveStreams(
          broken,
          quality: 80,
          audioQuality: 30216,
          codecs: [.AVC],
        ),
        throwsFormatException,
      );
    }
    final parts = PlayUrlModel.fromJson({
      'durl': [
        {'url': mainUrl, 'length': 1000},
        {
          'backup_url': [backup],
          'length': 2500,
        },
      ],
    });
    final progressive = VideoUtils.resolveStreams(
      parts,
      quality: 80,
      audioQuality: 30216,
      codecs: [.AVC],
    );
    expect(progressive.parts.map((p) => p.durationMs), [1000, 2500]);
    expect(progressive.videoUrl, contains(backup));
    expect(progressive.audioUrl, isEmpty);
    expect(progressive.audio, isNull);
    expect(selected.videoUrl, mainUrl);
  });

  test(
    'do not rewrite audio URLs includes mcdn and unknown upgcxcode sources',
    () {
      VideoUtils.disableAudioCDN = true;
      const mcdn = 'https://a1.mcdn.bilivideo.com/v1/resource?q=a%2fb';
      const other =
          'https://archive.example.invalid/upgcxcode/test.m4s?os=mcdn';
      for (final url in [mcdn, other, mainUrl]) {
        expect(
          VideoUtils.getCdnUrl(
            [url, mainUrl],
            isAudio: true,
            defaultCDNService: CDNService.hw,
          ),
          url,
        );
      }
      VideoUtils.disableAudioCDN = false;
      expect(
        VideoUtils.getCdnUrl(
          [mainUrl],
          isAudio: true,
          defaultCDNService: CDNService.hw,
        ),
        mainUrl.replaceFirst('mirrorcos', 'mirrorhw'),
      );
    },
  );

  test('Akamai URL stays intact even with a domestic preference, domestic alternatives win when available', () {
    const overseas =
        'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/12/a.m4s?hdnts=a%2fb%3D';
    expect(
      VideoUtils.getCdnUrl([overseas], defaultCDNService: CDNService.ali),
      overseas,
    );
    expect(
      Uri.parse(
        VideoUtils.getCdnUrl([
          overseas,
          mainUrl,
        ], defaultCDNService: CDNService.hw),
      ).host,
      CDNService.hw.host,
    );
    expect(
      VideoUtils.getCdnUrl([
        mainUrl,
        overseas,
      ], defaultCDNService: CDNService.akamai),
      overseas,
    );
  });
}

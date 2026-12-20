import 'package:PiliPlus/models/common/super_resolution_type.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PgcInfoModel series({bool main = true}) => PgcInfoModel.fromJson({
    'type': 4,
    'season_id': 2,
    if (main)
      'episodes': [
        {'ep_id': 1, 'show_title': '第一话'},
        {'ep_id': 2, 'show_title': '  ', 'long_title': '第二话'},
      ],
    'section': [
      {'title': '不可见'},
      {'title': '', 'episodes': <dynamic>[]},
      {
        'title': '花絮',
        'episodes': [
          {'ep_id': 3},
          {'id': 4},
        ],
      },
    ],
    'user_status': {
      'progress': {'last_ep_id': 4},
    },
  });

  test('a missing or empty first section never hides later episodes or breaks resume', () {
    final show = series(main: false);
    final (item, index) = show.findEpisode();
    expect(index, 2);
    expect(item!.id, 4);
    expect(show.findEpisode(99).$1?.epId, 3);
    expect(show.findEpisode(99).$2, 2);
    expect(PgcInfoModel().findEpisode(99), (null, null));
    expect(show.episodeGroups.single.title, '花絮');
    expect(show.episodesIn(-1), isEmpty);
  });

  test('default and manual reversal keep each group, next episode and saved IDs consistent', () {
    final show = series();
    for (final section in show.episodeGroups) {
      show
        ..setEpisodeOrder(section.index, reverse: true)
        ..setEpisodeOrder(section.index, reverse: true);
    }
    expect(show.episodeGroups.map((e) => e.title), ['正片', '花絮']);
    expect(show.episodesIn(null).map((e) => e.epId), [2, 1]);
    expect(show.episodesIn(null).first.episodeLabel, '第二话');
    expect(show.episodesIn(2).first.id, 4);
    expect(show.findEpisode(1).$1?.episodeLabel, '第一话');
    expect(show.findEpisode(3).$2, 2);
    show.setEpisodeOrder(2, reverse: false);
    expect(show.episodesIn(2).first.epId, 3);
    expect(show.reversed(2), false);
    expect(show.reversed(null), true);
    show.setEpisodeOrder(23, reverse: true);
    expect(show.reversed(23), false);
  });

  test('automatic mpv shaders only apply to anime with hardware on', () {
    SuperResolutionType mode(
      int? type, {
      bool hw = true,
      bool live = false,
      SuperResolutionType? manual,
    }) => SuperResolutionType.forSource(
      hardware: hw,
      live: live,
      pgcType: type,
      saved: .quality,
      manual: manual,
    );
    expect(mode(1), SuperResolutionType.quality);
    expect(mode(4), SuperResolutionType.quality);
    expect(mode(null), SuperResolutionType.disable);
    expect(mode(2), SuperResolutionType.disable);
    expect(mode(1, hw: false), SuperResolutionType.disable);
    expect(mode(1, manual: .disable), SuperResolutionType.disable);
    expect(mode(null, manual: .efficiency), SuperResolutionType.efficiency);
    expect(mode(4, live: true, manual: .quality), SuperResolutionType.disable);
  });
}

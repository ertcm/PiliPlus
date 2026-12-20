import 'package:PiliPlus/utils/parse_int.dart';

const tvWatchStates = ['全部', '想看', '在看', '看过'];

enum TvSeriesChange {
  follow,
  want,
  watching,
  watched,
  remove;

  String title(String type) => switch (this) {
    follow => type,
    remove => '取消$type',
    _ => tvWatchStates[index],
  };

  int get status => switch (this) {
    follow => 2,
    remove => 0,
    _ => index,
  };
}

class TvSeriesStatus {
  const TvSeriesStatus(this.followed, this.status);
  final bool followed;
  final int status;

  static TvSeriesStatus? fromMap(Map data) {
    int? flag(Object? value) {
      if (value is num && (!value.isFinite || value % 1 != 0)) return null;
      return safeToInt(value);
    }

    final followed = flag(data['follow']);
    if (followed != 0 && followed != 1) return null;
    final state = flag(data['follow_status']) ?? 0;
    return TvSeriesStatus(
      followed == 1,
      followed == 1 && state >= 1 && state <= 3 ? state : 0,
    );
  }

  List<TvSeriesChange> get actions => followed
      ? const [
          TvSeriesChange.want,
          TvSeriesChange.watching,
          TvSeriesChange.watched,
          TvSeriesChange.remove,
        ]
      : const [TvSeriesChange.follow];

  bool isCurrent(TvSeriesChange action) =>
      followed && status > 0 && action.status == status;
}

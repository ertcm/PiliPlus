import 'package:PiliPlus/utils/parse_int.dart';

class ReplyPage {
  int? num;
  int? size;
  int? count;

  ReplyPage({this.num, this.size, this.count});

  factory ReplyPage.fromJson(Map<String, dynamic> json) => ReplyPage(
    num: safeToInt(json['num']),
    size: safeToInt(json['size']),
    count: safeToInt(json['count']),
  );
}

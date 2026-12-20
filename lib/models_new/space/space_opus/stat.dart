class Stat {
  String? like;

  Stat({this.like});

  factory Stat.fromJson(Map<String, dynamic> json) => Stat(
    like: switch (json['like']) {
      String s => s.trim(),
      num n => n.toString(),
      _ => null,
    },
  );
}

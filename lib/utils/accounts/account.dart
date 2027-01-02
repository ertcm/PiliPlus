import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/http/refresh.dart';
import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/grpc_headers.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart' show Options;
import 'package:hive_ce/hive.dart';

sealed class Account {
  Map<String, dynamic>? toJson() => null;

  Future<void>? onChange() => null;

  Set<AccountType> get type => const {};

  bool get activated => false;

  set activated(bool value) => throw UnimplementedError();

  String? get accessKey => throw UnimplementedError();

  DefaultCookieJar get cookieJar => throw UnimplementedError();

  String get csrf => throw UnimplementedError();

  Future<void> delete() => throw UnimplementedError();

  Map<String, String> get headers => throw UnimplementedError();

  Map<String, String> get grpcHeaders => throw UnimplementedError();

  bool get isLogin => throw UnimplementedError();

  int get mid => throw UnimplementedError();

  String? get refresh => throw UnimplementedError();

  set buvid(String value) => throw UnimplementedError();
  String get buvid => throw UnimplementedError();

  const Account();
}

@HiveType(typeId: 9)
class LoginAccount extends Account {
  @override
  bool get isLogin => !retired;
  @override
  @HiveField(0)
  final DefaultCookieJar cookieJar;
  String? _accessKey;
  @override
  @HiveField(1)
  String? get accessKey => _accessKey;
  String? _refresh;
  @override
  @HiveField(2)
  String? get refresh => _refresh;
  @override
  @HiveField(3)
  final Set<AccountType> type;

  late String _buvid = AnonymousAccount()._buvid;
  @override
  @HiveField(4)
  String get buvid => _buvid;
  @override
  set buvid(String value) {
    if (_buvid == value) return;
    _buvid = value;
    grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
    onChange();
  }

  @override
  bool activated = false;

  @override
  late final int mid = int.parse(_midStr);

  @override
  late final Map<String, String> headers = {
    ...Constants.baseHeaders,
    'x-bili-mid': _midStr,
    'x-bili-aurora-eid': IdUtils.genAuroraEid(mid),
  };

  @override
  late final Map<String, String> grpcHeaders = GrpcHeaders.newHeaders(this);

  @override
  String get csrf => retired
      ? ''
      : cookieJar
                .domainCookies['bilibili.com']?['/']?['bili_jct']
                ?.cookie
                .value ??
            '';

  bool _retired = false;
  bool get retired => _retired;

  /// In-flight requests hold an instance, not just a UID. Retire it before
  /// yielding so a late response cannot restore a session or replace a renewal.
  void retire() => _retired = true;

  @override
  Future<void> delete() {
    final id = _midStr;
    retire();
    return Future.wait([
      if (identical(_box.get(id), this)) _box.delete(id),
      cookieJar.deleteAll(),
    ]);
  }

  @override
  Future<void>? onChange() {
    if (retired) return null;
    final current = _box.get(_midStr);
    if (current != null && !identical(current, this)) return null;
    return _box.put(_midStr, this);
  }

  /// Only an explicit login can replace an existing session for the same UID.
  Future<void> saveLogin() async {
    if (retired || mid <= 0 || csrf.isEmpty) throw StateError('登录信息不完整');
    final old = _box.get(_midStr);
    if (old != null && !identical(old, this)) {
      type.addAll(old.type);
      old.retire();
    }
    try {
      await _box.put(_midStr, this);
    } catch (_) {
      if (old != null && identical(_box.get(_midStr), old)) {
        old._retired = false;
      }
      rethrow;
    }
  }

  @override
  Map<String, dynamic>? toJson() => {
    'cookies': cookieJar.toJson(),
    'accessKey': accessKey,
    'refresh': refresh,
    'expiresAt': ?expiresAt,
    'buvid': buvid,
    'type': type.map((i) => i.index).toList(),
  };

  late final String _midStr = cookieJar
      .domainCookies['bilibili.com']!['/']!['DedeUserID']!
      .cookie
      .value;

  late final Box<LoginAccount> _box = Accounts.account;

  LoginAccount(
    this.cookieJar,
    this._accessKey,
    this._refresh, [
    Set<AccountType>? type,
    String? buvid,
    this.expiresAt,
  ]) : type = type ?? {} {
    if (buvid != null) _buvid = buvid;
    cookieJar.setBuvid3();
  }

  factory LoginAccount.fromJson(Map json) => LoginAccount(
    BiliCookieJar.fromJson(json['cookies']),
    json['accessKey'],
    json['refresh'],
    (json['type'] as Iterable?)?.map((i) => AccountType.values[i]).toSet(),
    json['buvid'],
    json['expiresAt'] as int?,
  );

  @HiveField(5)
  int? expiresAt;
  int _revision = 0;
  int get revision => _revision;
  static int get _nowInSeconds => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Future<void>? _refreshing;

  Future<void> refreshTokenIfNeeded([_]) {
    if (retired ||
        (_accessKey?.isEmpty ?? true) ||
        (_refresh?.isEmpty ?? true)) {
      return Future.value();
    }
    return _refreshing ??= _renew().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<void> _renew() async {
    try {
      var expires = expiresAt;
      if (expires == null) {
        final info = (await RefreshHttp.oauthInfo(this)).dataOrNull;
        if (retired || info == null) return;
        final seconds = info['expires_in'];
        if (info['mid'] != null && info['mid'].toString() != _midStr) return;
        if (seconds is! int) return;
        expiresAt = expires = _nowInSeconds + seconds;
        await onChange();
      }
      if (retired || expires - _nowInSeconds >= 5 * Duration.secondsPerDay) {
        return;
      }
      final response = (await RefreshHttp.refreshToken(this)).dataOrNull;
      if (retired || response == null || response['status'] != 0) return;

      final token = response['token_info'] as Map;
      if (token['mid'] != null && token['mid'].toString() != _midStr) return;
      final accessKey = token['access_token'] as String;
      final refresh = token['refresh_token'] as String;
      final seconds = token['expires_in'] as int;
      if (accessKey.isEmpty || refresh.isEmpty || seconds <= 0) return;
      final cookies = (response['cookie_info'] as Map)['cookies'] as List;
      final updated = <String, SerializableCookie>{};
      const fields = {
        'SESSDATA',
        'bili_jct',
        'DedeUserID',
        'DedeUserID__ckMd5',
        'sid',
      };
      for (final raw in cookies.whereType<Map>()) {
        final name = raw['name'];
        final value = raw['value'];
        if (name is! String ||
            !fields.contains(name) ||
            value is! String ||
            value.isEmpty) {
          continue;
        }
        if (name == 'DedeUserID' && value != _midStr) return;
        updated[name] = SerializableCookie(
          Cookie(name, value)..setBiliDomain(),
        );
      }
      final session = updated['SESSDATA']?.cookie.value;
      if (session == null ||
          !updated.containsKey('bili_jct') ||
          !updated.containsKey('DedeUserID')) {
        return;
      }
      final confirmed = await RefreshHttp.confirmRefresh(
        this,
        session: session,
      );
      if (retired || !confirmed.isSuccess) return;

      // Validate the entire response before replacing stored credentials.
      final now = _nowInSeconds;
      updated['b_nut'] = SerializableCookie(
        Cookie('b_nut', now.toString())..setBiliDomain(),
      );
      final domain = cookieJar.domainCookies['bilibili.com'] ??= {};
      (domain['/'] ??= {}).addAll(updated);
      _accessKey = accessKey;
      _refresh = refresh;
      expiresAt = now + seconds;
      _revision++;
      grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
      await onChange();
      if (!retired && identical(Accounts.main, this)) {
        await LoginUtils.setWebCookie(this);
      }
    } catch (_) {
      // Startup renewal is best effort. Never log or copy a credential response.
    }
  }

  @override
  int get hashCode => mid.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is LoginAccount && mid == other.mid);
}

class AnonymousAccount extends Account {
  @override
  final bool isLogin = false;
  @override
  final DefaultCookieJar cookieJar = DefaultCookieJar();
  @override
  final String? accessKey = null;
  @override
  final String? refresh = null;
  @override
  final Set<AccountType> type = {};
  @override
  final int mid = 0;
  @override
  final String csrf = '';
  @override
  final Map<String, String> headers = Constants.baseHeaders;

  @override
  late final Map<String, String> grpcHeaders = GrpcHeaders.newHeaders(this);

  @override
  bool activated = true;

  late String _buvid = Pref.buvid;
  @override
  String get buvid => _buvid;
  @override
  set buvid(String value) {
    if (_buvid == value) return;
    _buvid = value;
    grpcHeaders.addAll(GrpcHeaders.newHeaders(this));
    GStorage.setting.put(SettingBoxKey.buvid, value);
  }

  @override
  Future<void> delete() {
    grpcHeaders['x-bili-fawkes-req-bin'] = GrpcHeaders.fawkes;
    return cookieJar.deleteAll().whenComplete(_getBuvid);
  }

  static final _instance = AnonymousAccount._();

  AnonymousAccount._() {
    _getBuvid();
  }

  Future<void> _getBuvid() async {
    try {
      final res = await Request().get(
        '/x/frontend/finger/spi',
        options: Options(extra: {'account': const NoAccount()}),
      );
      final resData = res.data;
      if (resData['code'] == 0) {
        final data = resData['data'];
        final String b3 = data['b_3'];
        final String b4 = data['b_4'];
        final bnut = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
        (cookieJar.domainCookies['bilibili.com'] ??= {
            '/': {},
          })['/']!
          ..['buvid3'] = SerializableCookie(
            Cookie('buvid3', b3)..setBiliDomain(),
          )
          ..['b_nut'] = SerializableCookie(
            Cookie('b_nut', bnut)..setBiliDomain(),
          )
          ..['buvid4'] = SerializableCookie(
            Cookie('buvid4', b4)..setBiliDomain(),
          );
      } else {
        throw resData;
      }
    } catch (_) {
      cookieJar.setBuvid3();
    }
  }

  factory AnonymousAccount() => _instance;

  @override
  int get hashCode => cookieJar.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AnonymousAccount && cookieJar == other.cookieJar);
}

extension BiliCookie on Cookie {
  void setBiliDomain([String domain = '.bilibili.com']) {
    this.domain = domain;
    httpOnly = false;
    path = '/';
  }
}

extension BiliCookieJar on DefaultCookieJar {
  Map<String, String> toJson() {
    final cookies = domainCookies['bilibili.com']?['/'] ?? const {};
    return {for (final i in cookies.values) i.cookie.name: i.cookie.value};
  }

  List<Cookie> toList() =>
      domainCookies['bilibili.com']?['/']?.entries
          .map((i) => i.value.cookie)
          .toList() ??
      [];

  void setBuvid3() {
    (domainCookies['bilibili.com'] ??= {
      '/': {},
    })['/']!['buvid3'] ??= SerializableCookie(
      Cookie('buvid3', IdUtils.genBuvid3())..setBiliDomain(),
    );
  }

  static Map<String, String> parseHeader(String header) {
    final values = <String, String>{};
    for (final raw in header.split(';')) {
      final field = raw.trim();
      if (field.isEmpty || field.contains(RegExp(r'[\r\n]'))) continue;
      try {
        final cookie = Cookie.fromSetCookieValue(field);
        if (cookie.name.isNotEmpty) values[cookie.name] = cookie.value;
      } on FormatException {
        continue;
      }
    }
    return values;
  }

  static DefaultCookieJar fromJson(Map json) =>
      DefaultCookieJar(ignoreExpires: true)
        ..domainCookies['bilibili.com'] = {
          '/': {
            for (final i in json.entries)
              i.key: SerializableCookie(
                Cookie(i.key, i.value)..setBiliDomain(),
              ),
          },
        };

  static DefaultCookieJar fromList(List cookies) =>
      DefaultCookieJar(ignoreExpires: true)
        ..domainCookies['bilibili.com'] = {
          '/': {
            for (final i in cookies)
              i['name']!: SerializableCookie(
                Cookie(i['name']!, i['value']!)..setBiliDomain(),
              ),
          },
        };
}

final class NoAccount extends Account {
  const NoAccount();
}

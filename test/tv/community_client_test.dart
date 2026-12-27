import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final vote in [false, true]) {
    for (final type in DioExceptionType.values) {
      test(
        'community vote=$vote handles $type without unsafe replay',
        () async {
          final options = RequestOptions(path: '/api/test');
          final calls = <bool>[];
          final result = SponsorBlock.sendWithRecovery((retry) async {
            calls.add(retry);
            if (!retry) throw DioException(requestOptions: options, type: type);
            return Response(requestOptions: options, statusCode: 200);
          }, vote: vote);
          if (type == DioExceptionType.connectionTimeout ||
              (!vote &&
                  (type == DioExceptionType.connectionError ||
                      type == DioExceptionType.receiveTimeout))) {
            expect((await result).statusCode, 200);
            expect(calls, [false, true]);
          } else {
            await expectLater(result, throwsA(isA<DioException>()));
            expect(calls, [false]);
          }
        },
      );
    }
  }

  test('read retries once at most and respects cancellation', () async {
    for (final cancel in [false, true]) {
      final token = CancelToken();
      var calls = 0;
      await expectLater(
        SponsorBlock.sendWithRecovery(
          (retry) {
            calls++;
            if (cancel) token.cancel();
            throw DioException(
              requestOptions: RequestOptions(path: '/'),
              type: DioExceptionType.receiveTimeout,
            );
          },
          vote: false,
          cancelToken: token,
        ),
        throwsA(isA<DioException>()),
      );
      expect(calls, cancel ? 1 : 2);
    }
  });
  test('supplementary roots only apply to the community API on Android 7', () {
    const url = 'https://bsb.prts.cc/api/skipSegments?videoID=BV1';
    for (final sdk in [0, 14, 23, 26, 30, 37]) {
      expect(SponsorBlock.useCommunityRoots(url, sdk), isFalse);
    }
    for (final sdk in [24, 25]) {
      expect(SponsorBlock.useCommunityRoots(url, sdk), isTrue);
      expect(
        SponsorBlock.useCommunityRoots(
          'https://BSB.PRTS.CC:443/api/status/uptime',
          sdk,
        ),
        isTrue,
      );
      for (final other in [
        'http://bsb.prts.cc/api/status/uptime',
        'https://bsb.prts.cc:9443/api/skipSegments',
        'https://user@bsb.prts.cc/api/skipSegments',
        'https://bsb.prts.cc.invalid/api/skipSegments',
        'https://bsb.prts.cc@elsewhere.invalid/api/skipSegments',
        'https://bsb.prts.cc/api-extra/skipSegments',
        'https://bsb.prts.cc/api/../other',
        'https:/api/status/uptime',
        'https:///api/status/uptime',
        'https://[::',
        '',
      ]) {
        expect(
          SponsorBlock.useCommunityRoots(other, sdk),
          isFalse,
          reason: other,
        );
      }
    }
  });

  test('bundled certificates match the public ISRG X1 and X2 roots', () {
    const expected = {
      'isrg-x1':
          '96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6',
      'isrg-x2':
          '69729b8e15a86efc177a57afb7171dfc64add28c2fca8cf1507e34453ccb1470',
    };
    expected.forEach((name, digest) {
      final pem = File('assets/tv/trust/$name.pem').readAsLinesSync();
      final der = base64Decode(
        pem.where((line) => !line.startsWith('-')).join(),
      );
      expect(sha256.convert(der).toString(), digest, reason: name);
    });
  });
}

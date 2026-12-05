import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:odoo_rpc/odoo_rpc.dart';

void main() {
  group('DatabaseExpiredException', () {
    test('toString is exactly the user-facing message', () {
      const expected =
          'This database has expired. Please contact your administrator or '
          'Odoo to renew the subscription.';

      expect(DatabaseExpiredException.message, expected);
      expect(const DatabaseExpiredException().toString(), expected);
    });
  });

  group('DatabaseExpiry.hasExpired', () {
    // Noon UTC, so "12 hours" boundaries fall on midnight and are easy to read.
    final now = DateTime.utc(2025, 6, 1, 12, 0, 0);

    bool expired(Object? value, {DateTime? at}) =>
        DatabaseExpiry.hasExpired(value, now: at ?? now);

    test('a past date is expired', () {
      expect(expired('2025-05-01 00:00:00'), isTrue);
    });

    test('a future date is not expired', () {
      expect(expired('2025-07-01 00:00:00'), isFalse);
    });

    test('accepts a date with no time part', () {
      expect(expired('2025-05-31'), isTrue);
      expect(expired('2025-06-05'), isFalse);
    });

    test('exactly now is expired', () {
      expect(expired('2025-06-01 12:00:00'), isTrue);
    });

    test('less than 12 hours left already counts as expired', () {
      expect(expired('2025-06-01 23:59:00'), isTrue);
    });

    test('exactly 12 hours left is not expired', () {
      expect(expired('2025-06-02 00:00:00'), isFalse);
      expect(expired('2025-06-02'), isFalse);
    });

    test('12 hours past is expired', () {
      expect(expired('2025-06-01 00:00:00'), isTrue);
      expect(expired('2025-06-01'), isTrue);
    });

    test('accepts the ISO "T" form', () {
      expect(expired('2025-05-01T00:00:00'), isTrue);
      expect(expired('2999-01-01T00:00:00'), isFalse);
    });

    test('ignores a fractional-second or zone tail', () {
      expect(expired('2025-05-01 00:00:00.123456'), isTrue);
      expect(expired('2999-01-01 00:00:00.5Z'), isFalse);
      expect(expired('2025-05-01T00:00:00+02:00'), isTrue);
      // The tail does not move the boundary: still read as UTC.
      expect(expired('2025-06-02 00:00:00.999'), isFalse);
      expect(expired('2025-06-02T00:00:00-05:00'), isFalse);
    });

    test('anything that is not a string date is not expired', () {
      for (final value in <Object?>[
        null,
        false,
        true,
        '',
        'never',
        'false',
        0,
        20250101,
        <String>[],
        <String, Object?>{},
      ]) {
        expect(expired(value), isFalse, reason: 'value: $value');
      }
    });

    test('impossible dates are not expired', () {
      for (final value in [
        '2025-13-01', // month 13
        '2025-00-10', // month 0
        '2025-02-30', // rolls into March
        '2025-04-31', // rolls into May
        '2025-01-00', // day 0
        '2025-01-01 24:00:00', // rolls into the next day
        '2025-01-01 12:60:00',
        '2025-01-01 12:00:61',
      ]) {
        expect(expired(value), isFalse, reason: 'value: $value');
      }
    });

    test('a real leap day is still read', () {
      expect(expired('2024-02-29'), isTrue);
      expect(expired('2999-02-28'), isFalse);
    });

    test('a non-UTC "now" gives the same answers as the same instant in UTC',
        () {
      final localNow = now.toLocal();
      expect(localNow.isUtc, isFalse);
      expect(localNow.isAtSameMomentAs(now), isTrue);

      for (final value in [
        '2025-05-01 00:00:00',
        '2025-06-01 12:00:00',
        '2025-06-01 23:59:00',
        '2025-06-02 00:00:00',
        '2025-06-01 00:00:00',
        '2025-07-01',
      ]) {
        expect(
          expired(value, at: localNow),
          expired(value),
          reason: 'value: $value',
        );
      }
    });

    test('defaults to the real clock', () {
      expect(DatabaseExpiry.hasExpired('2000-01-01'), isTrue);
      expect(DatabaseExpiry.hasExpired('2999-01-01'), isFalse);
    });
  });

  group('DatabaseExpiry.check', () {
    test('reports an expired database from the session info', () async {
      var parameterReads = 0;
      final result = await DatabaseExpiry.check(
        readSessionInfo: () async => {'expiration_date': '2000-01-01'},
        readParameter: () async {
          parameterReads++;
          return '2999-01-01';
        },
      );

      expect(result, isTrue);
      expect(parameterReads, 0);
    });

    test('a valid date is not expired', () async {
      final result = await DatabaseExpiry.check(
        readSessionInfo: () async => {'expiration_date': '2999-12-31 00:00:00'},
        readParameter: () async => '2000-01-01',
      );

      expect(result, isFalse);
    });

    test('a session info without the key (Community) never reads the '
        'parameter', () async {
      var parameterReads = 0;
      final result = await DatabaseExpiry.check(
        readSessionInfo: () async => {'uid': 2},
        readParameter: () async {
          parameterReads++;
          return '2000-01-01';
        },
      );

      expect(result, isFalse);
      expect(parameterReads, 0);
    });

    test('a false value never reads the parameter', () async {
      var parameterReads = 0;
      final result = await DatabaseExpiry.check(
        readSessionInfo: () async => {'expiration_date': false},
        readParameter: () async {
          parameterReads++;
          return '2000-01-01';
        },
      );

      expect(result, isFalse);
      expect(parameterReads, 0);
    });

    test('a non-map answer never reads the parameter', () async {
      for (final answer in <Object?>[null, 'ok', 7, <Object?>[]]) {
        var parameterReads = 0;
        final result = await DatabaseExpiry.check(
          readSessionInfo: () async => answer,
          readParameter: () async {
            parameterReads++;
            return '2000-01-01';
          },
        );

        expect(result, isFalse, reason: 'answer: $answer');
        expect(parameterReads, 0, reason: 'answer: $answer');
      }
    });

    test('falls back to the parameter only when the session info call '
        'threw', () async {
      var parameterReads = 0;
      final result = await DatabaseExpiry.check(
        readSessionInfo: () async => throw Exception('boom'),
        readParameter: () async {
          parameterReads++;
          return '2000-01-01 00:00:00';
        },
      );

      expect(result, isTrue);
      expect(parameterReads, 1);

      expect(
        await DatabaseExpiry.check(
          readSessionInfo: () async => throw Exception('boom'),
          readParameter: () async => '2999-01-01',
        ),
        isFalse,
      );
      expect(
        await DatabaseExpiry.check(
          readSessionInfo: () async => throw Exception('boom'),
          readParameter: () async => false,
        ),
        isFalse,
      );
    });

    test('lets the user in when everything fails', () async {
      final result = await DatabaseExpiry.check(
        readSessionInfo: () async => throw Exception('no session info'),
        readParameter: () async => throw Exception('no parameter'),
      );

      expect(result, isFalse);
    });
  });

  group('DatabaseExpiry.isExpired', () {
    http.Response jsonRpc(Object? result) => http.Response(
      jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': result}),
      200,
      headers: {'content-type': 'application/json'},
    );

    http.Response jsonRpcError() => http.Response(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 1,
        'error': {'code': 200, 'message': 'Odoo Server Error', 'data': {}},
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

    test('reads expiration_date from get_session_info', () async {
      final requests = <http.Request>[];
      final client = OdooClient(
        'https://odoo.example.com',
        httpClient: MockClient((request) async {
          requests.add(request);
          return jsonRpc({'uid': 2, 'expiration_date': '2000-01-01 00:00:00'});
        }),
      );

      expect(await DatabaseExpiry.isExpired(client), isTrue);

      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.url.path, '/web/session/get_session_info');
      expect(jsonDecode(requests.single.body)['method'], 'call');
    });

    test('a valid date and a Community answer are not expired', () async {
      for (final info in <Map<String, Object?>>[
        {'uid': 2, 'expiration_date': '2999-01-01 00:00:00'},
        {'uid': 2},
        {'uid': 2, 'expiration_date': false},
      ]) {
        final requests = <http.Request>[];
        final client = OdooClient(
          'https://odoo.example.com',
          httpClient: MockClient((request) async {
            requests.add(request);
            return jsonRpc(info);
          }),
        );

        expect(await DatabaseExpiry.isExpired(client), isFalse);
        // A definite answer: no fallback request.
        expect(requests, hasLength(1), reason: 'info: $info');
      }
    });

    test('falls back to ir.config_parameter when get_session_info fails',
        () async {
      final requests = <http.Request>[];
      final client = OdooClient(
        'https://odoo.example.com',
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/web/session/get_session_info') {
            return jsonRpcError();
          }
          return jsonRpc('2000-01-01 00:00:00');
        }),
      );

      expect(await DatabaseExpiry.isExpired(client), isTrue);

      expect(requests.map((r) => r.url.path), [
        '/web/session/get_session_info',
        '/web/dataset/call_kw',
      ]);
      final params = jsonDecode(requests.last.body)['params'];
      expect(params['model'], 'ir.config_parameter');
      expect(params['method'], 'get_param');
      expect(params['args'], ['database.expiration_date']);
    });

    test('lets the user in when both requests fail', () async {
      final client = OdooClient(
        'https://odoo.example.com',
        httpClient: MockClient((_) async => throw http.ClientException('down')),
      );

      expect(await DatabaseExpiry.isExpired(client), isFalse);
    });

    testWidgets('gives up after 10 seconds and lets the user in', (
      tester,
    ) async {
      final client = OdooClient(
        'https://odoo.example.com',
        // Never answers.
        httpClient: MockClient((_) => Completer<http.Response>().future),
      );

      bool? result;
      DatabaseExpiry.isExpired(client).then((value) => result = value);

      await tester.pump(const Duration(seconds: 9));
      expect(result, isNull, reason: 'still waiting at 9 s');

      await tester.pump(const Duration(seconds: 2));
      expect(result, isFalse, reason: 'gave up at 10 s');
    });
  });
}

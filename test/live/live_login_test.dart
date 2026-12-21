// Live tests for signing in: password login, the module and portal-user gate,
// and the HTTP two-factor login that scrapes Odoo's own login pages.
//
// Opt-in, like the rest of test/live — see live_server.dart. Beyond the usual
// defines these need two users on the server (both with the same password as
// the main login):
//
//   * `totpuser` — an internal user with two-factor authentication on, whose
//     TOTP secret is the base32 string below;
//   * `portal`   — a portal user.
//
//     --dart-define=ODOO_LIVE_TOTP_SECRET=JBSWY3DPEHPK3PXP
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// A transitive dependency, used only to compute the six-digit code an
// authenticator app would show.
// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';
import 'package:mobo_rental/Core/odoo/odoo_version.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/rental_access_service.dart';
import 'package:mobo_rental/features/login/services/totp_http_login_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_server.dart';

/// Connectivity without the platform channels, so the real session manager can
/// run against a server on localhost.
class _Connectivity extends Fake implements ConnectivityService {
  @override
  void startMonitoring() {}
  @override
  Future<void> ensureInternetOrThrow() async {}
  @override
  Future<void> ensureServerReachable(String serverUrl) async {}
  @override
  void setCurrentServerUrl(String? serverUrl) {}
}

/// Answers the secure-storage channel from memory, so a login can store the
/// password it was given.
void _mockSecureStorage() {
  final store = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async {
      final args = (call.arguments as Map?) ?? const {};
      switch (call.method) {
        case 'write':
          store[args['key'] as String] = args['value'] as String;
          return null;
        case 'read':
          return store[args['key']];
        case 'delete':
          store.remove(args['key']);
          return null;
        case 'readAll':
          return Map<String, String>.from(store);
        case 'deleteAll':
          store.clear();
          return null;
        case 'containsKey':
          return store.containsKey(args['key']);
      }
      return null;
    },
  );
}

/// RFC 6238 TOTP (SHA-1, six digits, thirty-second step) — what Odoo checks.
String _totp(String base32Secret, {int stepOffset = 0}) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  var bits = 0;
  var value = 0;
  final key = <int>[];
  for (final c in base32Secret.toUpperCase().split('')) {
    value = (value << 5) | alphabet.indexOf(c);
    bits += 5;
    if (bits >= 8) {
      key.add((value >> (bits - 8)) & 0xFF);
      bits -= 8;
    }
  }
  final counter =
      DateTime.now().millisecondsSinceEpoch ~/ 1000 ~/ 30 + stepOffset;
  final message = ByteData(8)..setUint64(0, counter);
  final mac = Hmac(sha1, key).convert(message.buffer.asUint8List()).bytes;
  final offset = mac.last & 0x0F;
  final code = ((mac[offset] & 0x7F) << 24) |
      (mac[offset + 1] << 16) |
      (mac[offset + 2] << 8) |
      mac[offset + 3];
  return (code % 1000000).toString().padLeft(6, '0');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final server = LiveServer.fromEnvironment();
  const totpSecret = String.fromEnvironment('ODOO_LIVE_TOTP_SECRET');
  final skip = server == null
      ? 'no live server: pass --dart-define=ODOO_LIVE_URL/DB/LOGIN/PASSWORD'
      : null;

  setUp(() {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ConnectivityService.instance = _Connectivity();
    _mockSecureStorage();
    OdooVersion.reset();
    OdooSessionManager.resetForTesting();
  });

  test('a password login succeeds and records the server version', () async {
    final ok = await OdooSessionManager.loginAndSaveSession(
      serverUrl: server!.url,
      database: server.database,
      userLogin: server.login,
      password: server.password,
    );
    expect(ok, isTrue);

    final session = await OdooSessionManager.getCurrentSession();
    expect(session, isNotNull);
    expect(session!.userId, greaterThan(0));
    // Whatever the server calls itself — `19.0+e`, `19.5a1+e` — has to parse.
    expect(
      OdooVersion.parseRelease(session.odooSession.serverVersion),
      isNotNull,
      reason: session.odooSession.serverVersion,
    );
  }, skip: skip);

  test('the module gate passes, and an internal user is not a portal user',
      () async {
    await OdooSessionManager.loginAndSaveSession(
      serverUrl: server!.url,
      database: server.database,
      userLogin: server.login,
      password: server.password,
    );
    final access = RentalAccessService();
    expect(await access.isRentalModuleInstalled(), isTrue);
    expect(await access.isPortalUser(), isFalse);
  }, skip: skip);

  test('a portal user is recognised and refused', () async {
    final ok = await OdooSessionManager.loginAndSaveSession(
      serverUrl: server!.url,
      database: server.database,
      userLogin: 'portal',
      password: server.password,
    );
    expect(ok, isTrue);
    expect(await RentalAccessService().isPortalUser(), isTrue);
  }, skip: skip);

  test('a wrong password is refused', () async {
    expect(
      () => OdooSessionManager.authenticate(
        serverUrl: server!.url,
        database: server.database,
        username: server.login,
        password: 'definitely-not-the-password',
      ),
      throwsA(anything),
    );
  }, skip: skip);

  final twoFactorSkip = skip ??
      (totpSecret.isEmpty
          ? 'pass --dart-define=ODOO_LIVE_TOTP_SECRET for the 2FA user'
          : null);

  group('two-factor login over HTTP', () {
    test('the handshake finds the code screen and a correct code signs in',
        () async {
      final client = OdooTotpHttpClient(
        serverUrl: server!.url,
        database: server.database,
      );
      addTearDown(client.close);

      final handshake = await client.begin(
        login: 'totpuser',
        password: server.password,
      );
      expect(handshake.outcome, TotpHandshakeOutcome.codeRequired);

      final submission = await client.submitCode(_totp(totpSecret));
      expect(submission.outcome, TotpSubmitOutcome.authenticated,
          reason: submission.message);
      expect(submission.sessionId, isNotEmpty);

      // The session it hands back is a real, signed-in one.
      final http = HttpClient();
      final request = await http.postUrl(
        Uri.parse('${server.url}/web/session/get_session_info'),
      );
      request.headers
        ..contentType = ContentType.json
        ..add('Cookie', 'session_id=${submission.sessionId}');
      request.write(jsonEncode({'jsonrpc': '2.0', 'method': 'call', 'params': {}}));
      final body = await (await request.close()).transform(utf8.decoder).join();
      http.close();
      final info = jsonDecode(body)['result'] as Map;
      expect(info['uid'], isA<int>());
      expect(info['username'], 'totpuser');
    });

    test('a wrong code is rejected, not mistaken for a lost handshake',
        () async {
      final client = OdooTotpHttpClient(
        serverUrl: server!.url,
        database: server.database,
      );
      addTearDown(client.close);

      await client.begin(login: 'totpuser', password: server.password);
      // A code from far outside the server's tolerance window.
      final wrong = _totp(totpSecret, stepOffset: 40);
      final submission = await client.submitCode(wrong);
      expect(submission.outcome, TotpSubmitOutcome.codeRejected);
      expect(submission.message, isNotEmpty);
    });

    test('a wrong password is reported as such', () async {
      final client = OdooTotpHttpClient(
        serverUrl: server!.url,
        database: server.database,
      );
      addTearDown(client.close);

      final handshake = await client.begin(
        login: 'totpuser',
        password: 'definitely-not-the-password',
      );
      expect(handshake.outcome, TotpHandshakeOutcome.credentialsRejected);
    });
  }, skip: twoFactorSkip);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_odoo_server.dart';

AppSessionData _previousSession() => AppSessionData(
  odooSession: OdooSession(
    id: 'previous',
    userId: 99,
    partnerId: 1,
    companyId: 1,
    allowedCompanies: const [],
    userLogin: 'previous',
    userName: 'Previous User',
    userLang: 'en_US',
    userTz: 'UTC',
    isSystem: false,
    dbName: 'other',
    serverVersion: '17',
  ),
  password: 'secret',
  serverUrl: 'https://other.example.com',
  database: 'other',
);

void main() {
  late FakeOdooServer odoo;
  late ConnectivityService realConnectivity;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    realConnectivity = ConnectivityService.instance;
    ConnectivityService.instance = FakeConnectivity();
    OdooSessionManager.resetForTesting();
    // As every sign-in path does: nothing may reach the device before the
    // account has passed its checks.
    OdooSessionManager.beginProvisionalSession();
    odoo = FakeOdooServer();
    await odoo.start();
  });

  tearDown(() async {
    OdooSessionManager.resetForTesting();
    ConnectivityService.instance = realConnectivity;
    await odoo.stop();
  });

  Future<bool> passwordLogin() => OdooSessionManager.loginAndSaveSession(
    serverUrl: odoo.url,
    database: 'demo',
    userLogin: 'admin',
    password: 'pw',
  );

  Future<AppSessionData?> addAccount() => OdooSessionManager.authenticate(
    serverUrl: odoo.url,
    database: 'demo',
    username: 'admin',
    password: 'pw',
  );

  Future<bool> savedSessionLogin() => OdooSessionManager.loginAndSaveSession(
    serverUrl: odoo.url,
    database: 'demo',
    userLogin: 'admin',
    password: 'pw',
    sessionId: 'abc123',
  );

  Future<void> expectNothingKept() async {
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  }

  group('password sign-in (loginAndSaveSession)', () {
    test('an expired database is refused before anything is cached or saved',
        () async {
      odoo.expirationDate = '2000-01-01 00:00:00';

      await expectLater(passwordLogin(), throwsA(isA<DatabaseExpiredException>()));

      expect(OdooSessionManager.hasSession, isFalse);
      await expectNothingKept();
      // Asked once and never retried; the companies were never even read.
      expect(odoo.paths, [
        '/web/session/authenticate',
        '/web/session/get_session_info',
      ]);
    });

    test('a database that has not expired signs in as before', () async {
      odoo.expirationDate = '2999-01-01 00:00:00';

      expect(await passwordLogin(), isTrue);

      expect(OdooSessionManager.currentUid, 2);
      // Still provisional: the check does not itself write anything.
      await expectNothingKept();
    });

    test('Community, which sends no expiration_date, signs in', () async {
      odoo.expirationDate = null;

      expect(await passwordLogin(), isTrue);
    });

    test('lets the user in when the date cannot be read', () async {
      odoo.sessionInfoBroken = true;
      odoo.parameterValue = null;

      expect(await passwordLogin(), isTrue);
    });

    test('reads the parameter when get_session_info itself fails', () async {
      odoo.sessionInfoBroken = true;
      odoo.parameterValue = '2000-01-01';

      await expectLater(passwordLogin(), throwsA(isA<DatabaseExpiredException>()));
      expect(OdooSessionManager.hasSession, isFalse);
    });

    test('a refused password still comes back as a plain failure', () async {
      odoo.authenticateError = 'Access Denied';

      expect(await passwordLogin(), isFalse);
      expect(odoo.count('/web/session/get_session_info'), 0);
    });

    test('a wrong database name still comes back as a plain failure', () async {
      odoo.authenticateError = 'invalid database';

      expect(await passwordLogin(), isFalse);
    });
  });

  group('add account (authenticate)', () {
    test('an expired database leaves the active account untouched', () async {
      OdooSessionManager.setSessionForTesting(_previousSession());
      odoo.expirationDate = '2000-01-01 00:00:00';

      await expectLater(addAccount(), throwsA(isA<DatabaseExpiredException>()));

      // The cached session was never pointed at the refused account.
      expect(OdooSessionManager.currentUid, 99);
      await expectNothingKept();
      expect(odoo.count('/web/session/authenticate'), 1);
    });

    test('a database that has not expired becomes the active account', () async {
      OdooSessionManager.setSessionForTesting(_previousSession());
      odoo.expirationDate = '2999-01-01 00:00:00';

      final session = await addAccount();

      expect(session?.userId, 2);
      expect(OdooSessionManager.currentUid, 2);
    });
  });

  group('restoring a saved session (loginAndSaveSession with a session id)',
      () {
    test('an expired database is refused from the answer already in hand',
        () async {
      OdooSessionManager.setSessionForTesting(_previousSession());
      odoo.expirationDate = '2000-01-01 00:00:00';

      await expectLater(savedSessionLogin(), throwsA(isA<DatabaseExpiredException>()));

      // One request — the liveness probe itself — and no second call for the
      // date; the previous account is still the active one.
      expect(odoo.paths, ['/web/session/get_session_info']);
      expect(OdooSessionManager.currentUid, 99);
      await expectNothingKept();
    });

    test('a live session on a database that has not expired is restored',
        () async {
      odoo.expirationDate = '2999-01-01 00:00:00';

      expect(await savedSessionLogin(), isTrue);
      expect(OdooSessionManager.currentUid, 2);
    });
  });

  group('error classification', () {
    test('the exception maps to the expired message, not a wrong database',
        () {
      expect(
        OdooSessionManager.formatError(const DatabaseExpiredException()),
        DatabaseExpiredException.message,
      );
      expect(
        OdooSessionManager.formatError(const DatabaseExpiredException()),
        isNot(contains('not available')),
      );
    });

    test('ordinary errors classify as before', () {
      expect(
        OdooSessionManager.formatError(Exception('Access Denied')),
        'Incorrect username or password. Please check your login credentials.',
      );
      expect(
        OdooSessionManager.formatError(Exception('database "x" does not exist')),
        'Selected database is not available. Please choose a different '
        'database.',
      );
      expect(
        OdooSessionManager.formatError(Exception('invalid database')),
        'Login failed. Please check your credentials and server settings.',
      );
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/session_service.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:mobo_rental/app_entry.dart';
import 'package:mobo_rental/features/login/pages/server_setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_odoo_server.dart';

/// The app-start gate: a user who is already signed in, on a database that has
/// since expired.
void main() {
  final message = DatabaseExpiredException.message;

  late FakeOdooServer odoo;
  late ConnectivityService realConnectivity;
  late Map<String, String> secureStore;

  /// What a signed-in device holds: the current session in prefs and its
  /// password in secure storage, plus a second saved account.
  Future<void> signedInDevice() async {
    SharedPreferences.setMockInitialValues({
      'isLoggedIn': true,
      'sessionId': 'abc123',
      'userLogin': 'admin',
      'database': 'demo',
      'serverUrl': odoo.url,
      'userId': 2,
      'userName': 'Administrator',
      'serverVersion': '17.0',
      'passwords_migrated': true,
      'stored_accounts': [
        jsonEncode({
          'id': '77',
          'userId': '77',
          'userName': 'Other User',
          'serverUrl': 'https://other.example.com',
          'database': 'other',
        }),
      ],
    });
    secureStore['password_admin_demo'] = 'pw';
    secureStore['password_77_other'] = 'other-password';
  }

  setUp(() async {
    HttpOverrides.global = null;
    secureStore = mockSecureStorage();
    realConnectivity = ConnectivityService.instance;
    ConnectivityService.instance = FakeConnectivity();
    OdooSessionManager.resetForTesting();
    odoo = FakeOdooServer();
    await odoo.start();
  });

  tearDown(() async {
    OdooSessionManager.resetForTesting();
    ConnectivityService.instance = realConnectivity;
    await odoo.stop();
  });

  testWidgets('an expired database signs the current account out and lands on '
      'the URL screen with the message', (tester) async {
    odoo.expirationDate = '2000-01-01 00:00:00';
    await signedInDevice();

    await tester.pumpWidget(MaterialApp(home: const AppEntry()));
    await settleReal(
      tester,
      () => find.byType(ServerSetupScreen).evaluate().isNotEmpty,
    );

    expect(find.byType(ServerSetupScreen), findsOneWidget);
    expect(find.text(message), findsOneWidget);

    // Signed out: nothing is left to resume.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('isLoggedIn'), isNull);
    expect(prefs.getString('sessionId'), isNull);
    expect(OdooSessionManager.hasSession, isFalse);
    expect(SessionService.instance.currentSession, isNull);

    // Only that account: this was the current account's sign-out, not the one
    // that wipes every saved account and the whole secure store.
    expect(secureStore['password_77_other'], 'other-password');

    // Judged on the session info the gate already fetched — before, and
    // instead of, the module and access probes.
    expect(odoo.kwModels, isNot(contains('ir.module.module')));
    expect(odoo.portalChecks, 0);
    expect(odoo.count('/web/session/get_session_info'), 1);

    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('a database that has not expired still gets the module check, '
      'without the expiry message', (tester) async {
    odoo.expirationDate = '2999-01-01 00:00:00';
    odoo.moduleCount = 0;
    await signedInDevice();
    // The service is initialised once per process, so the account the first
    // test signed out has to be put back by hand.
    SessionService.instance.updateSession((await AppSessionData.fromPrefs())!);

    await tester.pumpWidget(MaterialApp(home: const AppEntry()));
    await settleReal(
      tester,
      () => find.text('Module Missing').evaluate().isNotEmpty,
    );

    expect(find.text('Module Missing'), findsOneWidget);
    expect(find.text(message), findsNothing);
    expect(odoo.kwModels, contains('ir.module.module'));

    await tester.pump(const Duration(minutes: 2));
  });
}

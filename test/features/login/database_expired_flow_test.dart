import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/session_service.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:mobo_rental/features/login/pages/credentials_screen.dart';
import 'package:mobo_rental/features/login/pages/server_setup_screen.dart';
import 'package:mobo_rental/features/login/pages/two_factor_authentication.dart';
import 'package:mobo_rental/features/login/providers/login_provider.dart';
import 'package:mobo_rental/features/profile/widgets/switch_account_widget.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_odoo_server.dart';

/// A [LoginProvider] with no network behind its database list, so the URL
/// screen can be driven to "Next" without a server.
class _OfflineLoginProvider extends LoginProvider {
  @override
  Future<void> fetchDatabaseList() async {}
}

/// A 1x1 PNG.
const _pixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==';

/// The refusal end to end: the real screens, the real [LoginProvider] and
/// session manager, talking over a socket to a fake Odoo whose database has
/// expired.
void main() {
  final message = DatabaseExpiredException.message;
  const expired = '2000-01-01 00:00:00';

  late FakeOdooServer odoo;
  late ConnectivityService realConnectivity;
  late Map<String, String> secureStore;

  setUp(() async {
    // flutter_test answers every HTTP request with a 400 unless told not to.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    secureStore = mockSecureStorage();
    realConnectivity = ConnectivityService.instance;
    ConnectivityService.instance = FakeConnectivity();
    OdooSessionManager.resetForTesting();
    SessionService.instance.clearSession();
    SessionService.instance.storedAccounts.clear();
    odoo = FakeOdooServer();
    await odoo.start();
    odoo.expirationDate = expired;
  });

  tearDown(() async {
    OdooSessionManager.resetForTesting();
    ConnectivityService.instance = realConnectivity;
    await odoo.stop();
  });

  final settle = settleReal;

  /// A widget test that, once its body is done, lets the fake clock run past
  /// the idle timers `dart:io` leaves on its keep-alive connections — they are
  /// created on that clock, and a test may not end with one pending.
  void flowTest(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      await body(tester);
      await tester.pump(const Duration(minutes: 2));
    });
  }

  bool gone(Type type) => find.byType(type).evaluate().isEmpty;
  bool shown(Finder finder) => finder.evaluate().isNotEmpty;

  Future<void> pumpUrlScreen(
    WidgetTester tester, {
    bool addingAccount = false,
  }) async {
    final provider = _OfflineLoginProvider()
      ..setUrlFromFullUrl(odoo.url)
      ..database = 'demo'
      ..urlCheck = true
      ..dropdownItems = ['demo'];

    await tester.pumpWidget(
      MaterialApp(
        home: ServerSetupScreen(
          provider: provider,
          isAddingAccount: addingAccount,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goToCredentials(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(ElevatedButton, 'Next'));
    await tester.pumpAndSettle();
    expect(find.byType(CredentialsScreen), findsOneWidget);
  }

  Future<void> submitCredentials(
    WidgetTester tester, {
    String button = 'Sign In',
  }) async {
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'admin');
    await tester.enterText(fields.at(1), 'pw');
    await tester.tap(find.widgetWithText(ElevatedButton, button));
    await tester.pump();
  }

  Future<void> submitCode(WidgetTester tester) async {
    await settle(tester, () => shown(find.byType(TotpPage)));
    await tester.enterText(find.byType(TextFormField), '123456');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Authenticate'));
    await tester.pump();
  }

  Future<void> expectNothingSaved() async {
    expect(OdooSessionManager.hasSession, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  }

  group('password sign-in', () {
    flowTest('goes back to the URL screen, which shows the message', (
      tester,
    ) async {
      await pumpUrlScreen(tester);
      await goToCredentials(tester);

      await submitCredentials(tester);
      await settle(tester, () => gone(CredentialsScreen));

      expect(find.byType(CredentialsScreen), findsNothing);
      expect(find.byType(ServerSetupScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      await expectNothingSaved();
      // The companies were never read: the check came first.
      expect(odoo.kwModels, isEmpty);
    });

    flowTest('is cleared when the user changes the server again', (
      tester,
    ) async {
      await pumpUrlScreen(tester);
      await goToCredentials(tester);
      await submitCredentials(tester);
      await settle(tester, () => gone(CredentialsScreen));
      expect(find.text(message), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'other.example.com',
      );
      await tester.pumpAndSettle();

      expect(find.text(message), findsNothing);
    });

    flowTest('backing out of the credentials screen clears a shown notice', (
      tester,
    ) async {
      await pumpUrlScreen(tester);
      await goToCredentials(tester);
      await submitCredentials(tester);
      await settle(tester, () => gone(CredentialsScreen));
      expect(find.text(message), findsOneWidget);

      // Next, then back: nothing was handed to this screen this time.
      await goToCredentials(tester);
      Navigator.of(tester.element(find.byType(CredentialsScreen))).pop();
      await tester.pumpAndSettle();

      expect(find.text(message), findsNothing);
    });

    flowTest('with two-factor on, the OTP page closes and the message '
        'lands on the URL screen', (tester) async {
      odoo.twoFactor = true;
      await pumpUrlScreen(tester);
      await goToCredentials(tester);
      await submitCredentials(tester);

      await submitCode(tester);
      await settle(tester, () => gone(CredentialsScreen) && gone(TotpPage));

      expect(find.byType(TotpPage), findsNothing);
      expect(find.byType(CredentialsScreen), findsNothing);
      expect(find.byType(ServerSetupScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      await expectNothingSaved();
      // The OTP page read the date from the session info it already had;
      // nothing asked the server for it a second time.
      expect(odoo.count('/web/session/get_session_info'), 1);
    });
  });

  group('add account', () {
    flowTest('goes back to the Add Account URL screen with the message', (
      tester,
    ) async {
      await pumpUrlScreen(tester, addingAccount: true);
      await goToCredentials(tester);

      await submitCredentials(tester, button: 'Add Account');
      await settle(tester, () => gone(CredentialsScreen));

      expect(find.byType(ServerSetupScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      await expectNothingSaved();
      expect(SessionService.instance.storedAccounts, isEmpty);
    });

    flowTest('with two-factor on, the OTP page closes and the message '
        'lands on the URL screen', (tester) async {
      odoo.twoFactor = true;
      await pumpUrlScreen(tester, addingAccount: true);
      await goToCredentials(tester);
      await submitCredentials(tester, button: 'Add Account');

      await submitCode(tester);
      await settle(tester, () => gone(CredentialsScreen) && gone(TotpPage));

      expect(find.byType(ServerSetupScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      await expectNothingSaved();
    });
  });

  group('credentials screen with no URL screen beneath it', () {
    flowTest('shows the message inline when opened from elsewhere', (
      tester,
    ) async {
      // As when a saved account's password is re-entered from the switcher.
      await tester.pumpWidget(
        MaterialApp(
          home: CredentialsScreen(url: odoo.url, database: 'demo'),
        ),
      );
      await tester.pumpAndSettle();

      await submitCredentials(tester);
      await settle(tester, () => shown(find.text(message)));

      expect(find.byType(CredentialsScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    });

    flowTest('shows it inline even when told it came from the URL screen '
        'but nothing is beneath it', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CredentialsScreen(
            url: odoo.url,
            database: 'demo',
            fromServerSetup: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await submitCredentials(tester);
      await settle(tester, () => shown(find.text(message)));

      expect(find.byType(CredentialsScreen), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    });
  });

  group('switch account', () {
    AppSessionData previousAccount() => AppSessionData(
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

    Future<void> pumpSwitcher(
      WidgetTester tester, {
      required Map<String, dynamic> account,
    }) async {
      final previous = previousAccount();
      OdooSessionManager.setSessionForTesting(previous);
      SessionService.instance.updateSession(previous);
      SessionService.instance.storedAccounts.add(account);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChangeNotifierProvider<SessionService>.value(
                value: SessionService.instance,
                child: const SwitchAccountWidget(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch Accounts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other User'));
      await tester.pump();
    }

    // The saved session id is kept in secure storage, not in the account map.
    Map<String, dynamic> storedAccount({String? sessionId}) {
      if (sessionId != null) secureStore['session_id_2_demo'] = sessionId;
      return {
        'id': '2',
        'userId': '2',
        'name': 'Other User',
        'userName': 'Other User',
        'username': 'admin',
        'email': 'admin',
        'url': odoo.url,
        'serverUrl': odoo.url,
        'database': 'demo',
        'isCurrent': false,
        // Inline, so the avatar never goes to the network cache.
        'imageBase64': _pixelPng,
      };
    }

    void expectStillSignedInAsPrevious() {
      expect(OdooSessionManager.currentUid, 99);
      expect(SessionService.instance.currentSession?.userId, 99);
    }

    flowTest('a saved session on an expired database shows a snackbar and '
        'keeps the previous account', (tester) async {
      await pumpSwitcher(tester, account: storedAccount(sessionId: 'abc123'));
      await settle(tester, () => shown(find.text(message)));

      expect(find.text(message), findsOneWidget);
      expect(find.text('Switching Account...'), findsNothing);
      expectStillSignedInAsPrevious();
      // Refused on the strength of the saved session alone: it did not fall
      // through to a password login.
      expect(odoo.count('/web/session/authenticate'), 0);
    });

    flowTest('a re-authentication on an expired database shows a snackbar '
        'and keeps the previous account', (tester) async {
      secureStore['password_2_demo'] = 'pw';
      await pumpSwitcher(tester, account: storedAccount());
      await settle(tester, () => shown(find.text(message)));

      expect(find.text(message), findsOneWidget);
      expectStillSignedInAsPrevious();
      expect(odoo.count('/web/session/authenticate'), 1);
    });

    flowTest('with two-factor on, the OTP page closes and a snackbar '
        'follows', (tester) async {
      odoo.twoFactor = true;
      secureStore['password_2_demo'] = 'pw';
      await pumpSwitcher(tester, account: storedAccount());

      await submitCode(tester);
      await settle(tester, () => shown(find.text(message)));

      expect(find.byType(TotpPage), findsNothing);
      expect(find.text(message), findsOneWidget);
      expectStillSignedInAsPrevious();
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/rental_access_service.dart';
import 'package:mobo_rental/Core/services/session_service.dart';
import 'package:mobo_rental/features/login/pages/credentials_screen.dart';
import 'package:mobo_rental/features/login/pages/server_setup_screen.dart';
import 'package:mobo_rental/features/login/providers/login_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_odoo_server.dart';

/// A [LoginProvider] with no network behind its database list, so the URL
/// screen can be driven to "Next" without a server.
class _OfflineLoginProvider extends LoginProvider {
  @override
  Future<void> fetchDatabaseList() async {}
}

/// An Odoo that knows one user: uid 7, in company 3 only, a portal user or not
/// as the test says. Like Odoo, it refuses a read whose context names a company
/// the user does not belong to.
class _Odoo {
  late HttpServer _server;

  /// Whether `res.users.share` reads back true.
  bool portal = true;

  /// The context each `call_kw` arrived with, in order.
  final List<Map> contexts = [];

  String get url => 'http://127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      final body = raw.isNotEmpty ? jsonDecode(raw) : null;
      final response = request.response..headers.contentType = ContentType.json;

      void reply(Object? result) => response.write(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': result}),
      );
      void replyError(String message) => response.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'error': {
            'code': 200,
            'message': 'Odoo Server Error',
            'data': {'message': message},
          },
        }),
      );

      const info = {
        'uid': 7,
        'partner_id': 9,
        'company_id': 3,
        'username': 'portal',
        'name': 'Portal',
        'is_system': false,
        'db': 'demo',
        'user_context': {'lang': 'en_US', 'tz': 'UTC'},
        'server_version': '17.0',
        'server_version_info': [17, 0, 0, 'final', 0, ''],
      };

      switch (request.uri.path) {
        case '/web/session/authenticate':
          response.headers.add('set-cookie', 'session_id=abc; Path=/');
          reply(info);
        case '/web/session/get_session_info':
          reply(info);
        case '/web/dataset/call_kw':
          final params = body['params'] as Map;
          final ctx = ((params['kwargs'] as Map)['context'] as Map?) ?? {};
          contexts.add(ctx);
          final ids = ((ctx['allowed_company_ids'] as List?) ?? []).cast<int>();
          if (params['method'] == 'get_param') {
            replyError('no such parameter');
          } else if (ids.any((id) => id != 3)) {
            replyError('Access to unauthorized or invalid companies.');
          } else if (params['model'] == 'ir.module.module') {
            reply(1);
          } else {
            reply([
              {'id': 7, 'share': portal},
            ]);
          }
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

void main() {
  late _Odoo odoo;
  late ConnectivityService realConnectivity;

  setUp(() async {
    // flutter_test answers every HTTP request with a 400 unless told not to.
    HttpOverrides.global = null;
    // What the previously signed-in account left behind: its own companies,
    // none of which the account being added belongs to.
    SharedPreferences.setMockInitialValues({
      'selected_company_id': 1,
      'selected_allowed_company_ids': ['1', '2'],
    });
    mockSecureStorage();
    realConnectivity = ConnectivityService.instance;
    ConnectivityService.instance = FakeConnectivity();
    OdooSessionManager.resetForTesting();
    SessionService.instance.clearSession();
    SessionService.instance.storedAccounts.clear();
    odoo = _Odoo();
    await odoo.start();
  });

  tearDown(() async {
    await OdooSessionManager.discardProvisionalSession(null);
    OdooSessionManager.resetForTesting();
    ConnectivityService.instance = realConnectivity;
    await odoo.stop();
  });

  /// Signs the candidate account in the way add-account does: held in memory,
  /// nothing written, before any check is made.
  Future<void> signInProvisionally() async {
    OdooSessionManager.beginProvisionalSession();
    await OdooSessionManager.authenticate(
      serverUrl: odoo.url,
      database: 'demo',
      username: 'portal',
      password: 'pw',
    );
  }

  group('the portal check while adding an account', () {
    test('finds a portal user even with another account\'s companies saved', () async {
      await signInProvisionally();

      expect(await RentalAccessService().isPortalUser(), isTrue);
    });

    test('does not mistake an internal user for a portal one', () async {
      odoo.portal = false;
      await signInProvisionally();

      expect(await RentalAccessService().isPortalUser(), isFalse);
    });
  });

  group('Add Account with a portal user', () {
    testWidgets('shows Access Denied, saves nothing, and goes back', (
      tester,
    ) async {
      final provider = _OfflineLoginProvider()
        ..setUrlFromFullUrl(odoo.url)
        ..database = 'demo'
        ..urlCheck = true
        ..dropdownItems = ['demo'];
      await tester.pumpWidget(
        MaterialApp(
          // The Android ink splash loads a shader the test engine cannot always
          // decode; ink is not what is under test.
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: ServerSetupScreen(provider: provider, isAddingAccount: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Next'));
      await tester.pumpAndSettle();
      expect(find.byType(CredentialsScreen), findsOneWidget);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'portal');
      await tester.enterText(fields.at(1), 'pw');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Add Account'));
      await tester.pump();
      await settleReal(
        tester,
        () => find.text('Access Denied').evaluate().isNotEmpty,
      );

      expect(find.text('Access Denied'), findsOneWidget);
      expect(find.text(RentalAccessService.portalUserMessage), findsWidgets);
      expect(OdooSessionManager.hasSession, isFalse, reason: 'nothing kept');
      expect(SessionService.instance.storedAccounts, isEmpty);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('Access Denied'), findsNothing);
      expect(find.byType(CredentialsScreen), findsNothing);
      expect(find.byType(ServerSetupScreen), findsOneWidget);

      // dart:io leaves idle timers on its keep-alive connections.
      await tester.pump(const Duration(minutes: 2));
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';

/// Connectivity without the platform channels, so the real session manager
/// can be driven against a server on localhost.
class FakeConnectivity extends Fake implements ConnectivityService {
  @override
  void startMonitoring() {}

  @override
  Future<void> ensureInternetOrThrow() async {}

  @override
  Future<void> ensureServerReachable(String serverUrl) async {}

  @override
  void setCurrentServerUrl(String? serverUrl) {}
}

/// Lets real socket I/O make progress — which a widget test's fake clock never
/// does by itself — until [done], pumping between waits so the UI reacts.
Future<void> settleReal(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  await tester.pumpAndSettle();
}

/// Answers the secure-storage platform channel from memory, so code that
/// stores or reads a password can run in a test.
Map<String, String> mockSecureStorage() {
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
  return store;
}

/// Just enough of an Odoo server for the sign-in calls this app makes —
/// password login, the HTTP two-factor login, session info and the module
/// probe — with `expiration_date` under the test's control.
class FakeOdooServer {
  late HttpServer _server;

  /// What `/web/session/get_session_info` reports as `expiration_date`.
  /// Null leaves the key out, as Community does.
  Object? expirationDate;

  /// `/web/session/get_session_info` answers with an HTML error page.
  bool sessionInfoBroken = false;

  /// What `ir.config_parameter.get_param` answers; null makes it fail.
  String? parameterValue;

  /// `/web/session/authenticate` refuses the login with this Odoo error.
  String? authenticateError;

  /// The account has two-factor on: `authenticate` hands back no uid, which
  /// is what makes the app open its OTP page.
  bool twoFactor = false;

  /// How many `sale_renting` modules the module probe finds.
  int moduleCount = 1;

  /// Every request path, in order.
  final List<String> paths = [];

  /// The `model` of every `/web/dataset/call_kw` request, in order.
  final List<String> kwModels = [];

  /// How many times the portal-user check (`res.users.share`) was asked.
  int portalChecks = 0;

  String get url => 'http://127.0.0.1:${_server.port}';

  int count(String path) => paths.where((p) => p == path).length;

  Map<String, Object?> _sessionInfo({required bool withExpiry}) => {
    'uid': 2,
    'partner_id': 3,
    'company_id': 1,
    'username': 'admin',
    'name': 'Administrator',
    'is_system': true,
    'db': 'demo',
    'user_context': {'lang': 'en_US', 'tz': 'UTC'},
    'server_version': '17.0',
    'server_version_info': [17, 0, 0, 'final', 0, ''],
    if (withExpiry && expirationDate != null) 'expiration_date': expirationDate,
  };

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      final isJson = request.headers.contentType?.mimeType == 'application/json';
      final body = isJson && raw.isNotEmpty ? jsonDecode(raw) : null;
      final path = request.uri.path;
      paths.add(path);

      final response = request.response;

      void reply(Object? result) {
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': result}),
        );
      }

      void replyError(String message) {
        response.headers.contentType = ContentType.json;
        response.write(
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
      }

      void redirect(String location, {String? sessionCookie}) {
        response.statusCode = HttpStatus.seeOther;
        response.headers.set(HttpHeaders.locationHeader, location);
        if (sessionCookie != null) {
          response.headers.add('set-cookie', 'session_id=$sessionCookie; Path=/');
        }
      }

      switch (path) {
        case '/web/session/authenticate':
          if (authenticateError != null) {
            replyError(authenticateError!);
          } else if (twoFactor) {
            // Odoo gives a user with two-factor on no uid, and odoo_rpc then
            // fails casting it — the failure the app reads as "ask for a code".
            reply({..._sessionInfo(withExpiry: false), 'uid': null});
          } else {
            response.headers.add('set-cookie', 'session_id=abc123; Path=/');
            // odoo_rpc keeps only the keys it knows, so what this carries is
            // beside the point — the expiry has to be asked for separately.
            reply(_sessionInfo(withExpiry: false));
          }
        case '/web/session/get_session_info':
          if (sessionInfoBroken) {
            response.statusCode = 500;
            response.headers.contentType = ContentType.html;
            response.write('<html>boom</html>');
          } else {
            reply(_sessionInfo(withExpiry: true));
          }
        case '/web/dataset/call_kw':
          final params = body['params'] as Map;
          kwModels.add(params['model'] as String);
          if (params['method'] == 'get_param') {
            if (parameterValue == null) {
              replyError('no such parameter');
            } else {
              reply(parameterValue);
            }
          } else if (params['model'] == 'ir.module.module') {
            reply(moduleCount);
          } else if (params['model'] == 'res.users' &&
              (params['args'] as List).last.toString().contains('share')) {
            portalChecks++;
            reply([
              {'id': 2, 'share': false},
            ]);
          } else {
            reply([
              {
                'company_id': [1, 'Company'],
                'company_ids': [1],
              },
            ]);
          }
        // The HTTP two-factor login: form page, password, then the code.
        case '/web/login':
          if (request.method == 'GET') {
            response.headers.contentType = ContentType.html;
            response.write(
              '<form method="post">'
              '<input type="hidden" name="csrf_token" value="tok"/>'
              '<input name="login"/><input name="password"/></form>',
            );
          } else {
            redirect('/web/login/totp', sessionCookie: 'partial');
          }
        case '/web/login/totp':
          redirect('/web', sessionCookie: 'abc123');
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

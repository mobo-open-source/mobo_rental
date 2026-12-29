import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/secure_storage_service.dart';
import 'package:mobo_rental/Core/services/session_service.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_odoo_server.dart';

/// A session Odoo has ended must stay ended in the app.
///
/// Odoo's Preferences → Devices → Log out deletes the device's session, and a
/// new `db_name` makes the server drop sessions of the old database. The app
/// used to answer the resulting failure by signing in again with the saved
/// password, so the browser was logged out and the app carried on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const url = 'https://odoo.example.com';
  final service = SessionService.instance;
  late ConnectivityService realConnectivity;
  late Map<String, String> secure;
  late _Server server;
  late int endedCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    secure = mockSecureStorage();
    realConnectivity = ConnectivityService.instance;
    ConnectivityService.instance = FakeConnectivity();
    OdooSessionManager.resetForTesting();
    server = _Server();
    endedCalls = 0;
    OdooSessionManager.onSessionEnded = () async => endedCalls++;
  });

  tearDown(() {
    OdooSessionManager.resetForTesting();
    ConnectivityService.instance = realConnectivity;
    service.storedAccounts.clear();
    service.clearSession();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          null,
        );
  });

  Future<T> online<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => MockClient(server.handle));

  /// Signed in as user 7 on `prod` under `old-sid`, with a second account
  /// saved, the way `SessionService.initialize()` wires the two together. A
  /// password is saved for both, so a quiet re-login would be possible. It
  /// must not happen.
  Future<void> login() async {
    final session = _session();
    await session.saveToPrefs();
    OdooSessionManager.setSessionForTesting(session);
    OdooSessionManager.setClientForTesting(
      OdooClient(url, sessionId: session.odooSession),
    );
    OdooSessionManager.setSessionCallbacks(
      onSessionUpdated: service.updateSession,
      onSessionCleared: service.clearSession,
      onSessionRotated: service.adoptRotatedSession,
    );
    service.updateSession(session);
    service.storedAccounts
      ..clear()
      ..addAll([
        _storedAccount(userId: '7', database: 'prod'),
        _storedAccount(userId: '9', database: 'other'),
      ]);
    secure[SecureStorageService.accountSessionKey('7', 'prod')] = 'old-sid';
    secure[SecureStorageService.accountSessionKey('9', 'other')] = 'other-sid';
    secure['password_9_other'] = 'secret';
  }

  Future<dynamic> readUser() => OdooSessionManager.safeCallKwWithoutCompany({
    'model': 'res.users',
    'method': 'read',
    'args': [
      [7],
      ['id'],
    ],
    'kwargs': {},
  });

  group('a call on a session the server ended', () {
    test('signs out, and never signs in again by password', () {
      return online(() async {
        await login();
        server.callKw = _Answer.sessionExpired;
        server.sessionInfo = _Answer.sessionExpired;

        await expectLater(readUser(), throwsA(isA<SessionEndedException>()));

        expect(endedCalls, 1);
        expect(server.paths, contains('/web/session/get_session_info'));
        expect(server.paths, isNot(contains('/web/session/authenticate')));
      });
    });

    test('a 404 page once db_name moved the server is an ended session', () {
      return online(() async {
        await login();
        server.callKw = _Answer.notFoundPage;
        server.sessionInfo = _Answer.notFoundPage;

        await expectLater(readUser(), throwsA(isA<SessionEndedException>()));
        expect(endedCalls, 1);
        expect(server.paths, isNot(contains('/web/session/authenticate')));
      });
    });

    test('a 404 page while the database server is down keeps the user in', () {
      return online(() async {
        await login();
        server.callKw = _Answer.notFoundPage;
        server.sessionInfo = _Answer.notFoundPage;
        server.healthy = false;

        await expectLater(
          readUser(),
          throwsA(isA<ServerUnreachableException>()),
        );
        expect(endedCalls, 0);
      });
    });

    test('concurrent failures ask the server once and sign out once', () {
      return online(() async {
        await login();
        server.callKw = _Answer.sessionExpired;
        server.sessionInfo = _Answer.sessionExpired;

        final calls = [readUser(), readUser(), readUser()];
        for (final call in calls) {
          await expectLater(call, throwsA(isA<SessionEndedException>()));
        }
        expect(endedCalls, 1);
        expect(
          server.paths.where((p) => p == '/web/session/get_session_info'),
          hasLength(1),
        );
      });
    });

    test('withoutEndingSession reports it without signing out', () {
      return online(() async {
        await login();
        server.callKw = _Answer.sessionExpired;
        server.sessionInfo = _Answer.sessionExpired;

        await expectLater(
          OdooSessionManager.withoutEndingSession(readUser),
          throwsA(isA<SessionEndedException>()),
        );
        expect(endedCalls, 0);
      });
    });

    test('the sign-out keeps the other saved accounts and ends nothing', () {
      return online(() async {
        await login();

        await service.signOutEndedSession();
        await pumpEventQueue();

        expect(service.currentSession, isNull);
        expect(await OdooSessionManager.getCurrentSession(), isNull);
        expect(service.storedAccounts.map((a) => a['userId']), ['9']);
        expect(
          secure[SecureStorageService.accountSessionKey('9', 'other')],
          'other-sid',
        );
        expect(secure['password_9_other'], 'secret');
        expect(
          secure[SecureStorageService.accountSessionKey('7', 'prod')],
          isNull,
        );
        expect(server.destroyed, isEmpty);
      });
    });
  });

  group('a call that only looked like an ended session', () {
    test('retries once when the session still holds', () {
      return online(() async {
        await login();
        server.callKw = _Answer.htmlOnce;

        expect(await readUser(), [
          {'id': 7},
        ]);
        expect(endedCalls, 0);
        expect(server.paths, isNot(contains('/web/session/authenticate')));
      });
    });

    test('an unreachable server keeps the session', () {
      return online(() async {
        await login();
        server.callKw = _Answer.sessionExpired;
        server.sessionInfo = _Answer.unreachable;

        await expectLater(readUser(), throwsA(isA<SocketException>()));
        expect(endedCalls, 0);
        expect(await OdooSessionManager.getCurrentSession(), isNotNull);
        expect(await OdooSessionManager.liveSessionId(), 'old-sid');
      });
    });

    test('an ordinary server error is not a session problem', () {
      return online(() async {
        await login();
        server.callKw = _Answer.serverError;

        await expectLater(readUser(), throwsA(isA<OdooException>()));
        expect(server.paths, isNot(contains('/web/session/get_session_info')));
        expect(endedCalls, 0);
      });
    });
  });

  group('verifySession, for the app coming back to the foreground', () {
    test('signs out when the session was ended', () {
      return online(() async {
        await login();
        server.sessionInfo = _Answer.sessionExpired;

        await OdooSessionManager.verifySession();
        expect(endedCalls, 1);
      });
    });

    test('does nothing while the session holds', () {
      return online(() async {
        await login();

        await OdooSessionManager.verifySession();
        expect(endedCalls, 0);
      });
    });

    test('does nothing when the server cannot be reached', () {
      return online(() async {
        await login();
        server.sessionInfo = _Answer.unreachable;

        await OdooSessionManager.verifySession();
        expect(endedCalls, 0);
      });
    });

    test('does nothing when no one is signed in', () {
      return online(() async {
        await OdooSessionManager.verifySession();
        expect(server.paths, isEmpty);
        expect(endedCalls, 0);
      });
    });
  });

  group('logout ends the sessions in Odoo', () {
    test('the active one under the id Odoo rotated it to', () {
      return online(() async {
        await login();
        server.setCookie = 'session_id=new-sid; HttpOnly; Path=/';
        await readUser();
        server.setCookie = null;

        expect(secure[SecureStorageService.currentSessionKey], 'new-sid');
        expect(
          secure[SecureStorageService.accountSessionKey(7, 'prod')],
          'new-sid',
        );
        expect(service.currentSession!.sessionId, 'new-sid');

        await service.logout();
        await pumpEventQueue();

        expect(server.destroyed, contains('session_id=new-sid'));
        expect(server.destroyed, isNot(contains('session_id=old-sid')));
      });
    });

    test('and the saved accounts the logout forgets', () {
      return online(() async {
        await login();

        await service.logout();
        await pumpEventQueue();

        expect(
          server.destroyed,
          unorderedEquals(['session_id=old-sid', 'session_id=other-sid']),
        );
        expect(service.storedAccounts, isEmpty);
      });
    });

    test('a saved account removed from the switcher', () {
      return online(() async {
        await login();

        await service.removeStoredAccount(1, endServerSession: true);
        await pumpEventQueue();

        expect(service.storedAccounts.map((a) => a['userId']), ['7']);
        expect(server.destroyed, ['session_id=other-sid']);
      });
    });

    test('a server that does not answer does not hold up the logout', () {
      return online(() async {
        await login();
        server.destroy = _Answer.unreachable;

        await service.logout();

        expect(service.currentSession, isNull);
        expect(service.storedAccounts, isEmpty);
      });
    });
  });
}

enum _Answer {
  ok,
  sessionExpired,
  notFoundPage,
  htmlOnce,
  serverError,
  unreachable,
}

class _Server {
  _Answer callKw = _Answer.ok;
  _Answer sessionInfo = _Answer.ok;
  _Answer destroy = _Answer.ok;

  /// Whether `/web/health` says the server and its database are up.
  bool healthy = true;

  /// `Set-Cookie` header to attach to `call_kw` answers.
  String? setCookie;

  final paths = <String>[];

  /// `Cookie` header of every `/web/session/destroy` request.
  final destroyed = <String?>[];

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    paths.add(path);
    if (path == '/web/session/destroy') {
      destroyed.add(request.headers['Cookie']);
      return _answer(destroy, null);
    }
    if (path == '/web/session/get_session_info') {
      return _answer(sessionInfo, {'uid': 7, 'db': 'prod'});
    }
    if (path == '/web/health') {
      return healthy
          ? _json({'status': 'pass'})
          : http.Response('Database down', 500);
    }
    if (path.startsWith('/web/dataset/call_kw')) {
      final answer = callKw;
      if (answer == _Answer.htmlOnce) callKw = _Answer.ok;
      return _answer(answer, [
        {'id': 7},
      ], setCookie: setCookie);
    }
    return http.Response('not found', 404);
  }

  Future<http.Response> _answer(
    _Answer answer,
    Object? result, {
    String? setCookie,
  }) async {
    switch (answer) {
      case _Answer.ok:
        return _json({'result': result}, setCookie: setCookie);
      case _Answer.sessionExpired:
        return _json({
          'error': {'code': 100, 'message': 'Odoo Session Expired'},
        }, setCookie: 'session_id=anonymous-sid; HttpOnly; Path=/');
      case _Answer.notFoundPage:
        return http.Response(
          '<html><body>404 Not Found</body></html>',
          404,
          headers: {'content-type': 'text/html'},
        );
      case _Answer.htmlOnce:
        return http.Response(
          '<html><body>Login</body></html>',
          200,
          headers: {'content-type': 'text/html'},
        );
      case _Answer.serverError:
        return _json({
          'error': {
            'code': 200,
            'message': 'Odoo Server Error',
            'data': {'message': 'The rental period is not valid.'},
          },
        });
      case _Answer.unreachable:
        throw const SocketException('Connection refused');
    }
  }

  http.Response _json(Map<String, dynamic> body, {String? setCookie}) =>
      http.Response(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, ...body}),
        200,
        headers: {
          'content-type': 'application/json',
          if (setCookie != null) 'set-cookie': setCookie,
        },
      );
}

AppSessionData _session() => AppSessionData(
  odooSession: const OdooSession(
    id: 'old-sid',
    userId: 7,
    partnerId: 12,
    companyId: 1,
    allowedCompanies: [],
    userLogin: 'alice@example.com',
    userName: 'Alice',
    userLang: 'en_US',
    userTz: 'UTC',
    isSystem: false,
    dbName: 'prod',
    serverVersion: '19.0',
  ),
  password: 'secret',
  serverUrl: 'https://odoo.example.com',
  database: 'prod',
  expiresAt: DateTime.now().add(const Duration(hours: 24)),
);

/// Shaped like what `SessionService.storeAccount` writes: the session id is
/// kept in secure storage, not here.
Map<String, dynamic> _storedAccount({
  required String userId,
  required String database,
}) => {
  'id': userId,
  'userId': userId,
  'name': 'User $userId',
  'userName': 'User $userId',
  'username': 'user$userId@example.com',
  'email': 'user$userId@example.com',
  'url': 'https://odoo.example.com',
  'serverUrl': 'https://odoo.example.com',
  'database': database,
};

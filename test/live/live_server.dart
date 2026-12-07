import 'dart:io';

import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/odoo/odoo_schema.dart';
import 'package:mobo_rental/Core/odoo/odoo_version.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A real Odoo server the live tests talk to.
///
/// These tests are opt-in: they need a database with the Rental app installed,
/// so they only run when the server is described on the command line, e.g.
///
///     flutter test test/live \
///       --dart-define=ODOO_LIVE_URL=http://127.0.0.1:8099 \
///       --dart-define=ODOO_LIVE_DB=my_db \
///       --dart-define=ODOO_LIVE_LOGIN=admin \
///       --dart-define=ODOO_LIVE_PASSWORD=admin
///
/// Without those, [LiveServer.fromEnvironment] returns null and every live
/// test skips itself, so `flutter test` stays green on a machine with no Odoo.
class LiveServer {
  LiveServer({
    required this.url,
    required this.database,
    required this.login,
    required this.password,
  });

  final String url;
  final String database;
  final String login;
  final String password;

  late OdooClient client;
  late OdooSession session;

  /// The server named by `--dart-define`, or null when none was given.
  ///
  /// One server per run: to cover two Odoo versions, run the suite twice with
  /// different defines.
  static LiveServer? fromEnvironment() {
    const url = String.fromEnvironment('ODOO_LIVE_URL');
    const db = String.fromEnvironment('ODOO_LIVE_DB');
    const login = String.fromEnvironment('ODOO_LIVE_LOGIN');
    const password = String.fromEnvironment('ODOO_LIVE_PASSWORD');
    if (url.isEmpty || db.isEmpty || login.isEmpty || password.isEmpty) {
      return null;
    }
    return LiveServer(
      url: url,
      database: db,
      login: login,
      password: password,
    );
  }

  /// Signs in with the real `odoo_rpc` client and installs the result as the
  /// app's current session, exactly where `OdooSessionManager` would have put
  /// it after a login — so the code under test runs unmodified.
  Future<void> connect() async {
    // `flutter test` replaces the HTTP stack with one that answers 400 to
    // everything; the real network is needed here.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues(<String, Object>{});

    OdooVersion.reset();
    OdooSchema.reset();
    OdooSessionManager.resetForTesting();

    client = OdooClient(url);
    session = await client.authenticate(database, login, password);

    OdooSessionManager.setClientForTesting(client);
    OdooSessionManager.setSessionForTesting(
      AppSessionData(
        odooSession: session,
        password: password,
        serverUrl: url,
        database: database,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
  }

  /// A JSON-RPC call for the assertions that need to look at the server
  /// directly rather than through the code under test.
  ///
  /// Sent with the same company scoping the app uses, so a reference count
  /// here is a count of the same records the code under test can see.
  Future<dynamic> call(
    String model,
    String method, {
    List<dynamic> args = const [],
    Map<String, dynamic> kwargs = const {},
  }) {
    return OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': method,
      'args': args,
      'kwargs': kwargs,
    });
  }

  void close() => client.close();
}

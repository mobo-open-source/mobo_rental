import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/odoo/odoo_schema.dart';
import 'package:mobo_rental/Core/odoo/odoo_version.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One RPC the code under test made.
class RecordedCall {
  RecordedCall(this.model, this.method, this.args, this.kwargs);

  final String model;
  final String method;
  final List<dynamic> args;
  final Map<String, dynamic> kwargs;

  @override
  String toString() => '$model.$method($args, $kwargs)';
}

/// An Odoo client that answers from a script and remembers what it was asked.
///
/// Answers are keyed `model.method`. A handler returns the result, or throws to
/// simulate the server refusing the call — which is how a test models "this
/// release has no such method" or "this field does not exist".
class FakeOdoo extends Fake implements OdooClient {
  FakeOdoo({this.serverVersion = '17.0', this.db = 'test_db'});

  final String serverVersion;
  final String db;

  final List<RecordedCall> calls = [];
  final Map<String, dynamic Function(RecordedCall call)> handlers = {};

  OdooSession? _session;

  @override
  OdooSession? get sessionId => _session;

  /// Scripts the answer to `model.method`.
  void on(String key, dynamic Function(RecordedCall call) handler) {
    handlers[key] = handler;
  }

  Iterable<RecordedCall> callsTo(String key) =>
      calls.where((c) => '${c.model}.${c.method}' == key);

  @override
  Future<dynamic> callKw(dynamic params) async {
    final map = Map<String, dynamic>.from(params as Map);
    final call = RecordedCall(
      map['model'] as String,
      map['method'] as String,
      List<dynamic>.from(map['args'] as List? ?? const []),
      Map<String, dynamic>.from(map['kwargs'] as Map? ?? const {}),
    );
    calls.add(call);

    final handler = handlers['${call.model}.${call.method}'];
    if (handler == null) {
      throw StateError('FakeOdoo: no answer scripted for ${call.model}.${call.method}');
    }
    return handler(call);
  }

  /// Makes this the app's current client and session, as a login would have.
  ///
  /// Everything cached about the previous server — the resolved version, the
  /// probed schema — is dropped first, so tests cannot leak into one another.
  Future<void> install() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    OdooVersion.reset();
    OdooSchema.reset();
    OdooSessionManager.resetForTesting();

    _session = OdooSession(
      id: 'fake_session_id',
      userId: 7,
      partnerId: 1,
      companyId: 1,
      allowedCompanies: const [],
      userLogin: 'tester',
      userName: 'Tester',
      userLang: 'en_US',
      userTz: 'UTC',
      isSystem: false,
      dbName: db,
      serverVersion: serverVersion,
    );

    OdooSessionManager.setClientForTesting(this);
    OdooSessionManager.setSessionForTesting(
      AppSessionData(
        odooSession: _session!,
        password: 'secret',
        serverUrl: 'http://fake.example',
        database: db,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
  }
}

/// A `fields_get` answer for a model that defines exactly [present] among the
/// fields the caller asked about.
///
/// Odoo's `fields_get(allfields, attributes)` returns only the fields that
/// exist, so a probe for a missing field simply gets it back absent.
dynamic Function(RecordedCall) fieldsGetAnswering(Set<String> present) {
  return (call) {
    final asked = (call.args.isNotEmpty ? call.args.first : const [])
        as List<dynamic>;
    return {
      for (final f in asked)
        if (present.contains(f)) f: {'type': 'char'},
    };
  };
}

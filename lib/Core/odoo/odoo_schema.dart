import '../services/odoo_session_manager.dart';

/// What the connected server actually defines, learned by asking it.
///
/// A version number is only a proxy for the data model: the Odoo 20 series
/// reports itself as `19.5`, SaaS builds sit between the numbered releases,
/// and a session stored before a server upgrade still carries the old number.
/// Where the answer decides which field a request may name — and a request that
/// names a field the server does not have fails whole, not just for that field
/// — the server is asked directly, and [OdooCompat] falls back to the version
/// only until it has answered.
///
/// Probes use `fields_get` restricted to the fields in question, so each is a
/// few bytes on the wire, and never `ir.model.fields`, which `base.group_user`
/// cannot read on 16 through 19.
class OdooSchema {
  OdooSchema._();

  /// `model.field` → whether the server defines it, for one account.
  ///
  /// Keyed by account identity so switching to another server — or another
  /// user on the same one — re-probes rather than reusing the previous
  /// account's answers.
  static final Map<String, Map<String, bool>> _known = {};

  /// Probes in progress, so concurrent first-loads of several screens share
  /// one request per model instead of each sending their own.
  static final Map<String, Future<Map<String, bool>?>> _inFlight = {};

  static String _key(String model, String field) => '$model.$field';

  /// Whether each of [fields] exists on [model], or null when the server could
  /// not be asked.
  ///
  /// A null is never cached: a probe that failed on a dropped connection has
  /// to be retried, not remembered as "the server has none of these".
  static Future<Map<String, bool>?> probe(
    String model,
    List<String> fields,
  ) async {
    final account = OdooSessionManager.accountKey;
    if (account == null) return null;

    final known = _known.putIfAbsent(account, () => {});
    final missing = [
      for (final f in fields)
        if (!known.containsKey(_key(model, f))) f,
    ];

    if (missing.isNotEmpty) {
      final flightKey = '$account|$model|${missing.join(',')}';
      // A block body, not an arrow: `Future.whenComplete` waits on whatever its
      // callback returns, and `remove` returns this very future — which would
      // make it wait on itself forever.
      final answer = await (_inFlight[flightKey] ??= _ask(model, missing)
          .whenComplete(() {
            _inFlight.remove(flightKey);
          }));
      if (answer == null) return null;

      // Written under the account the probe was *started* for: an account
      // switch while it was in flight must not file its answers under the new
      // account.
      for (final f in missing) {
        known[_key(model, f)] = answer[f] ?? false;
      }
    }

    return {for (final f in fields) f: known[_key(model, f)] ?? false};
  }

  /// Whether [model] defines [field]; null when the server could not be asked.
  static Future<bool?> hasField(String model, String field) async =>
      (await probe(model, [field]))?[field];

  /// The answer already obtained for the current account, or null when the
  /// probe has not completed — for the code that cannot await one.
  static bool? known(String model, String field) {
    final account = OdooSessionManager.accountKey;
    if (account == null) return null;
    return _known[account]?[_key(model, field)];
  }

  static Future<Map<String, bool>?> _ask(
    String model,
    List<String> fields,
  ) async {
    try {
      // Without company context: the schema is a property of the database,
      // not of whichever company is selected — and a stale company scope left
      // over from the previous account must not skew the answer.
      final result = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': model,
        'method': 'fields_get',
        'args': [fields, <String>['type']],
        'kwargs': const {},
      });
      if (result is! Map) return null;
      return {for (final f in fields) f: result.containsKey(f)};
    } catch (_) {
      return null;
    }
  }

  /// Forgets every answer. Call on logout or account switch.
  static void reset() {
    _known.clear();
    _inFlight.clear();
  }
}

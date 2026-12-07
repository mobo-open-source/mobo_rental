import 'package:odoo_rpc/odoo_rpc.dart';

/// Thrown right after a sign-in is accepted when the Odoo database behind it
/// has expired, so every caller can refuse the session with the same text
/// instead of a generic failure.
///
/// Plain `implements Exception`, like the other rental gate exceptions:
/// [toString] is the user-facing message, so it can be shown as it is.
class DatabaseExpiredException implements Exception {
  const DatabaseExpiredException();

  static const String message =
      'This database has expired. Please contact your administrator or Odoo '
      'to renew the subscription.';

  @override
  String toString() => message;
}

/// Reads whether the Odoo database a session belongs to has expired.
///
/// Enterprise's `web_enterprise` module puts `expiration_date` in the session
/// info of internal users; Community never sends it, so Community is never
/// "expired". The server only reveals it to an authenticated user, so this
/// runs right after a password (or OTP) is accepted, not when the database is
/// picked.
///
/// Fails open throughout: a date that cannot be read — offline, timed out,
/// unexpected answer — lets the user in. Only a definite "expired" blocks.
class DatabaseExpiry {
  DatabaseExpiry._();

  /// How long the probe may take before the user is let in.
  static const Duration _probeTimeout = Duration(seconds: 10);

  static final RegExp _format = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2}):(\d{2}))?',
  );

  /// True when [value] — Odoo's `expiration_date`, `YYYY-MM-DD` or
  /// `YYYY-MM-DD HH:MM:SS` in UTC — is in the past.
  ///
  /// Uses the Odoo web client's own rule: expired when
  /// `round(daysLeft) <= 0`, with `daysLeft` the time left in days. So less
  /// than 12 hours left already counts as expired, and exactly 12 hours left
  /// does not.
  ///
  /// Anything that is not a well-formed date — null, `false`, an empty or
  /// free-text string, a month 13 — is not "expired". [now] exists for tests.
  static bool hasExpired(Object? value, {DateTime? now}) {
    if (value is! String) return false;
    final match = _format.firstMatch(value);
    if (match == null) return false;

    int part(int group) => int.parse(match.group(group) ?? '0');
    final year = part(1);
    final month = part(2);
    final day = part(3);
    final hour = part(4);
    final minute = part(5);
    final second = part(6);

    final expiry = DateTime.utc(year, month, day, hour, minute, second);
    // DateTime.utc rolls an impossible date over (month 13, Feb 30) instead of
    // rejecting it, so a component that did not survive means the date was
    // never real.
    if (expiry.year != year ||
        expiry.month != month ||
        expiry.day != day ||
        expiry.hour != hour ||
        expiry.minute != minute ||
        expiry.second != second) {
      return false;
    }

    final left = expiry.difference((now ?? DateTime.now()).toUtc());
    final daysLeft = left.inMicroseconds / Duration.microsecondsPerDay;
    return daysLeft.round() <= 0;
  }

  /// The testable core of [isExpired].
  ///
  /// [readParameter] is only consulted when [readSessionInfo] itself threw. A
  /// session info without the key (Community), with a `false` value, or that
  /// is not a map at all is a definite answer, so the parameter is not read.
  /// Any error — including from the fallback — means "not expired".
  static Future<bool> check({
    required Future<dynamic> Function() readSessionInfo,
    required Future<dynamic> Function() readParameter,
  }) async {
    final dynamic info;
    try {
      info = await readSessionInfo();
    } catch (_) {
      try {
        return hasExpired(await readParameter());
      } catch (_) {
        return false;
      }
    }
    return info is Map && hasExpired(info['expiration_date']);
  }

  /// Asks the server behind an authenticated [client] whether its database has
  /// expired. Gives up — and lets the user in — after 10 seconds.
  ///
  /// Calls the client directly rather than through the session manager's
  /// helpers: those retry an auth-looking error with a password login, which
  /// this probe must never trigger.
  static Future<bool> isExpired(OdooClient client) {
    return check(
      readSessionInfo: () =>
          client.callRPC('/web/session/get_session_info', 'call', {}),
      readParameter: () => client.callKw({
        'model': 'ir.config_parameter',
        'method': 'get_param',
        'args': ['database.expiration_date'],
        'kwargs': {},
      }),
    ).timeout(_probeTimeout, onTimeout: () => false);
  }
}

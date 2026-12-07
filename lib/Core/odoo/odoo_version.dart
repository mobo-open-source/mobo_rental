import 'package:flutter/foundation.dart';

import '../models/appsession.dart';
import '../services/odoo_session_manager.dart';

/// A parsed Odoo release such as `17.0` or `19.5`.
///
/// The minor number matters: the Odoo 20 development series reports itself as
/// `19.5` (`19.5a1+e`) until release day, and 19.5 already carries the 20
/// data model. Comparing the major alone would file it with 19.0 — which has a
/// different rental model, partner model and ORM grouping API.
@immutable
class OdooRelease implements Comparable<OdooRelease> {
  const OdooRelease(this.major, [this.minor = 0]);

  final int major;
  final int minor;

  /// The first release that carries the Odoo 20 data model: 20.0 itself, and
  /// the `19.5` series it is developed under.
  static const OdooRelease twenty = OdooRelease(19, 5);

  /// Whether this release is [major].[minor] or later.
  bool isAtLeast(int major, [int minor = 0]) =>
      compareTo(OdooRelease(major, minor)) >= 0;

  /// Whether this is Odoo 20 or its pre-release series — see [twenty].
  bool get isTwentyOrLater => this >= twenty;

  bool operator >=(OdooRelease other) => compareTo(other) >= 0;

  @override
  int compareTo(OdooRelease other) {
    final byMajor = major.compareTo(other.major);
    return byMajor != 0 ? byMajor : minor.compareTo(other.minor);
  }

  @override
  bool operator ==(Object other) =>
      other is OdooRelease && other.major == major && other.minor == minor;

  @override
  int get hashCode => Object.hash(major, minor);

  @override
  String toString() => '$major.$minor';
}

/// Resolves the version of the connected Odoo server.
///
/// The app talks to Odoo 16 through 20, which rename fields and models between
/// releases. Version-dependent decisions go through [OdooCompat] rather than
/// inspecting version strings inline — checks such as
/// `serverVersion.contains("17")`, or `serverVersion.split('.').first`, which
/// turns `saas~19.5` into the unparseable `saas~19`, silently misclassify
/// releases.
class OdooVersion {
  OdooVersion._();

  /// Oldest and newest releases this app was built against.
  static const int minSupported = 16;
  static const int maxSupported = 20;

  /// Used when no session records a version and the server cannot be asked,
  /// which in practice means "called before any login completed".
  static const int fallbackMajor = 18;

  /// Parses the release from an Odoo `server_version` string.
  ///
  /// Handles the shapes Odoo actually reports: `16.0`, `16.0+e`,
  /// `17.0-20240101`, the pre-release form `19.5a1+e`, and the SaaS form
  /// `saas~16.3`. A string with no minor number reads as `.0`.
  static OdooRelease? parseRelease(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'null') return null;
    // `saas~16.3` must yield 16.3, so take the first run of digits — and the
    // digits after the first dot, which for `19.5a1+e` stops at the `a`.
    final match = RegExp(r'(\d+)(?:\.(\d+))?').firstMatch(raw);
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    if (major == null || major <= 0) return null;
    final minor = int.tryParse(match.group(2) ?? '') ?? 0;
    return OdooRelease(major, minor);
  }

  /// Parses just the major version. See [parseRelease].
  static int? parseMajor(String? raw) => parseRelease(raw)?.major;

  /// Answers already obtained from the server, keyed by account identity so a
  /// switch to a different server re-resolves instead of reusing the old one.
  static final Map<String, OdooRelease> _resolved = {};

  /// Single-flight discovery, scoped to one account so concurrent callers
  /// share a probe but a different account still gets its own.
  static String? _discoveryKey;
  static Future<OdooRelease>? _discovery;

  static String _identityOf(AppSessionData s) =>
      '${s.serverUrl}|${s.database}|${s.userId}';

  /// Release of the currently connected server, e.g. `19.5`.
  ///
  /// Reads the version the Odoo client reported for the session. Sessions
  /// stored without one fall through to asking the server, at most once per
  /// account.
  static Future<OdooRelease> release() async {
    AppSessionData? session;
    try {
      session = await OdooSessionManager.getCurrentSession();
    } catch (_) {
      return const OdooRelease(fallbackMajor);
    }
    if (session == null) return const OdooRelease(fallbackMajor);

    final parsed = parseRelease(session.odooSession.serverVersion);
    if (parsed != null) return parsed;

    final cached = _resolved[_identityOf(session)];
    if (cached != null) return cached;

    return _discover(session);
  }

  /// Major version of the currently connected server, e.g. `16`.
  static Future<int> major() async => (await release()).major;

  /// The release already obtained from the server for the current account, for
  /// code that cannot await [release]. Null until a session that carries no
  /// version of its own has had it looked up.
  static OdooRelease? get resolvedRelease {
    final account = OdooSessionManager.accountKey;
    return account == null ? null : _resolved[account];
  }

  static Future<OdooRelease> _discover(AppSessionData session) {
    final key = _identityOf(session);
    final inFlight = _discovery;
    if (inFlight != null && _discoveryKey == key) return inFlight;

    final future = _queryServerVersion(session);
    _discoveryKey = key;
    _discovery = future;
    // Cleared once it settles, so this only ever deduplicates *concurrent*
    // callers. A probe that failed writes nothing to [_resolved], and holding
    // its completed future here would hand every later caller the fallback for
    // the rest of the session — on a 19 server that silently routes `phone` to
    // res.partner forever.
    future.whenComplete(() {
      if (identical(_discovery, future)) {
        _discovery = null;
        _discoveryKey = null;
      }
    });
    return future;
  }

  static Future<OdooRelease> _queryServerVersion(AppSessionData session) async {
    try {
      // Without company context: the version is a property of the database,
      // not of whichever company happens to be selected.
      final result = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'ir.module.module',
        'method': 'search_read',
        'args': [
          [
            ['name', '=', 'base'],
          ],
          ['latest_version'],
        ],
        'kwargs': {'limit': 1},
      });

      if (result is List && result.isNotEmpty) {
        // `base` reports e.g. '16.0.1.3' — or '19.5.1.3' on the 20 series — so
        // the leading two numbers are the release.
        final raw = (result.first as Map)['latest_version'];
        final parsed = parseRelease(raw is String ? raw : null);
        if (parsed != null) {
          _resolved[_identityOf(session)] = parsed;
          return parsed;
        }
      }
    } catch (_) {
      // fall through to the documented default
    }
    return const OdooRelease(fallbackMajor);
  }

  /// Drops every resolved version. Call on logout or account switch.
  static void reset() {
    _resolved.clear();
    _discoveryKey = null;
    _discovery = null;
  }
}

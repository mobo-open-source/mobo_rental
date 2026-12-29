import 'odoo_session_manager.dart';

/// Thrown when an account being switched to (or added) cannot use this app
/// because the server is missing the required "Rental" module, so the
/// caller can show the specific dialog instead of a generic failure.
class RentalModuleMissingException implements Exception {
  const RentalModuleMissingException();

  @override
  String toString() => RentalAccessService.moduleMissingMessage;
}

/// Thrown when an account being switched to (or added) cannot use this app
/// because the user is a portal user, so the caller can tell the user why
/// instead of reporting a generic failure.
class RentalAccessDeniedException implements Exception {
  const RentalAccessDeniedException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Checks whether the currently authenticated session is allowed to use this
/// app: the `sale_renting` module must be installed on the server, and the
/// signed-in user must not be a portal/public user.
///
/// Both checks read the *current* session fresh on every call rather than
/// caching, so an account switch is never judged against a stale answer
/// computed for the previous account.
class RentalAccessService {
  static String? _pendingSignOutMessage;

  /// Records [message] to be shown once the app lands back on the
  /// server-setup screen after [AppEntry] signs a user out because their
  /// already-active session failed the module/access check on resume.
  static void setPendingSignOutMessage(String message) {
    _pendingSignOutMessage = message;
  }

  /// Returns the message set by [setPendingSignOutMessage], clearing it so
  /// it is only ever shown once.
  static String? consumePendingSignOutMessage() {
    final message = _pendingSignOutMessage;
    _pendingSignOutMessage = null;
    return message;
  }

  /// User-facing message for a portal-user denial, shared by every call site
  /// so the wording never drifts between the login, add-account, switch and
  /// resume paths.
  static const String portalUserMessage =
      'Portal users cannot use this app. Please log in with an internal '
      'user account.';

  /// User-facing message for the required module being missing.
  static const String moduleMissingMessage =
      'The required "Rental" module is not installed on this server. '
      'Please contact your administrator to enable it.';

  /// The module every rental screen in this app depends on.
  static const List<String> requiredModules = ['sale_renting'];

  /// True if this app's backing module is installed on the connected server.
  ///
  /// A newly-added account may briefly carry a stale company scope from the
  /// previously active account. The company-scoped probe can therefore report
  /// a false negative even when the module is installed, which is what made
  /// "Add Account" wrongly report the module as missing. Retry without the
  /// company context, and fail open on RPC errors, so a transient or
  /// stale-company problem never signs a valid user out.
  Future<bool> isRentalModuleInstalled() async {
    final checks = [
      () => OdooSessionManager.safeCallKwWithoutCompany({
            'model': 'ir.module.module',
            'method': 'search_count',
            'args': [
              [
                ['name', 'in', requiredModules],
                ['state', 'in', ['installed', 'to upgrade']],
              ],
            ],
            'kwargs': const {},
          }),
      () => OdooSessionManager.callKwWithCompany({
            'model': 'ir.module.module',
            'method': 'search_count',
            'args': [
              [
                ['name', 'in', requiredModules],
                ['state', 'in', ['installed', 'to upgrade']],
              ],
            ],
            'kwargs': const {},
          }),
    ];

    bool sawRpcFailure = false;

    for (final check in checks) {
      try {
        final result = await check();
        if (result is! int) {
          // Not Odoo's count: a maintenance page answered in its place.
          sawRpcFailure = true;
        } else if (result > 0) {
          return true;
        }
      } on SessionEndedException {
        rethrow;
      } catch (_) {
        sawRpcFailure = true;
      }
    }

    // Only a clean "not found" from every probe counts as missing: a probe
    // that could not be answered must not be mistaken for an absent module.
    if (sawRpcFailure) {
      return true;
    }

    return false;
  }

  /// True when the current user is a portal/public user (`res.users.share`)
  /// and must be refused. `share` is a plain field read, so it is checked
  /// directly rather than through a group, which keeps this answer reliable
  /// on every Odoo version.
  Future<bool> isPortalUser() async {
    try {
      final session = await OdooSessionManager.getCurrentSession();
      final userId = session?.userId;
      if (userId == null) return false;

      final payload = {
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId],
          ['share'],
        ],
        'kwargs': const {},
      };

      // The user's own `share` flag does not depend on a company, so it is
      // asked for without one first. Adding an account is the case that needs
      // this: until the account is saved, the company scope the call would
      // carry is the one left by the account that was signed in before — and a
      // server that refuses a context naming companies this user is not in
      // would make the read fail, which below counts as "not a portal user".
      // That let a portal account through Add Account.
      dynamic read;
      try {
        read = await OdooSessionManager.safeCallKwWithoutCompany(payload);
      } on SessionEndedException {
        rethrow;
      } catch (_) {
        read = await OdooSessionManager.callKwWithCompany(payload);
      }
      if (read is List && read.isNotEmpty) {
        final row = read.first;
        if (row is Map && row['share'] == true) {
          return true;
        }
      }
      return false;
    } on SessionEndedException {
      rethrow;
    } catch (_) {
      // Fail open: never lock a user out over a transient RPC failure. A
      // genuine denial is re-checked on every login/switch/resume, so it
      // cannot be permanently bypassed by one flaky request.
      return false;
    }
  }
}

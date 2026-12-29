import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:mobo_rental/Core/models/appsession.dart';
import 'package:mobo_rental/Core/odoo/odoo_binary.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/device_user_agent.dart';
import 'package:mobo_rental/Core/services/odoo_http_client.dart';
import 'package:mobo_rental/Core/services/secure_storage_service.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:mobo_rental/features/login/services/odoo_server_database.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

/// The server no longer accepts the active session: it was logged out in
/// Odoo (Preferences → Devices), the password changed, or `db_name` moved the
/// server to another database. A [OdooSessionExpiredException], so every
/// screen that already handles an expired session handles this one too.
class SessionEndedException extends OdooSessionExpiredException {
  SessionEndedException() : super(userMessage);

  /// What the user is told.
  static const String userMessage =
      'Your session has expired. Please sign in again.';

  @override
  String toString() => userMessage;
}

/// Static manager class for handling raw Odoo sessions and RPC clients.
class OdooSessionManager {
  static OdooClient? _client;
  static AppSessionData? _cachedSession;

  /// While true, a session is held in memory only: nothing it would normally
  /// write — prefs, the cached password in secure storage, the last-server
  /// hints — is written.
  ///
  /// This exists so a candidate account can be probed (is the module
  /// installed? is this user allowed?) *before* the app commits it to the
  /// device. Without it the probes themselves persist the account, because
  /// every RPC runs through [getClientEnsured], which saves whatever session
  /// is current — so an account this app went on to refuse was already stored
  /// by the time it could say no.
  ///
  /// Set by [beginProvisionalSession], cleared by [commitProvisionalSession]
  /// or [discardProvisionalSession].
  static bool _suspendPersistence = false;
  static DateTime? _lastAuthTime;

  static const int _maxRetries = 3;
  static const Duration _baseDelay = Duration(milliseconds: 500);
  static const Duration _sessionCacheValidDuration = Duration(minutes: 5);

  /// A client on [session] that stores the ids Odoo rotates it to. Without a
  /// session it is one to sign in with.
  static OdooClient newClient(String serverUrl, {OdooSession? session}) {
    final client = OdooClient(
      serverUrl,
      sessionId: session,
      httpClient: OdooHttpClient(JsonCookiesClient()),
    );
    if (session != null) _followRotation(client, session.id);
    return client;
  }

  /// Add to every request that sends a session cookie outside the RPC client
  /// (PDF downloads, raw HTTP). Those responses are never read for a rotated
  /// cookie, so they must not be the request that triggers Odoo 19's periodic
  /// rotation: the new id would be lost, and the old one dies two minutes
  /// later.
  static const Map<String, String> skipSessionRotationHeader = {
    'X-Odoo-Skip-Session-Rotation-Interval': '1',
  };

  static Function(AppSessionData)? _onSessionUpdated;
  static Function()? _onSessionCleared;
  static void Function(AppSessionData)? _onSessionRotated;

  static bool get hasSession => _cachedSession != null;

  /// The logged-in user's id, for domains that compare against `uid`.
  ///
  /// 0 when there is no session — no record is owned by user 0, so a filter
  /// built against it returns nothing rather than someone else's records.
  static int get currentUid => _cachedSession?.userId ?? 0;

  /// Identity of the current account — server, database and user — for caches
  /// that must not outlive a switch to a different one. Null with no session.
  static String? get accountKey {
    final session = _cachedSession;
    if (session == null) return null;
    return '${session.serverUrl}|${session.database}|${session.userId}';
  }

  /// The `server_version` the current session was opened with, as the server
  /// reported it (`17.0`, `19.5a1+e`, `saas~18.3`), or null when unknown.
  static String? get serverVersionString {
    final version = _cachedSession?.odooSession.serverVersion;
    if (version == null || version.isEmpty) return null;
    return version;
  }

  @visibleForTesting
  static void setClientForTesting(OdooClient? client) {
    _client = client;
    _lastAuthTime = DateTime.now();
  }

  @visibleForTesting
  static void setSessionForTesting(AppSessionData? session) {
    _cachedSession = session;
    _lastAuthTime = DateTime.now();
  }

  @visibleForTesting
  static void resetForTesting() {
    _client = null;
    _cachedSession = null;
    _lastAuthTime = null;
    _onSessionUpdated = null;
    _onSessionCleared = null;
    _onSessionRotated = null;
    _authenticateMock = null;
    onSessionEnded = null;
    _quietDepth = 0;
    _check = null;
    _ending = null;
    _rotatedIds.clear();
  }

  static Future<AppSessionData?> Function({
    required String serverUrl,
    required String database,
    required String username,
    required String password,
  })?
  _authenticateMock;

  @visibleForTesting
  static void setAuthenticateForTesting(
    Future<AppSessionData?> Function({
      required String serverUrl,
      required String database,
      required String username,
      required String password,
    })?
    mock,
  ) {
    _authenticateMock = mock;
  }

  /// [onSessionRotated] hears of the id Odoo rotated the active session to,
  /// with nothing else about the account changed.
  static void setSessionCallbacks({
    Function(AppSessionData)? onSessionUpdated,
    Function()? onSessionCleared,
    void Function(AppSessionData)? onSessionRotated,
  }) {
    _onSessionUpdated = onSessionUpdated;
    _onSessionCleared = onSessionCleared;
    _onSessionRotated = onSessionRotated;
  }

  /// Inject a mock client for testing purposes
  @visibleForTesting
  static void injectMockClient(OdooClient client) {
    _client = client;
    _cachedSession = AppSessionData(
      odooSession: OdooSession(
        id: 'mock_session_id',
        userId: 1,
        partnerId: 1,
        companyId: 1,
        allowedCompanies: [],
        userLogin: 'test',
        userName: 'Test User',
        userLang: 'en_US',
        userTz: 'UTC',
        isSystem: true,
        dbName: 'test_db',
        serverVersion: '16.0',
      ),
      password: 'test',
      serverUrl: 'http://test.com',
      database: 'test_db',
      expiresAt: DateTime.now().add(const Duration(hours: 24)),
    );
    _lastAuthTime = DateTime.now();
  }

  static bool _isRetryableError(Object e) {
    if (e is SocketException) return true;
    if (e is TimeoutException) return true;
    if (e is http.ClientException) return true;

    final errorStr = e.toString().toLowerCase();
    return errorStr.contains('connection reset') ||
        errorStr.contains('timed out') ||
        errorStr.contains('connection refused');
  }

  /// Restores a previously saved session and forces a specific company context.
  static Future<bool> restoreSession({required int companyId}) async {
    if (companyId <= 0) return false;

    final saved = await getCurrentSession();
    if (saved == null) return false;

    try {
      await ConnectivityService.instance.ensureInternetOrThrow();
      await ConnectivityService.instance.ensureServerReachable(saved.serverUrl);

      final OdooClient client = newClient(
        saved.serverUrl,
        session: saved.odooSession,
      );

      List<int> allowed = [...saved.allowedCompanyIds];

      if (allowed.isEmpty && saved.userId != 0) {
        try {
          final userCompanies = await _fetchUserCompanies(client, saved.userId);
          final loadedAllowed =
              (userCompanies['company_ids'] as List<int>? ?? []);
          if (loadedAllowed.isNotEmpty) allowed = loadedAllowed;
        } catch (e) {}
      }

      if (!allowed.contains(companyId)) {
        allowed.add(companyId);
      }

      final refreshed = saved.copyWith(
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
        selectedCompanyId: companyId,
        allowedCompanyIds: <int>{...allowed}.toList(),
      );

      _client = client;
      _cachedSession = refreshed;
      _lastAuthTime = DateTime.now();
      await refreshed.saveToPrefs();
      ConnectivityService.instance.setCurrentServerUrl(refreshed.serverUrl);
      _onSessionUpdated?.call(refreshed);
      return true;
    } on NoInternetException catch (_) {
      return false;
    } on ServerUnreachableException catch (_) {
      return false;
    } catch (e) {
      return false;
    }
  }

  static bool _isAuthError(Object e) {
    final errorStr = e.toString().toLowerCase();
    return errorStr.contains('401') ||
        errorStr.contains('unauthorized') ||
        errorStr.contains('access denied') ||
        errorStr.contains('invalid session') ||
        errorStr.contains('session expired') ||
        errorStr.contains('authentication') ||
        errorStr.contains('forbidden') ||
        errorStr.contains('403') ||
        (errorStr.contains('odooexception') &&
            (errorStr.contains('session_expired') ||
                errorStr.contains('token_expired')));
  }

  /// Retrieves the current session data from cache or preferences.
  static Future<AppSessionData?> getCurrentSession() async {
    if (_cachedSession != null) return _cachedSession;

    try {
      var saved = await AppSessionData.fromPrefs();
      if (saved == null) return null;

      if (!saved.isExpired) {
        final extendedExpiry = DateTime.now().add(const Duration(hours: 24));
        saved = saved.copyWith(expiresAt: extendedExpiry);
        await saved.saveToPrefs();
      }

      _client = newClient(
        saved.serverUrl,
        session: saved.odooSession,
      );
      _cachedSession = saved;
      _lastAuthTime = DateTime.now();
      ConnectivityService.instance.setCurrentServerUrl(saved.serverUrl);

      return saved;
    } catch (e) {
      return null;
    }
  }

  static Future<bool> isSessionValid() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('isLoggedIn') ?? false;
  }

  /// Performs login against the Odoo server and saves the resulting session.
  static Future<bool> loginAndSaveSession({
    required String serverUrl,
    required String database,
    required String userLogin,
    required String password,
    String? sessionId,
    String? serverVersion,
    bool autoLoadCompanies = true,
  }) async {
    // Validate inputs
    if (serverUrl.isEmpty || database.isEmpty || userLogin.isEmpty) {
      throw Exception('Invalid login parameters');
    }

    if (_authenticateMock != null) {
      final session = await _authenticateMock!(
        serverUrl: serverUrl,
        database: database,
        username: userLogin,
        password: password,
      );
      if (session != null) {
        _cachedSession = session;
        _lastAuthTime = DateTime.now();
        await session.saveToPrefs();
        ConnectivityService.instance.setCurrentServerUrl(session.serverUrl);
        _onSessionUpdated?.call(session);
        return true;
      }
      return false;
    }

    // Normalize server URL
    String normalizedUrl = serverUrl.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = 'https://$normalizedUrl';
    }

    // Connectivity checks
    try {
      await ConnectivityService.instance.ensureInternetOrThrow();
      await ConnectivityService.instance.ensureServerReachable(normalizedUrl);
    } catch (e) {
      rethrow;
    }

    OdooClient client = newClient(normalizedUrl);

    // Retry authentication on transient failures
    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      try {
        OdooSession odooSession;
        if (sessionId != null && sessionId.isNotEmpty) {
          final adopted = await _sessionFromId(
            normalizedUrl,
            sessionId,
            database: database,
            userLogin: userLogin,
            serverVersion: serverVersion,
          );
          if (adopted == null) return false;
          odooSession = adopted;
          client = newClient(normalizedUrl, session: odooSession);
        } else {
          odooSession = await client.authenticate(
            database,
            userLogin,
            password,
          );
          _followRotation(client, odooSession.id);

          // First thing once the password is accepted — before companies are
          // read and before this session is cached or saved. `authenticate`
          // drops `expiration_date` from the session info, so it takes one
          // more call.
          if (await DatabaseExpiry.isExpired(client)) {
            throw const DatabaseExpiredException();
          }
        }

        List<int> allowedCompanyIds = [];
        int? selectedCompanyId;

        if (autoLoadCompanies) {
          try {
            final userInfo = await _fetchUserCompanies(
              client,
              odooSession.userId,
            );

            // Only override if company 1 is actually allowed, otherwise keep 1 as default.
            final fetchedAllowed =
                (userInfo['company_ids'] as List?)?.cast<int>() ?? [];

            if (fetchedAllowed.isNotEmpty) {
              selectedCompanyId =
                  userInfo['company_id'] ?? fetchedAllowed.first;
              allowedCompanyIds = fetchedAllowed.isNotEmpty
                  ? fetchedAllowed
                  : [1];
            }
          } catch (e) {
            // Fall back to the company the login itself reported, which the
            // user is guaranteed to belong to.
            selectedCompanyId = odooSession.companyId;
            allowedCompanyIds = [odooSession.companyId];
          }
        }

        final sessionData = AppSessionData(
          // Odoo may have rotated the id on the calls made since.
          odooSession: _withLatestId(odooSession),
          password: password,
          serverUrl: normalizedUrl,
          database: database,
          expiresAt: DateTime.now().add(const Duration(hours: 24)),
          selectedCompanyId: selectedCompanyId,
          allowedCompanyIds: allowedCompanyIds,
        );

        // Held back while this session is provisional: the caller is about
        // to probe the account and will commit or discard it.
        if (!_suspendPersistence) {
          await sessionData.saveToPrefs();

          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('lastServerUrl', normalizedUrl);
          await prefs.setString('lastDatabase', database);
        }

        _client = client;
        _cachedSession = sessionData;
        _lastAuthTime = DateTime.now();

        ConnectivityService.instance.setCurrentServerUrl(normalizedUrl);
        if (!_suspendPersistence) {
          _onSessionUpdated?.call(sessionData);
        }

        return true;
      } catch (e) {
        // A definite answer, not a transient failure: never retried and never
        // read by the text matching below ("database" would otherwise be
        // mistaken for a wrong database name).
        if (e is DatabaseExpiredException) rethrow;

        // Handle HTML response error
        if (e is FormatException && e.toString().contains('<html>')) {
          throw Exception(
            'Server returned HTML instead of JSON. Please check server URL and ensure Odoo is running.',
          );
        }

        final errorStr = e.toString().toLowerCase();

        // Handle 2FA/TOTP errors - these must be rethrown so LoginProvider can handle them
        if (errorStr.contains('two factor') ||
            errorStr.contains('2fa') ||
            errorStr.contains('totp')) {
          rethrow;
        }

        // Special case for the "Null" cast error which often means authentication failed via oooo_rpc
        if (errorStr.contains('null') && errorStr.contains('subtype')) {
          rethrow;
        }

        // Don't retry credential errors
        if (errorStr.contains('access denied') ||
            errorStr.contains('wrong login/password') ||
            errorStr.contains('invalid database')) {
          return false;
        }

        // Retry on connection errors
        if (attempt < _maxRetries && _isRetryableError(e)) {
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        // Non-retryable error or exhausted retries
        if (e is NoInternetException || e is ServerUnreachableException) {
          rethrow;
        }
        return false;
      }
    }

    return false;
  }

  static Future<Map<String, dynamic>> _fetchUserCompanies(
    OdooClient client,
    int userId,
  ) async {
    try {
      final result = await client.callKw({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [userId],
          ['company_id', 'company_ids'],
        ],
        'kwargs': {},
      });

      if (result is List && result.isNotEmpty) {
        final userData = result[0];

        int? companyId;
        if (userData['company_id'] is int) {
          companyId = userData['company_id'];
        } else if (userData['company_id'] is List &&
            userData['company_id'].isNotEmpty) {
          companyId = userData['company_id'][0];
        }

        List<int> companyIds = [];
        if (userData['company_ids'] is List) {
          companyIds = (userData['company_ids'] as List)
              .map((e) => e is int ? e : null)
              .whereType<int>()
              .toList();
        }

        return {'company_id': companyId, 'company_ids': companyIds};
      }

      return {};
    } catch (e) {
      return {};
    }
  }

  /// The signed-in session [sessionId] on [serverUrl], described by Odoo's
  /// `/web/session/get_session_info`, or null when it has no signed-in user.
  ///
  /// Throws [DatabaseExpiredException] when its database has expired, and
  /// [ServerUnreachableException] when the server can't tell.
  static Future<OdooSession?> _sessionFromId(
    String serverUrl,
    String sessionId, {
    required String database,
    required String userLogin,
    String? serverVersion,
  }) async {
    final sessionInfo = await sessionInfoOf(
      serverUrl: serverUrl,
      sessionId: sessionId,
    );

    // An id that is no longer this database's belongs to somebody else.
    if (sessionInfo == null ||
        sessionInfo['uid'] is! int ||
        (sessionInfo['db'] is String && sessionInfo['db'] != database)) {
      return null;
    }

    // The first thing a live session is judged on, ahead of every other
    // check. The answer is already in this map, so it costs no request.
    if (DatabaseExpiry.hasExpired(sessionInfo['expiration_date'])) {
      throw const DatabaseExpiredException();
    }

    final userContext = sessionInfo['user_context'];
    // Odoo sends `false` for a user without a timezone or language.
    final lang = userContext is Map ? userContext['lang'] : null;
    final tz = userContext is Map ? userContext['tz'] : null;

    return OdooSession(
      id: sessionId,
      dbName: database,
      userId: sessionInfo['uid'] as int,
      partnerId: sessionInfo['partner_id'] is int
          ? sessionInfo['partner_id']
          : 0,
      userLogin: sessionInfo['username']?.toString() ?? userLogin,
      userName: sessionInfo['name']?.toString() ?? '',
      userLang: lang is String ? lang : 'en_US',
      userTz: tz is String ? tz : 'UTC',
      isSystem: sessionInfo['is_system'] == true,
      serverVersion:
          sessionInfo['server_version']?.toString() ?? serverVersion ?? '',
      companyId: sessionInfo['company_id'] is int
          ? sessionInfo['company_id']
          : 1,
      allowedCompanies: [],
    );
  }

  /// Signs in with [password], or adopts [sessionId] when given: a session
  /// already signed in through Odoo's login form, whose user is read with
  /// `/web/session/get_session_info` instead of signing in again. Returns null
  /// when that session has no signed-in user.
  static Future<AppSessionData?> authenticate({
    required String serverUrl,
    required String database,
    required String username,
    required String password,
    String? sessionId,
  }) async {
    if (serverUrl.isEmpty || database.isEmpty || username.isEmpty) {
      throw Exception('Invalid authentication parameters');
    }

    if (password.isEmpty) {
      throw Exception('Empty password - account needs re-authentication');
    }

    String normalizedUrl = serverUrl.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = 'https://$normalizedUrl';
    }

    await ConnectivityService.instance.ensureInternetOrThrow();
    await ConnectivityService.instance.ensureServerReachable(normalizedUrl);

    var client = newClient(normalizedUrl);

    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      try {
        final OdooSession odooSession;
        if (sessionId != null && sessionId.isNotEmpty) {
          final adopted = await _sessionFromId(
            normalizedUrl,
            sessionId,
            database: database,
            userLogin: username,
          );
          if (adopted == null) return null;
          odooSession = adopted;
          client = newClient(normalizedUrl, session: odooSession);
        } else {
          odooSession = await client.authenticate(database, username, password);
          _followRotation(client, odooSession.id);

          // First thing once the password is accepted, before the cached
          // session or client is pointed at this account — so a refused
          // account leaves nothing behind to roll back.
          if (await DatabaseExpiry.isExpired(client)) {
            throw const DatabaseExpiredException();
          }
        }

        final sessionData = AppSessionData(
          // Odoo may have rotated the id on the calls made since.
          odooSession: _withLatestId(odooSession),
          password: password,
          serverUrl: normalizedUrl,
          database: database,
          expiresAt: DateTime.now().add(const Duration(hours: 24)),
        );

        _cachedSession = sessionData;
        // The client that just authenticated is the one this session belongs
        // to. Keeping it means the calls that follow run as this account,
        // instead of [getClientEnsured] handing back the client cached for
        // whichever account was signed in before.
        _client = client;
        _lastAuthTime = DateTime.now();
        ConnectivityService.instance.setCurrentServerUrl(normalizedUrl);

        // Held back while this session is provisional, so an account that is
        // about to be refused does not leave the server it came from as the
        // one this app offers next time.
        if (!_suspendPersistence) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('lastServerUrl', normalizedUrl);
          await prefs.setString('lastDatabase', database);
        }

        return sessionData;
      } catch (e) {
        // Never retried, never read by the text matching below.
        if (e is DatabaseExpiredException) rethrow;

        if (e is FormatException && e.toString().contains('<html>')) {
          throw Exception(
            'Server returned HTML instead of JSON. Please check server URL.',
          );
        }

        if (e.toString().toLowerCase().contains('access denied') ||
            e.toString().toLowerCase().contains('wrong login/password')) {
          throw e;
        }

        if (attempt < _maxRetries && _isRetryableError(e)) {
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        throw e;
      }
    }

    throw Exception('Authentication failed after $_maxRetries attempts');
  }

  /// Holds back every session write until [commitProvisionalSession] or
  /// [discardProvisionalSession] is called.
  ///
  /// Call this *before* authenticating a candidate account, so the sign-in
  /// and the module/access probes that follow it leave nothing on the device.
  /// The session still becomes the active one in memory, which is what makes
  /// those probes run as the account being checked rather than as the one
  /// that was already signed in.
  static void beginProvisionalSession() {
    _suspendPersistence = true;
  }

  /// Writes the provisional session through and resumes normal persistence.
  ///
  /// Called only once an account has passed every check this app makes, so
  /// nothing refused ever reaches the device.
  static Future<AppSessionData?> commitProvisionalSession() async {
    _suspendPersistence = false;

    final session = _cachedSession;
    if (session == null) return null;

    await session.saveToPrefs();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lastServerUrl', session.serverUrl);
    await prefs.setString('lastDatabase', session.database);

    ConnectivityService.instance.setCurrentServerUrl(session.serverUrl);
    _onSessionUpdated?.call(session);
    await OdooServerDatabase.rememberDatabase(
      session.serverUrl,
      session.database,
    );

    return session;
  }

  /// Drops the provisional session and puts [previous] back, or signs out
  /// when there was no account before it.
  ///
  /// Nothing the refused attempt touched survives: it was never written, and
  /// restoring [previous] rewrites the in-memory state and the client that
  /// goes with it.
  static Future<void> discardProvisionalSession(
    AppSessionData? previous,
  ) async {
    // No-op once the session has been committed or already discarded, so
    // this is safe to call from a broad catch that also covers the paths
    // where the account was accepted.
    if (!_suspendPersistence) return;

    _suspendPersistence = false;
    _client = null;
    _lastAuthTime = null;

    if (previous != null) {
      await updateSession(previous);
    } else {
      _cachedSession = null;
      await logout();
    }
  }

  static Future<void> updateSession(AppSessionData session) async {
    // The caller may have held [session] since before Odoo rotated its id.
    final newSession = session.copyWith(
      odooSession: _withLatestId(session.odooSession),
    );
    _cachedSession = newSession;
    await newSession.saveToPrefs();

    // Clear client to force re-authentication
    _client = null;
    _lastAuthTime = null;

    ConnectivityService.instance.setCurrentServerUrl(newSession.serverUrl);
    _onSessionUpdated?.call(newSession);
  }

  /// Centralized error formatting logic ported from mobo_attendance
  static String formatError(dynamic error) {
    if (error == null) return 'Authentication failed.';

    // By type, before any text matching: the message mentions "database".
    if (error is DatabaseExpiredException) {
      return DatabaseExpiredException.message;
    }

    final errorStr = error.toString().toLowerCase();

    if (errorStr.contains('accessdenied') ||
        errorStr.contains('access denied') ||
        errorStr.contains('wrong login/password') ||
        errorStr.contains('invalid login') ||
        (errorStr.contains('{code: 200') &&
            errorStr.contains('accessdenied'))) {
      return 'Incorrect username or password. Please check your login credentials.';
    } else if (errorStr.contains('html instead of json') ||
        errorStr.contains('formatexception') ||
        errorStr.contains('<html>')) {
      return 'Server configuration issue. This may not be an Odoo server or the URL is incorrect.';
    } else if (errorStr.contains('user not found') ||
        errorStr.contains('no such user')) {
      return 'User account not found. Please check your email address or contact your administrator.';
    } else if (errorStr.contains('database') &&
        (errorStr.contains('not found') ||
            errorStr.contains('does not exist'))) {
      return 'Selected database is not available. Please choose a different database.';
    } else if (errorStr.contains('network') ||
        errorStr.contains('socket') ||
        errorStr.contains('unreachable')) {
      return 'Network connection failed. Please check your internet connection.';
    } else if (errorStr.contains('timeout')) {
      return 'Connection timed out. The server may be slow or unreachable.';
    } else if (errorStr.contains('unauthorized') || errorStr.contains('403')) {
      return 'Access denied. Your account may not have permission to access this database.';
    } else if (errorStr.contains('server') || errorStr.contains('500')) {
      return 'Server error occurred. Please try again later or contact your administrator.';
    } else if (errorStr.contains('ssl') || errorStr.contains('certificate')) {
      return 'SSL connection failed. Try using HTTP instead of HTTPS.';
    } else if (errorStr.contains('connection refused')) {
      return 'Server is not responding. Please verify the server URL and try again.';
    } else if (errorStr.contains('null') && errorStr.contains('subtype')) {
      // 2FA redirection indicator
      return '';
    } else if (errorStr.contains('two factor') ||
        errorStr.contains('2fa') ||
        errorStr.contains('totp')) {
      return ''; // Handled by redirection
    } else {
      return 'Login failed. Please check your credentials and server settings.';
    }
  }

  static Future<OdooClient?> getClient() async {
    try {
      return await getClientEnsured();
    } catch (e) {
      return null;
    }
  }

  static Future<OdooClient> getClientEnsured() async {
    final session = await getCurrentSession();
    if (session == null) {
      throw StateError('No Odoo session available. Please login.');
    }

    // Reuse existing client if valid, and only while it still belongs to the
    // session that is current. Without the user check a client cached for the
    // previous account is handed back for up to [_sessionCacheValidDuration]
    // after a different account becomes current — which is exactly the window
    // "add account" and "switch account" run their module/access checks in, so
    // those checks would answer for the wrong account.
    if (_client != null &&
        _cachedSession != null &&
        _client!.sessionId?.userId == _cachedSession!.userId &&
        _lastAuthTime != null &&
        DateTime.now().difference(_lastAuthTime!) <
            _sessionCacheValidDuration) {
      return _client!;
    }

    // Create new client using existing session
    try {
      await ConnectivityService.instance.ensureInternetOrThrow();
      await ConnectivityService.instance.ensureServerReachable(
        session.serverUrl,
      );

      // The client being replaced may have followed a rotation on a call made
      // straight through it; that id is the one the server still knows.
      final previous = _client;
      if (previous != null) await _persistRotatedSessionId(previous);
      // The user may have been signed out while the server was looked up; the
      // old session must not be saved again.
      final current = await getCurrentSession();
      if (current == null) {
        throw StateError('No Odoo session available. Please login.');
      }

      // Use the stored session to avoid password-based re-authentication which breaks 2FA
      final client = newClient(
        current.serverUrl,
        session: current.odooSession,
      );

      _client = client;
      _lastAuthTime = DateTime.now();

      // Update session expiry locally
      final updatedSession = current.copyWith(
        expiresAt: DateTime.now().add(const Duration(hours: 24)),
      );
      _cachedSession = updatedSession;
      // This is the write that used to persist an account behind the app's
      // back: the module/access probes are RPCs, and every RPC lands here.
      if (!_suspendPersistence) {
        await updatedSession.saveToPrefs();
      }

      return client;
    } on NoInternetException {
      return _uncachedClient(session);
    } on ServerUnreachableException {
      return _uncachedClient(session);
    }
  }

  /// Client returned when the reachability probes fail: the request still
  /// gets to try with the saved session, since an on-premise server can be
  /// reachable without public internet. Without the session id, Odoo would
  /// answer it "session expired". Not stored in [_client], so it can't
  /// outlive the outage.
  static OdooClient _uncachedClient(AppSessionData session) =>
      newClient(session.serverUrl, session: session.odooSession);

  /// Runs [action] with the active session.
  ///
  /// A failure that looks like a dead session is settled by asking the server
  /// ([_sessionStillValid]) rather than by signing in again with the saved
  /// password. A session the user or the server ended (Odoo's Preferences →
  /// Devices → Log out, a password change, `db_name` moving to another
  /// database) has to stay ended, as it does in the browser:
  /// - the session is gone: the app signs out and opens the server screen
  ///   ([onSessionEnded]), and the call throws [SessionEndedException];
  /// - the server cannot be reached: the error is thrown as it is, and the
  ///   user stays signed in;
  /// - the session holds: the call is retried once.
  static Future<T> callWithSession<T>(
    Future<T> Function(OdooClient client) action,
  ) async {
    final client = await getClientEnsured();
    final account = await getCurrentSession();
    // Read before the call: `odoo_rpc` clears the client's id itself when
    // Odoo answers that the session expired.
    final sessionId = client.sessionId?.id ?? '';

    try {
      final result = await action(client);
      await _persistRotatedSessionId(client);
      return result;
    } catch (e) {
      // Don't retry on connectivity issues
      if (isNetworkFailure(e)) rethrow;
      // Never retried: signing in again would only meet the same expired
      // database.
      if (e is DatabaseExpiredException) rethrow;

      if (!_mayBeEndedSession(e)) {
        // The response that failed may still have carried the rotated cookie.
        // Not so for a dead session: its cookie is a new, anonymous one.
        await _persistRotatedSessionId(client);
        rethrow;
      }

      // A client built without a session says nothing about the user's.
      if (sessionId.isEmpty) rethrow;

      // Nor does the session of an account the user has switched away from
      // while the call ran, and the call is not one to repeat on the new one.
      if (await _switchedSince(account)) rethrow;

      if ((client.sessionId?.id ?? '').isEmpty && identical(client, _client)) {
        // The client dropped its id. Whatever the check below finds, even
        // nothing, the next call needs one built from the stored id.
        _client = null;
        _lastAuthTime = null;
      }

      // About the id in use now: Odoo may have replaced the one this call
      // started with, or the user has signed in again since.
      if (!await _checkSessionOnce(await liveSessionId())) {
        await _endSession();
        throw SessionEndedException();
      }
      final retry = await getClientEnsured();
      final result = await action(retry);
      await _persistRotatedSessionId(retry);
      return result;
    }
  }

  /// Whether [e] says the server could not be reached, rather than anything
  /// about the request or the session.
  static bool isNetworkFailure(Object e) =>
      e is NoInternetException ||
      e is ServerUnreachableException ||
      e is SocketException ||
      e is TimeoutException ||
      e is http.ClientException;

  /// Called once the server has ended the active session, to sign the user
  /// out and show the server screen. Registered by the app at start-up.
  static Future<void> Function()? onSessionEnded;

  /// Set while [withoutEndingSession] runs.
  static int _quietDepth = 0;

  /// Shared in-flight check, so concurrent failures ask the server once.
  static Future<bool>? _check;

  /// Shared in-flight sign-out, so concurrent failures sign out once.
  static Future<void>? _ending;

  /// Runs [body] without signing out when a session turns out to be ended:
  /// the call still throws [SessionEndedException], and [body] decides.
  static Future<T> withoutEndingSession<T>(Future<T> Function() body) async {
    _quietDepth++;
    try {
      return await body();
    } finally {
      _quietDepth--;
    }
  }

  /// Asks the server whether the active session still holds, and signs out
  /// if it does not.
  ///
  /// For moments with no call to fail, such as the app coming back to the
  /// foreground after the user logged the device out in Odoo. An unreachable
  /// server, or no one signed in, changes nothing.
  static Future<void> verifySession() async {
    try {
      if (await getCurrentSession() == null) return;
      final sessionId = await liveSessionId();
      if (sessionId.isEmpty) return;
      if (!await _checkSessionOnce(sessionId)) await _endSession();
    } catch (_) {
      // Unreachable is not ended; the next call will tell.
    }
  }

  /// Whether [e] is what Odoo answers a session it no longer has: its
  /// session-expired fault, or an HTML page where JSON was due (its login
  /// page, or a 404 once `db_name` has moved the server to another database).
  static bool _mayBeEndedSession(Object e) =>
      e is OdooSessionExpiredException ||
      e is FormatException ||
      _isAuthError(e) ||
      _isNotFound(e);

  /// Whether [e] is Odoo's JSON "404 Not Found" (`werkzeug.exceptions.NotFound`).
  /// Once `db_name` moves the server to another database, the old session
  /// names no database, so Odoo finds no route for the call and answers 404
  /// instead of "session expired". A genuine 404 passes the session check
  /// and is thrown as before.
  static bool _isNotFound(Object e) {
    if (e is! OdooException) return false;
    final text = e.toString();
    return text.contains('werkzeug.exceptions.NotFound') ||
        text.contains('404 Not Found');
  }

  static Future<bool> _checkSessionOnce(String sessionId) => _check ??=
      _sessionStillValid(sessionId).whenComplete(() => _check = null);

  /// Whether [sessionId] is still the signed-in user's session. Throws when
  /// that can't be told (see [sessionInfoOf]).
  static Future<bool> _sessionStillValid(String sessionId) async {
    final session = await getCurrentSession();
    if (session == null) return false;
    final info = await sessionInfoOf(
      serverUrl: session.serverUrl,
      sessionId: sessionId,
    );
    // The answer is about the account that was in use when it was asked for.
    if (await _switchedSince(session)) throw _serverFailed();
    final uid = info?['uid'];
    if (uid is int && uid > 0 && uid == session.userId) return true;
    // Nor does it say anything about an id that has replaced this one since.
    if (await liveSessionId() != sessionId) throw _serverFailed();
    return false;
  }

  /// Whether the user has switched accounts since [before] was the one in use.
  static Future<bool> _switchedSince(AppSessionData? before) async {
    final now = await getCurrentSession();
    return before != null &&
        now != null &&
        (now.userId != before.userId ||
            now.database != before.database ||
            now.serverUrl != before.serverUrl);
  }

  /// What Odoo at [serverUrl] says of [sessionId], or null once it no longer
  /// has that session: its session-expired fault, or a 404 for a database it
  /// no longer serves.
  ///
  /// Throws when that can't be told: the server cannot be reached, a proxy or
  /// Wi-Fi login page answers in its place, or Odoo reports a fault of its
  /// own. None of those ends a session.
  static Future<Map<String, dynamic>?> sessionInfoOf({
    required String serverUrl,
    required String sessionId,
  }) async {
    final server = Uri.parse(Uri.parse(serverUrl).origin);
    final client = OdooHttpClient();
    try {
      var response = await _askForSession(client, server, sessionId);
      if (response.statusCode == 404) {
        // Odoo 16 and later also answer 404 while PostgreSQL is down. Asked
        // again after the health check, in case it came back in between.
        await _checkDatabaseServer(client, server);
        response = await _askForSession(client, server, sessionId);
        if (response.statusCode == 404) return null;
      }
      if (response.statusCode != 200) throw _serverFailed();

      dynamic answer;
      try {
        answer = jsonDecode(response.body);
      } on FormatException {
        throw _serverFailed();
      }
      final error = answer is Map ? answer['error'] : null;
      if (error is Map && (error['code'] == 100 || error['code'] == 404)) {
        return null;
      }
      final result = answer is Map ? answer['result'] : null;
      if (result is! Map) throw _serverFailed();
      return Map<String, dynamic>.from(result);
    } finally {
      client.close();
    }
  }

  static Future<http.Response> _askForSession(
    http.Client client,
    Uri server,
    String sessionId,
  ) => client
      .post(
        server.replace(path: '/web/session/get_session_info'),
        headers: {
          'Content-Type': 'application/json',
          'Cookie': 'session_id=$sessionId',
          'ngrok-skip-browser-warning': 'true',
          ...skipSessionRotationHeader,
        },
        body: jsonEncode({
          'jsonrpc': '2.0',
          'method': 'call',
          'params': const {},
        }),
      )
      .timeout(const Duration(seconds: 20));

  /// Throws while Odoo at [server] reports that it can't reach PostgreSQL, and
  /// while it is not Odoo that answers: a proxy or tunnel can give a 404 for
  /// every page as long as Odoo is stopped.
  ///
  /// Odoo 15 and older have no health page (404), but they end the session
  /// themselves when PostgreSQL is down.
  static Future<void> _checkDatabaseServer(
    http.Client client,
    Uri server,
  ) async {
    final health = await client
        .get(
          server.replace(
            path: '/web/health',
            queryParameters: const {'db_server_status': '1'},
          ),
        )
        .timeout(const Duration(seconds: 20));
    if (health.statusCode == 200 && _isHealthAnswer(health.body)) return;
    if (health.statusCode == 404 && await _odooAnswers(client, server)) return;
    throw _serverFailed();
  }

  /// Whether [body] is Odoo's health answer. A website that answers in Odoo's
  /// place can give a 200 for every address.
  static bool _isHealthAnswer(String body) {
    try {
      final answer = jsonDecode(body);
      return answer is Map && answer['status'] != null;
    } on FormatException {
      return false;
    }
  }

  /// Whether Odoo itself answers at [server]: every version older than the
  /// health page has this one, with or without a database.
  static Future<bool> _odooAnswers(http.Client client, Uri server) async {
    final response = await client
        .post(
          server.replace(path: '/web/webclient/version_info'),
          headers: {
            'Content-Type': 'application/json',
            'ngrok-skip-browser-warning': 'true',
          },
          body: jsonEncode({
            'jsonrpc': '2.0',
            'method': 'call',
            'params': const {},
          }),
        )
        .timeout(const Duration(seconds: 20));
    try {
      final answer = jsonDecode(response.body);
      final result = answer is Map ? answer['result'] : null;
      return result is Map && result['server_version'] != null;
    } on FormatException {
      return false;
    }
  }

  static ServerUnreachableException _serverFailed() =>
      ServerUnreachableException(
        'Unable to connect to the server. It may be offline or restarting.',
      );

  /// An [OdooSession] carrying only what a request needs: its id.
  static OdooSession _bareSession(String sessionId, String database) =>
      OdooSession(
        id: sessionId,
        userId: 0,
        partnerId: 0,
        userLogin: '',
        userName: '',
        userLang: '',
        userTz: '',
        isSystem: false,
        dbName: database,
        serverVersion: '',
        companyId: 0,
        allowedCompanies: const [],
      );

  static Future<void> _endSession() {
    if (_quietDepth > 0) return Future.value();
    // The session that ended is an account's still being checked, not the one
    // the user is signed in to: whoever is adding it gets the exception.
    if (_suspendPersistence) return Future.value();
    return _ending ??= Future(() async {
      if (await getCurrentSession() == null) return;
      await onSessionEnded?.call();
    }).whenComplete(() => _ending = null);
  }

  /// Ends [sessionId] on the server at [url]. Best effort: the local sign-out
  /// is what signs the user out, so this never throws.
  static Future<void> endServerSession({
    required String url,
    required String database,
    required String sessionId,
  }) async {
    if (url.isEmpty || sessionId.isEmpty) return;
    final client = OdooClient(
      url,
      sessionId: _bareSession(sessionId, database),
      httpClient: OdooHttpClient(),
    );
    try {
      await client.destroySession().timeout(const Duration(seconds: 10));
    } catch (_) {
    } finally {
      client.close();
    }
  }

  /// The id the server accepts for the active session now: the live client's
  /// when it belongs to the signed-in user, else the stored one.
  static Future<String> liveSessionId() async {
    final session = await getCurrentSession();
    if (session == null) return '';
    final live = _client?.sessionId;
    if (live != null && live.id.isNotEmpty && live.userId == session.userId) {
      return live.id;
    }
    return session.sessionId;
  }

  /// The ids Odoo has replaced since the app started, and what with. A session
  /// held on to since before (the one to go back to when an account is
  /// refused) still carries the old one.
  static final Map<String, String> _rotatedIds = {};

  /// [session] under the id Odoo last rotated it to.
  static OdooSession _withLatestId(OdooSession session) {
    var id = session.id;
    for (var next = _rotatedIds[id]; next != null; next = _rotatedIds[id]) {
      id = next;
    }
    return id == session.id ? session : session.updateSessionId(id);
  }

  /// The id Odoo last rotated [sessionId] to.
  static String latestSessionId(String sessionId) =>
      _withLatestId(_bareSession(sessionId, '')).id;

  /// Stores the session id the server rotated to, so the next client built,
  /// the next launch, a switch back to this account and logout use an id the
  /// server still accepts: Odoo rotates it every three hours and deletes the
  /// old one two minutes later.
  ///
  /// Only the id changes, so nothing that keys on the account ([accountKey])
  /// reloads.
  static Future<void> _persistRotatedSessionId(OdooClient client) async {
    final live = client.sessionId;
    final cached = _cachedSession;
    if (live == null || live.id.isEmpty || cached == null) return;
    // The account may have been switched while the request was in flight;
    // only the one this client was built for may have its id replaced.
    if (!identical(client, _client) || live.userId != cached.userId) return;
    await _replaceSessionId(cached.sessionId, live);
  }

  /// Stores the ids Odoo rotates [client]'s session to, starting from [id],
  /// as they arrive: also from calls made straight through the client, and
  /// from clients that are not kept ([_uncachedClient]).
  static void _followRotation(OdooClient client, String id) {
    var stored = id;
    client.sessionStream.listen((_) {
      // Empty by now if that answer said the session expired: the cookie it
      // came with is a new, anonymous one.
      final live = client.sessionId;
      if (live == null || live.id.isEmpty || live.id == stored) return;
      final previous = stored;
      stored = live.id;
      unawaited(_replaceSessionId(previous, live));
    });
  }

  /// Puts [live]'s id wherever [previousId] is stored: the active session and
  /// the saved accounts.
  static Future<void> _replaceSessionId(
    String previousId,
    OdooSession live,
  ) async {
    final id = live.id;
    if (previousId.isEmpty || id == previousId) return;
    try {
      _rotatedIds[previousId] = id;
      final cached = _cachedSession;
      AppSessionData? rotated;
      if (cached != null && cached.sessionId == previousId) {
        rotated = cached.copyWith(
          odooSession: cached.odooSession.updateSessionId(id),
        );
        _cachedSession = rotated;
      }
      if (_client?.sessionId?.id == previousId) {
        // Another client followed the rotation. The kept one must not put the
        // old id back ([_persistRotatedSessionId]).
        _client = null;
        _lastAuthTime = null;
      }
      // Compared first, so an account still being checked, whose id is not
      // stored yet, is not written here.
      final storage = SecureStorageService.instance;
      for (final key in [
        SecureStorageService.currentSessionKey,
        SecureStorageService.accountSessionKey(live.userId, live.dbName),
        if (cached != null)
          SecureStorageService.accountSessionKey(
            cached.userId,
            cached.database,
          ),
      ]) {
        if (await storage.getSessionId(key) == previousId) {
          await storage.storeSessionId(key, id);
        }
      }
      if (rotated != null && !_suspendPersistence) {
        _onSessionRotated?.call(rotated);
      }
    } catch (_) {}
  }

  /// Safe wrapper for callKw with automatic company context injection
  /// This is the recommended method for all RPC calls to ensure proper multi-company support
  static Future<dynamic> safeCallKw(Map<String, dynamic> payload) {
    return callKwWithCompany(payload);
  }

  /// Safe wrapper for callKw WITHOUT company context injection
  /// Use this only for system-level calls that should not be company-filtered
  /// (e.g., fetching company list, user authentication, etc.)
  static Future<dynamic> safeCallKwWithoutCompany(
    Map<String, dynamic> payload,
  ) {
    return callWithSession(
      (client) => client.callKw(payload),
    ).then(OdooBinary.flatten);
  }

  /// Safe wrapper for callRPC
  static Future<dynamic> safeCallRPC(
    String path,
    String method,
    Map<String, dynamic> args,
  ) {
    return callWithSession((client) => client.callRPC(path, method, args));
  }

  /// Fetch the list of allowed companies (id, name) for the current user.
  /// This performs:
  /// 1) Read user's company_ids
  /// 2) search_read on res.company for id, name
  static Future<List<Map<String, dynamic>>> getAllowedCompaniesList() async {
    try {
      final client = await getClientEnsured();
      final session = await getCurrentSession();
      if (session == null) return [];

      // 1) Get the allowed company IDs from the user record
      final info = await _fetchUserCompanies(client, session.userId);
      final ids = (info['company_ids'] as List?)?.cast<int>() ?? [];

      if (ids.isEmpty) {
        // Fallback to current company if allowed list is empty
        final currentId = info['company_id'] as int?;
        if (currentId != null) {
          ids.add(currentId);
        } else {
          return [];
        }
      }

      // 2) Fetch details for ONLY those specific IDs
      final companiesRes = await safeCallKwWithoutCompany({
        'model': 'res.company',
        'method': 'search_read',
        'args': [
          [
            ['id', 'in', ids],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'name'],
          'order': 'name asc',
        },
      });

      if (companiesRes is List) {
        return companiesRes.cast<Map<String, dynamic>>();
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> getCompaniesForDropdown() async {
    final companies = await getAllowedCompaniesList();
    final selectedId = await getSelectedCompanyId();
    return {'companies': companies, 'selectedCompanyId': selectedId};
  }

  /// Make authenticated HTTP request with retry logic
  Future<http.Response> makeAuthenticatedRequest(
    String url, {
    Map<String, dynamic>? body,
  }) async {
    final session = await getCurrentSession();
    if (session == null) {
      throw Exception('No active Odoo session');
    }

    final headers = {
      'Cookie': 'session_id=${await liveSessionId()}',
      'Content-Type': 'application/json',
      'Accept':
          'application/pdf,application/octet-stream,application/json;q=0.9,*/*;q=0.8',
      'X-Requested-With': 'XMLHttpRequest',
      'Referer': '${session.serverUrl}/web',
      'User-Agent': DeviceUserAgent.value,
      ...skipSessionRotationHeader,
    };

    http.Response? lastResponse;
    for (int attempt = 1; attempt <= _maxRetries; attempt++) {
      try {
        final uri = Uri.parse(url);
        final future = body != null
            ? http.post(uri, headers: headers, body: jsonEncode(body))
            : http.get(uri, headers: headers);
        final response = await future.timeout(const Duration(seconds: 20));

        // Check for HTML response (session expired)
        final contentType = response.headers['content-type'] ?? '';
        final isHtml =
            contentType.contains('text/html') ||
            (response.bodyBytes.isNotEmpty &&
                String.fromCharCodes(
                  response.bodyBytes.take(64),
                ).toLowerCase().contains('<!doctype html'));

        if (isHtml && attempt < _maxRetries) {
          // A page where data was due: the server settles whether the
          // session was ended, not a password sign-in.
          if (!await _checkSessionOnce(await liveSessionId())) {
            await _endSession();
            throw SessionEndedException();
          }
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        // Retry on server errors
        if ([502, 503, 504].contains(response.statusCode) &&
            attempt < _maxRetries) {
          lastResponse = response;
          final delay = _baseDelay * attempt;
          await Future.delayed(delay);
          continue;
        }

        return response;
      } catch (e) {
        if (attempt >= _maxRetries || !_isRetryableError(e)) rethrow;
        final delay = _baseDelay * attempt;
        await Future.delayed(delay);
      }
    }

    if (lastResponse != null) return lastResponse;
    throw Exception('Request to $url failed after $_maxRetries attempts');
  }

  static Future<int?> getSelectedCompanyId() async {
    // First check if we have it in the cached session
    final session = await getCurrentSession();
    if (session?.companyId != null) {
      return session!.companyId;
    }

    // Fallback to reading from preferences directly
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt('selected_company_id');
    } catch (_) {
      return null;
    }
  }

  static Future<List<int>> getSelectedAllowedCompanyIds() async {
    // First check if we have it in the cached session
    final session = await getCurrentSession();
    if (session != null && session.allowedCompanyIds.isNotEmpty) {
      return session.allowedCompanyIds;
    }

    // Fallback to reading from preferences directly
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList('selected_allowed_company_ids') ?? [];
      return raw.map((e) => int.tryParse(e) ?? -1).where((e) => e > 0).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> updateCompanySelection({
    required int companyId,
    required List<int> allowedCompanyIds,
  }) async {
    final session = await getCurrentSession();
    if (session == null) {
      return;
    }

    // Ensure selected company is in allowed companies
    List<int> finalAllowedIds = [...allowedCompanyIds];
    if (!finalAllowedIds.contains(companyId)) {
      finalAllowedIds.add(companyId);
    }

    // Update session with new company info
    final updatedSession = session.copyWith(
      selectedCompanyId: companyId,
      allowedCompanyIds: finalAllowedIds,
    );

    _cachedSession = updatedSession;
    await updatedSession.saveToPrefs();

    _onSessionUpdated?.call(updatedSession);
  }

  static Future<void> clearCompanySelection() async {
    final session = await getCurrentSession();
    if (session == null) return;

    final updatedSession = session.copyWith(
      selectedCompanyId: null,
      allowedCompanyIds: [],
    );

    _cachedSession = updatedSession;
    await updatedSession.saveToPrefs();

    _onSessionUpdated?.call(updatedSession);
  }

  /// Call Odoo method with company context
  /// Automatically injects company_id and allowed_company_ids into the request context
  static Future<dynamic> callKwWithCompany(
    Map<String, dynamic> payload, {
    int? companyId,
    List<int>? allowedCompanyIds,
  }) async {
    final map = Map<String, dynamic>.from(payload);

    Map<String, dynamic> kwargs = {};
    final rawKwargs = map['kwargs'];
    if (rawKwargs is Map) {
      kwargs = rawKwargs.map((key, value) => MapEntry(key.toString(), value));
    }

    Map<String, dynamic> ctx = {};
    final rawCtx = kwargs['context'];
    if (rawCtx is Map) {
      ctx = rawCtx.map((key, value) => MapEntry(key.toString(), value));
    }

    // Get company info from parameters, session, or preferences (in that order)
    int? selectedCompany = companyId;
    List<int>? allowed = allowedCompanyIds;

    if (selectedCompany == null || allowed == null) {
      final session = await getCurrentSession();
      selectedCompany ??= session?.companyId ?? await getSelectedCompanyId();
      allowed ??= session?.allowedCompanyIds.isNotEmpty == true
          ? session!.allowedCompanyIds
          : await getSelectedAllowedCompanyIds();
    }

    if (selectedCompany != null) {
      ctx['company_id'] = selectedCompany;

      // The selected company goes FIRST, not appended. Odoo derives
      // `env.company` from `allowed_company_ids[0]` and ignores the
      // `company_id` context key entirely for that purpose. Appending meant
      // that for a user allowed [1, 3] who had selected 3, every call still
      // ran with `env.company` = 1 — so anything the server scopes to the
      // active company silently used the wrong one. `hr`'s
      // `res.users.employee_id`, for instance, is computed as the employee
      // whose `company_id == env.company.id`, which is why it read back as
      // `false` for a user who plainly has an employee record.
      final rest = {...allowed}..remove(selectedCompany);
      ctx['allowed_company_ids'] = <int>[selectedCompany, ...rest];
    }

    kwargs['context'] = ctx;
    map['kwargs'] = kwargs;

    // Odoo 20 reads a binary field as an object rather than a base64 string;
    // handed over as the string every caller expects.
    return OdooBinary.flatten(
      await callWithSession((client) => client.callKw(map)),
    );
  }

  static Future<void> logout() async {
    final session = _cachedSession ?? await getCurrentSession();
    if (session?.userId != null) {
      await SecureStorageService.instance.deletePassword(
        'session_password_${session!.userId}',
      );
    }

    _client = null;
    _cachedSession = null;
    _lastAuthTime = null;

    ConnectivityService.instance.setCurrentServerUrl(null);

    final prefs = await SharedPreferences.getInstance();

    const keysToRemove = [
      'sessionId',
      'userLogin',
      'database',
      'serverUrl',
      'userId',
      'expiresAt',
      'isLoggedIn',
      'selected_company_id',
      'selected_allowed_company_ids',
    ];

    for (final key in keysToRemove) {
      await prefs.remove(key);
    }
    await SecureStorageService.instance.deleteSessionId(
      SecureStorageService.currentSessionKey,
    );

    _onSessionCleared?.call();
  }

  static void clearClientCache() {
    _client = null;
    _lastAuthTime = null;
  }

  static Future<String?> getLastServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('lastServerUrl');
  }

  static Future<String?> getLastDatabase() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('lastDatabase');
  }

  static Future<void> setLastServerInfo({
    required String serverUrl,
    required String database,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lastServerUrl', serverUrl);
    await prefs.setString('lastDatabase', database);
  }
}

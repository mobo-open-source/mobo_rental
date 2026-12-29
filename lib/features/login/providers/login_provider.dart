import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobo_rental/Core/services/database_service.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:mobo_rental/features/login/pages/two_factor_authentication.dart';

import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../Core/services/odoo_http_client.dart';
import '../../../Core/services/odoo_session_manager.dart';
import '../../../Core/services/rental_access_service.dart';
import '../../../Core/services/session_service.dart';
import '../services/odoo_server_database.dart';
import '../utils/server_url_failure.dart';


/// Provider for managing the login flow, including server validation and database fetching.
class LoginProvider with ChangeNotifier {
  GlobalKey<FormState> formKey = GlobalKey<FormState>();
  bool urlCheck = false;
  bool disableFields = false;
  String? database;
  String? errorMessage;

  /// Set by [login] when credentials were valid but the server is missing
  /// the required "Rental" module — the session this attempt would have
  /// created has already been signed out.
  bool moduleMissing = false;

  /// Set by [login] when credentials were valid but the user is a portal
  /// user — the session this attempt would have created has already been
  /// signed out.
  bool accessDenied = false;

  /// Set by [login] when credentials were valid but the Odoo database behind
  /// them has expired — nothing was saved, so there is nothing to sign out of.
  bool databaseExpired = false;
  bool isLoading = false;
  bool isLoadingDatabases = false;
  List<String> dropdownItems = [];

  /// The server hides its database list (`list_db = False`) but picks its own
  /// database (`db_name` / `dbfilter`): there is nothing to choose, and
  /// [login] signs in through [signInOnServerDatabase].
  bool serverPicksDatabase = false;

  /// The server hides its database list and the database is settled without
  /// the user: its own ([serverPicksDatabase]) or the one last signed into on
  /// it, in [database]. The server step shows no database field then.
  bool databaseSettled = false;

  /// Counts the lookups, and the edits that outdate one. The URL is checked
  /// while it is being typed, and a check of a half-typed one can fail long
  /// after the full URL was found: only the latest may report.
  int _databaseCheck = 0;

  OdooClient? client;
  bool obscurePassword = true;
  List<String> _previousUrls = [];
  List<String> get previousUrls => _previousUrls;
  final Map<String, String> _serverDatabaseMap = {};
  bool _disposed = false;
  String _selectedProtocol = 'https://';
  String get selectedProtocol => _selectedProtocol;
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  final TextEditingController urlController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  final OdooClient Function(String)? clientFactory;
  final DatabaseService _databaseService;

  LoginProvider({this.clientFactory, DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService() {
    _loadSavedCredentials();
  }

  /// Resolves the most recently used database for a specific server URL from history.
  String? _resolveSavedDatabaseForUrl(String fullUrl) {
    if (_serverDatabaseMap.containsKey(fullUrl)) {
      return _serverDatabaseMap[fullUrl];
    }

    String alt;
    if (fullUrl.startsWith('https://')) {
      alt = 'http://${fullUrl.substring(8)}';
    } else if (fullUrl.startsWith('http://')) {
      alt = 'https://${fullUrl.substring(7)}';
    } else {
      alt = 'https://$fullUrl';
      if (_serverDatabaseMap.containsKey(alt)) return _serverDatabaseMap[alt];
      alt = 'http://$fullUrl';
      if (_serverDatabaseMap.containsKey(alt)) return _serverDatabaseMap[alt];
      return null;
    }
    if (_serverDatabaseMap.containsKey(alt)) {
      return _serverDatabaseMap[alt];
    }

    String stripSlash(String u) =>
        u.endsWith('/') ? u.substring(0, u.length - 1) : u;
    final noSlash = stripSlash(fullUrl);
    if (_serverDatabaseMap.containsKey(noSlash)) {
      return _serverDatabaseMap[noSlash];
    }
    final altNoSlash = stripSlash(alt);
    if (_serverDatabaseMap.containsKey(altNoSlash)) {
      return _serverDatabaseMap[altNoSlash];
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    urlController.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Toggles whether the password input is obscured or visible.
  void togglePasswordVisibility() {
    obscurePassword = !obscurePassword;
    notifyListeners();
  }

  /// Updates the network protocol (e.g., http or https) prefix.
  void setProtocol(String protocol) {
    _selectedProtocol = protocol;
    notifyListeners();
  }

  /// Drops the current [errorMessage], notifying listeners only if there was one.
  void clearError() {
    if (errorMessage == null) return;
    errorMessage = null;
    notifyListeners();
  }

  /// Updates the loading state and notifies listeners.
  void setLoading(bool value) {
    isLoading = value;
    if (value) {
      disableFields = true;
      errorMessage = null;
    } else {
      disableFields = false;
    }
    _safeNotifyListeners();
  }

  /// Seeds the local URL history from a provided full URL.
  Future<void> seedUrlToHistory(String fullUrl) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (fullUrl.isEmpty) return;
      List<String> urls = prefs.getStringList('previous_server_urls') ?? [];

      String u = fullUrl.endsWith('/')
          ? fullUrl.substring(0, fullUrl.length - 1)
          : fullUrl;

      urls.removeWhere((e) => e == u);
      urls.insert(0, u);
      if (urls.length > 10) {
        urls = urls.take(10).toList();
      }
      await prefs.setStringList('previous_server_urls', urls);
      _previousUrls = urls;
      _safeNotifyListeners();
    } catch (_) {}
  }

  Future<void> _loadSavedCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final historyUrls = prefs.getStringList('previous_server_urls') ?? [];

      final Set<String> orderedUnique = <String>{};

      String _normalize(String url) {
        String u = url.trim();
        if (u.isEmpty) return u;

        if (!u.startsWith('http://') && !u.startsWith('https://')) {
          u = '$_selectedProtocol$u';
        }
        if (u.endsWith('/')) u = u.substring(0, u.length - 1);
        return u;
      }

      /// Adds a unique URL to the persistent history list.
  void addUrl(String? url) {
        if (url == null) return;
        final normalized = _normalize(url);
        if (normalized.isEmpty) return;
        orderedUnique.add(normalized);
      }

      try {
        final lastFromPrefs = prefs.getString('lastServerUrl');

        if (lastFromPrefs != null && lastFromPrefs.isNotEmpty) {
          addUrl(lastFromPrefs);
        } else {
          final lastViaMgr = await OdooSessionManager.getLastServerUrl();
          addUrl(lastViaMgr);
        }
      } catch (_) {}

      try {
        final current = await OdooSessionManager.getCurrentSession();
        addUrl(current?.serverUrl);
      } catch (_) {}

      try {
        final accounts = SessionService.instance.storedAccounts;
        for (final acc in accounts) {
          addUrl(acc['url']?.toString());
          addUrl(acc['serverUrl']?.toString());
        }
      } catch (_) {}

      for (final u in historyUrls) {
        addUrl(u);
      }

      _previousUrls = orderedUnique.toList();

      try {
        final rawMap = prefs.getString('server_db_map');
        if (rawMap != null && rawMap.isNotEmpty) {
          final Map<String, dynamic> decoded = Map<String, dynamic>.from(
            jsonDecode(rawMap),
          );
          decoded.forEach((k, v) {
            if (v is String && v.isNotEmpty) {
              _serverDatabaseMap[k] = v;
            }
          });
        }
      } catch (_) {}

      try {
        final mappingKeys = prefs.getKeys().where(
          (key) => key.startsWith('server_db_'),
        );
        for (final key in mappingKeys) {
          final serverUrl = key.substring(10);
          final dbName = prefs.getString(key);
          if (dbName != null) {
            _serverDatabaseMap[serverUrl] = dbName;
          }
        }
      } catch (_) {}

      final lastServer = prefs.getString('lastServerUrl');
      final lastDb = prefs.getString('lastDatabase');
      if ((lastServer != null && lastServer.isNotEmpty) &&
          (lastDb != null && lastDb.isNotEmpty)) {
        _serverDatabaseMap[lastServer] = lastDb;
      }

      _isInitialized = true;
      _safeNotifyListeners();
    } catch (e) {
      _isInitialized = true;
      _safeNotifyListeners();
    }
  }

  Future<void> _saveCredentials() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fullUrl = getFullUrl();

      List<String> urls = prefs.getStringList('previous_server_urls') ?? [];
      if (fullUrl.isNotEmpty && !urls.contains(fullUrl)) {
        urls.insert(0, fullUrl);
        if (urls.length > 10) {
          urls = urls.take(10).toList();
        }
        await prefs.setStringList('previous_server_urls', urls);
        _previousUrls = urls;
      }

      if (fullUrl.isNotEmpty && database != null && database!.isNotEmpty) {
        await prefs.setString('server_db_$fullUrl', database!);
        _serverDatabaseMap[fullUrl] = database!;

        try {
          final existing = prefs.getString('server_db_map');
          final Map<String, dynamic> map =
              existing != null && existing.isNotEmpty
              ? Map<String, dynamic>.from(jsonDecode(existing))
              : <String, dynamic>{};
          map[fullUrl] = database!;
          await prefs.setString('server_db_map', jsonEncode(map));
        } catch (_) {}
      }
    } catch (e) {}
  }

  String _normalizeUrl(String url) {
    String normalizedUrl = url.trim();
    if (!normalizedUrl.startsWith('http://') &&
        !normalizedUrl.startsWith('https://')) {
      normalizedUrl = '$_selectedProtocol$normalizedUrl';
    }
    if (normalizedUrl.endsWith('/')) {
      normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 1);
    }
    return normalizedUrl;
  }

  /// Returns the complete URL string (e.g., 'https://demo.odoo.com').
  String getFullUrl() {
    final url = urlController.text.trim();
    if (url.isEmpty) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    return '$_selectedProtocol$url';
  }

  /// Parses and returns the protocol part of a full URL.
  String extractProtocol(String fullUrl) {
    if (fullUrl.startsWith('https://')) return 'https://';
    if (fullUrl.startsWith('http://')) return 'http://';
    return _selectedProtocol;
  }

  /// Parses and returns the domain part of a full URL.
  String extractDomain(String fullUrl) {
    if (fullUrl.startsWith('https://')) return fullUrl.substring(8);
    if (fullUrl.startsWith('http://')) return fullUrl.substring(7);
    return fullUrl;
  }

  /// Sets internal state by decomposing a full URL.
  void setUrlFromFullUrl(String fullUrl) {
    final protocol = extractProtocol(fullUrl);
    final domain = extractDomain(fullUrl);
    _selectedProtocol = protocol;
    urlController.text = domain;
  }

  /// Resets the entire login form to its default state.
  void clearForm() {
    _databaseCheck++;
    urlController.clear();
    emailController.clear();
    passwordController.clear();
    database = null;
    dropdownItems.clear();
    serverPicksDatabase = false;
    databaseSettled = false;
    urlCheck = false;
    errorMessage = null;
    isLoading = false;
    isLoadingDatabases = false;
    disableFields = false;
    notifyListeners();
  }

  /// Fetches the list of available databases from the configured server URL.
  Future<void> fetchDatabaseList() async {
    final check = ++_databaseCheck;
    bool outdated() => _disposed || check != _databaseCheck;
    isLoadingDatabases = false;

    if (urlController.text.trim().isEmpty) {
      _resetDatabaseState();
      errorMessage = 'Please enter a server URL first.';
      _safeNotifyListeners();
      return;
    }

    if (!isValidUrl(urlController.text.trim())) {
      _resetDatabaseState();
      errorMessage = 'Please enter a valid server URL.';
      _safeNotifyListeners();
      return;
    }

    final String? previousSelection = database;

    isLoadingDatabases = true;
    urlCheck = false;
    errorMessage = null;

    dropdownItems.clear();
    serverPicksDatabase = false;
    databaseSettled = false;
    _safeNotifyListeners();

    try {
      final baseUrl = _normalizeUrl(urlController.text);

      final List<String> response;
      try {
        response = await Future.any([
          DatabaseService.fetchDatabaseList(baseUrl),
          // Leaves room for a slow first connection (up to 15 s, see
          // DatabaseService) and its retry.
          Future.delayed(const Duration(seconds: 30)).then(
            (_) => throw TimeoutException(
              'Request timed out',
              const Duration(seconds: 30),
            ),
          ),
        ]);
      } on DatabaseListForbiddenException {
        if (outdated()) return;
        if (await _serverPicksDatabase(baseUrl, outdated) ||
            await _useRememberedDatabase(baseUrl, outdated)) {
          return;
        }
        rethrow;
      } on FormatException {
        // Not a JSON answer, e.g. a proxy that blocks `/web/database/*`.
        if (outdated()) return;
        if (await _serverPicksDatabase(baseUrl, outdated) ||
            await _useRememberedDatabase(baseUrl, outdated)) {
          return;
        }
        rethrow;
      }

      if (outdated()) return;

      final dbList = response;
      // An empty list: the server may still pick its own database, or have
      // one remembered.
      if (dbList.isEmpty &&
          (await _serverPicksDatabase(baseUrl, outdated) ||
              await _useRememberedDatabase(baseUrl, outdated))) {
        return;
      }

      if (dbList.isEmpty) {
        errorMessage = 'No databases found on this server.';
        urlCheck = false;
      } else {
        final uniqueDbList = dbList.toSet().toList();
        uniqueDbList.sort((a, b) => a.toString().compareTo(b.toString()));
        dropdownItems = uniqueDbList.map((e) => e.toString()).toList();
        urlCheck = true;

        try {
          final prefs = await SharedPreferences.getInstance();
          if (outdated()) return;
          final fullUrl = getFullUrl();
          if (fullUrl.isNotEmpty) {
            List<String> urls =
                prefs.getStringList('previous_server_urls') ?? [];
            if (!urls.contains(fullUrl)) {
              urls.insert(0, fullUrl);
              if (urls.length > 10) {
                urls = urls.take(10).toList();
              }
              await prefs.setStringList('previous_server_urls', urls);
              _previousUrls = urls;
            }
          }
        } catch (_) {}
        if (outdated()) return;

        final fullUrl = getFullUrl();
        final savedDatabase = _resolveSavedDatabaseForUrl(fullUrl);

        if (savedDatabase != null && dropdownItems.contains(savedDatabase)) {
          database = savedDatabase;
        } else if (previousSelection != null &&
            dropdownItems.contains(previousSelection)) {
          database = previousSelection;
        } else {
          try {
            final lastUrl = await OdooSessionManager.getLastServerUrl();
            final lastDb = await OdooSessionManager.getLastDatabase();
            if (outdated()) return;

            String normalize(String u) {
              String x = u.trim();
              if (x.endsWith('/')) x = x.substring(0, x.length - 1);
              return x;
            }

            bool urlsMatch(String? a, String? b) {
              if (a == null || b == null) return false;
              final A = normalize(a);
              final B = normalize(b);

              String stripProto(String s) =>
                  s.replaceFirst(RegExp('^https?://'), '');
              return stripProto(A) == stripProto(B);
            }

            if (lastUrl != null &&
                lastDb != null &&
                dropdownItems.contains(lastDb) &&
                urlsMatch(lastUrl, fullUrl)) {
              database = lastDb;
            }
          } catch (_) {}

          // Also in place of one kept from another server that this one does
          // not have.
          if (!dropdownItems.contains(database)) {
            database = uniqueDbList.first.toString();
          }
        }
      }
    } catch (e) {
      if (outdated()) return;
      // One classifier for every transport and protocol failure, so an
      // `https://` address for an HTTP-only server says exactly that instead of
      // falling through to a generic "verify the server URL".
      errorMessage = serverUrlErrorMessage(e, scheme: _selectedProtocol);
      _resetDatabaseState();
    } finally {
      if (!outdated()) {
        isLoadingDatabases = false;
        _safeNotifyListeners();
      }
    }
  }

  /// Resets database-specific state when server context changes.
  void _resetDatabaseState() {
    database = null;
    urlCheck = false;
    dropdownItems.clear();
    serverPicksDatabase = false;
    databaseSettled = false;
  }

  /// Outdates the check for the server URL as it was, once the URL is edited,
  /// and drops a database settled for it: the check for the new one settles it
  /// again where it applies. Until then there is no server to go on with.
  void clearSettledDatabase() {
    _databaseCheck++;
    isLoadingDatabases = false;
    urlCheck = false;
    if (databaseSettled) _resetDatabaseState();
    _safeNotifyListeners();
  }

  /// Switches to [serverPicksDatabase] when the server, whose list is hidden or
  /// empty, picks its own database. Returns whether it does; an [outdated]
  /// lookup also returns true and leaves the screen to the latest one.
  Future<bool> _serverPicksDatabase(
    String baseUrl,
    bool Function() outdated,
  ) async {
    // Checked over the same TLS the sign-in itself uses, so this mode is only
    // offered where that sign-in can go through.
    final odooHttp = OdooHttpClient();
    final bool picks;
    try {
      picks = await OdooServerDatabase.serverPicksDatabase(
        baseUrl,
        client: odooHttp,
      );
    } finally {
      odooHttp.close();
    }
    if (outdated()) return true;
    if (!picks) return false;
    _resetDatabaseState();
    serverPicksDatabase = true;
    databaseSettled = true;
    urlCheck = true;
    errorMessage = null;
    return true;
  }

  /// Settles on the database last signed into on [baseUrl]'s server, for a
  /// server that hides its list and picks no database itself. Returns whether
  /// there is one; an [outdated] lookup also returns true and leaves the screen to
  /// the latest one.
  Future<bool> _useRememberedDatabase(
    String baseUrl,
    bool Function() outdated,
  ) async {
    final remembered = await OdooServerDatabase.rememberedDatabase(baseUrl);
    if (outdated()) return true;
    if (remembered == null) return false;
    _resetDatabaseState();
    database = remembered;
    databaseSettled = true;
    urlCheck = true;
    errorMessage = null;
    return true;
  }

  /// Signs in through Odoo's login form on the database a
  /// [serverPicksDatabase] server picks. The returned session is the sign-in
  /// itself, to adopt rather than sign in again by name (see
  /// [OdooServerDatabase.signInOnServerDatabase] for what it throws).
  Future<ServerDatabaseSession> signInOnServerDatabase({
    required String serverUrl,
    required String login,
    required String password,
  }) async {
    final odooHttp = OdooHttpClient();
    try {
      return await OdooServerDatabase.signInOnServerDatabase(
        serverUrl: serverUrl,
        login: login,
        password: password,
        client: odooHttp,
      );
    } finally {
      odooHttp.close();
    }
  }

  String _formatOdooError(OdooException e) {
    final message = e.message.toLowerCase();
    if (message.contains('404') || message.contains('not found')) {
      return 'Server not found. Please verify your server URL is correct and the server is running.';
    } else if (message.contains('403') || message.contains('forbidden')) {
      return 'Access denied. The server may not allow database listing or requires authentication.';
    } else if (message.contains('500') ||
        message.contains('internal server error')) {
      return 'Server error occurred. Please contact your system administrator or try again later.';
    } else if (message.contains('timeout') || message.contains('timed out')) {
      return 'Connection timed out. Please check your internet connection and try again.';
    } else if (message.contains('ssl') || message.contains('certificate')) {
      return 'SSL certificate error. Try using HTTP instead of HTTPS, or contact your administrator.';
    } else if (message.contains('connection refused') ||
        message.contains('refused')) {
      return 'Connection refused. Please verify the server URL and port number are correct.';
    } else {
      return 'Unable to connect to server. Please check your server URL and internet connection.';
    }
  }

  void setDatabase(String? value) {
    database = value;
    notifyListeners();
  }

  /// Performs login using the provided credentials and selected database.
  Future<bool> login(BuildContext context) async {
    if (!(formKey.currentState?.validate() ?? false)) {
      return false;
    }
    if (!serverPicksDatabase && (database == null || database!.isEmpty)) {
      errorMessage = 'Please select a database first.';
      _safeNotifyListeners();
      return false;
    }

    isLoading = true;
    errorMessage = null;
    moduleMissing = false;
    accessDenied = false;
    databaseExpired = false;
    disableFields = true;
    _safeNotifyListeners();

    try {
      final serverUrl = _normalizeUrl(urlController.text);
      final userLogin = emailController.text.trim();
      final password = passwordController.text.trim();

      if (serverUrl.isEmpty || userLogin.isEmpty || password.isEmpty) {
        throw Exception('Please fill in all required fields.');
      }

      // A server that hides its database list names the database it picks
      // only to a signed-in user, so the account signs in through Odoo's
      // login form and that session is kept as the sign-in.
      String? sessionId;
      if (serverPicksDatabase && (database == null || database!.isEmpty)) {
        try {
          final signIn = await signInOnServerDatabase(
            serverUrl: serverUrl,
            login: userLogin,
            password: password,
          );
          database = signIn.database;
          sessionId = signIn.sessionId;
        } on ServerDatabaseTwoFactorRequired {
          // The two-factor screen signs in through the login form itself,
          // which needs no database name, and reads the name back after.
          if (context.mounted) {
            final result = await Navigator.of(context).push<Object?>(
              MaterialPageRoute(
                builder: (_) => TotpPage(
                  protocol: selectedProtocol,
                  serverUrl: serverUrl,
                  database: '',
                  username: userLogin,
                  password: password,
                ),
              ),
            );
            _applyTotpResult(result);
          }
          return false;
        }
      }

      // Nothing is written to the device until this account has passed the
      // module/access checks below, so one this app refuses is never left
      // saved on it.
      OdooSessionManager.beginProvisionalSession();

      final bool loginSuccess;
      try {
        loginSuccess = await OdooSessionManager.loginAndSaveSession(
          serverUrl: serverUrl,
          database: database!,
          userLogin: userLogin,
          password: password,
          sessionId: sessionId,
        );
      } catch (_) {
        await OdooSessionManager.discardProvisionalSession(null);
        rethrow;
      }

      if (!loginSuccess) {
        await OdooSessionManager.discardProvisionalSession(null);
      }

      if (loginSuccess) {
        // Module is checked first: a server missing sale_renting is always
        // reported as that, rather than blamed on the user's own access
        // rights. Portal-user is only checked once the module is confirmed
        // present.
        final accessService = RentalAccessService();

        final rentalInstalled = await accessService.isRentalModuleInstalled();
        if (!rentalInstalled) {
          // There is no prior account to go back to on a fresh sign-in, so
          // the provisional session is dropped outright. It was never
          // written, so nothing is left behind to clean up.
          await OdooSessionManager.discardProvisionalSession(null);
          moduleMissing = true;
          errorMessage = RentalAccessService.moduleMissingMessage;
          return false;
        }

        final isPortal = await accessService.isPortalUser();
        if (isPortal) {
          await OdooSessionManager.discardProvisionalSession(null);
          accessDenied = true;
          errorMessage = RentalAccessService.portalUserMessage;
          return false;
        }

        // Cleared every check — this account may now be written to the
        // device.
        await OdooSessionManager.commitProvisionalSession();

        await _saveCredentials();
        await _setAuthenticationTimestamp();

        try {
          final sessionService = SessionService.instance;
          final currentSession = await OdooSessionManager.getCurrentSession();

          if (currentSession != null) {
            await sessionService.storeAccount(currentSession, password);
          }
        } catch (e) {}

        return true;
      } else {
        errorMessage = 'Login failed. Please check your credentials.';
        return false;
      }
    } on DatabaseExpiredException {
      // By type, ahead of every catch below: its text mentions "database",
      // which the string matching would take for a wrong database name. The
      // session this attempt started was dropped, unsaved, where it was thrown.
      databaseExpired = true;
      errorMessage = DatabaseExpiredException.message;
      return false;
    } on ServerDatabaseSignInException catch (e) {
      errorMessage = e.message;
      return false;
    } on SocketException catch (e) {
      if (e.toString().contains('Network is unreachable')) {
        errorMessage =
            'No internet connection. Please check your network settings.';
      } else if (e.toString().contains('Connection refused')) {
        errorMessage =
            'Server is not responding. Please verify the server URL is correct.';
      } else {
        errorMessage =
            'Network error occurred. Please check your internet connection and server URL.';
      }
      return false;
    } on TimeoutException {
      errorMessage =
          'Connection timed out. The server may be slow or unreachable. Please try again.';
      return false;
    } on OdooException catch (e) {
      final message = e.message.toLowerCase();

      if (message.contains('two factor') ||
          message.contains('two-factor') ||
          message.contains('2fa') ||
          message.contains('totp') ||
          message.contains('token_expired')) {
        if (context.mounted) {
          final result = await Navigator.of(context).push<Object?>(
            MaterialPageRoute(
              builder: (_) => TotpPage(
                protocol: selectedProtocol,
                serverUrl: _normalizeUrl(urlController.text),
                database: database!,
                username: emailController.text.trim(),
                password: passwordController.text.trim(),
              ),
            ),
          );
          _applyTotpResult(result);
        }
        return false;
      }

      if (message.contains('invalid login') ||
          message.contains('access denied')) {
        errorMessage =
            'Incorrect email or password. Please check your login credentials.';
      } else if (message.contains('database')) {
        errorMessage =
            'Database access failed. Please verify the selected database is correct.';
      } else {
        errorMessage = _formatOdooError(e);
      }
      return false;
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('two factor') ||
          errorStr.contains('two-factor') ||
          errorStr.contains('2fa') ||
          errorStr.contains('totp') ||
          errorStr.contains('token_expired') ||
          (errorStr.contains('null') && errorStr.contains('subtype'))) {
        if (context.mounted) {
          final result = await Navigator.of(context).push<Object?>(
            MaterialPageRoute(
              builder: (_) => TotpPage(
                protocol: selectedProtocol,
                serverUrl: _normalizeUrl(urlController.text),
                database: database!,
                username: emailController.text.trim(),
                password: passwordController.text.trim(),
              ),
            ),
          );
          _applyTotpResult(result);
        }
        return false;
      }

      errorMessage = _formatError(e);
      return false;
    } finally {
      isLoading = false;
      disableFields = false;
      _safeNotifyListeners();
    }
  }

  /// Records why the OTP page closed without signing the user in, so the
  /// credentials screen reacts to it as it does to the other refusals.
  void _applyTotpResult(Object? result) {
    if (result == TotpRejection.databaseExpired) {
      databaseExpired = true;
      errorMessage = DatabaseExpiredException.message;
    }
  }

  Future<void> _setAuthenticationTimestamp() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentTime = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt('lastSuccessfulAuth', currentTime);
    } catch (_) {}
  }

  /// Performs basic regex validation of the provided server URL.
  bool isValidUrl(String url) {
    try {
      String urlToValidate = url.trim();
      if (urlToValidate.isEmpty) return false;

      final urlRegExp = RegExp(
        r'^(https?:\/\/)?'
        r'(([a-z\d]([a-z\d-]*[a-z\d])*)\.)+[a-z]{2,}|'
        r'((\d{1,3}\.){3}\d{1,3})'
        r'(\:\d+)?(\/[-a-z\d%_.~+]*)*'
        r'(\?[;&a-z\d%_.~+=-]*)?'
        r'(\#[-a-z\d_]*)?$',
        caseSensitive: false,
      );

      if (!urlRegExp.hasMatch(urlToValidate)) {
        if (urlToValidate.contains(' ') || urlToValidate.contains('!!'))
          return false;
      }

      if (!urlToValidate.startsWith('http://') &&
          !urlToValidate.startsWith('https://')) {
        urlToValidate = '$_selectedProtocol$urlToValidate';
      }
      final uri = Uri.parse(urlToValidate);
      return uri.hasScheme && uri.host.isNotEmpty && !uri.host.contains(' ');
    } catch (e) {
      return false;
    }
  }

  bool get isFormReady {
    return urlController.text.trim().isNotEmpty &&
        emailController.text.trim().isNotEmpty &&
        passwordController.text.trim().isNotEmpty &&
        (serverPicksDatabase || (database != null && database!.isNotEmpty)) &&
        !isLoading &&
        !isLoadingDatabases;
  }

  String _formatError(dynamic e) {
    if (e is OdooException) {
      return _formatOdooError(e);
    }

    final message = e.toString().toLowerCase();
    if (message.contains('socketexception') || message.contains('network')) {
      return 'Network error. Please check your connection.';
    }
    return 'Login failed. Please check your credentials and server settings.';
  }
}
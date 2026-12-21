import 'dart:async';
import 'package:isar_community/isar.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/appsession.dart';
import '../odoo/odoo_binary.dart';
import 'odoo_http_client.dart';
import 'odoo_session_manager.dart';
import 'secure_storage_service.dart';
import '../../features/company/isar_database.dart';
import '../../features/login/models/account_entity.dart';

/// A service that manages the application session and stored accounts.
///
/// It acts as a central hub for session state, account persistence,
/// and coordinate logout operations across the app.
class SessionService extends ChangeNotifier {
  static final SessionService instance = SessionService._internal();
  factory SessionService() => instance;
  SessionService._internal();

  AppSessionData? _currentSession;
  bool _isInitialized = false;
  List<Map<String, dynamic>> _storedAccounts = [];

  AppSessionData? get currentSession => _currentSession;
  bool get isInitialized => _isInitialized;
  bool get hasValidSession => _currentSession != null;
  List<Map<String, dynamic>> get storedAccounts => _storedAccounts;

  /// Initializes the session service and loads stored accounts.
  Future<void> initialize() async {
    if (_isInitialized) return;

    OdooSessionManager.setSessionCallbacks(
      onSessionUpdated: (sessionModel) {
        updateSession(sessionModel);
      },
      onSessionCleared: () {
        clearSession();
      },
      onSessionRotated: adoptRotatedSession,
    );

    // Load current session
    _currentSession = await OdooSessionManager.getCurrentSession();

    // Load stored accounts
    await _loadStoredAccounts();

    // Migrate passwords from SharedPreferences to secure storage
    await _migratePasswordsToSecureStorage();

    // Auto-store current session if not already stored
    if (_currentSession != null) {
      await _autoStoreCurrentSession();
    }

    _isInitialized = true;

    notifyListeners();
  }

  /// Updates the currently active session state.
  void updateSession(AppSessionData newSession) {
    _currentSession = newSession;
    notifyListeners();
  }

  /// Clears the currently active session state.
  void clearSession() {
    _currentSession = null;
    notifyListeners();
  }

  /// Records the id Odoo rotated the active session to. The session manager
  /// has already stored it; listeners are not told, since nothing they show
  /// depends on the id.
  @visibleForTesting
  void adoptRotatedSession(AppSessionData session) {
    _currentSession = session;
  }

  /// Logs out the current user and clears session data.
  ///
  /// Every session the device forgets is ended on the server too: the active
  /// one under the id Odoo last rotated it to, and each saved account's,
  /// which would otherwise stay live in Odoo's Devices list with nothing left
  /// on the device to use or end it. Fired and not awaited: a slow or
  /// unreachable server must not hold up the logout itself.
  Future<void> logout() async {
    try {
      final currentServerUrl = _currentSession?.serverUrl;
      final currentDatabase = _currentSession?.database;
      final ending = await _sessionsToEnd();

      // Clear the session on the backend
      await OdooSessionManager.logout();

      // Clear stored accounts for privacy
      await _clearStoredAccountsData();

      // Clear password caches
      await _clearPasswordCaches();

      // Clear session service state
      clearSession();

      for (final session in ending) {
        unawaited(
          OdooSessionManager.endServerSession(
            url: session['url']!,
            database: session['database']!,
            sessionId: session['sessionId']!,
          ),
        );
      }

      if (currentServerUrl != null && currentServerUrl.isNotEmpty) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('lastServerUrl', currentServerUrl);

          if (currentDatabase != null && currentDatabase.isNotEmpty) {
            await prefs.setString('lastDatabase', currentDatabase);
            // Also save server-database mapping
            await prefs.setString(
              'server_db_$currentServerUrl',
              currentDatabase,
            );
          }

          List<String> urls = prefs.getStringList('previous_server_urls') ?? [];
          if (!urls.contains(currentServerUrl)) {
            urls.insert(0, currentServerUrl);
            if (urls.length > 10) {
              urls = urls.take(10).toList();
            }
            await prefs.setStringList('previous_server_urls', urls);
          }
        } catch (_) {}
      }
    } catch (e, stackTrace) {}
  }

  /// Signs out of the active account only, after the server ended its
  /// session (Odoo's Preferences → Devices → Log out, a password change,
  /// `db_name` moving to another database).
  ///
  /// Unlike [logout], the other saved accounts stay, and the server is not
  /// asked to end a session it already ended.
  Future<void> signOutEndedSession() async {
    try {
      final session =
          _currentSession ?? await OdooSessionManager.getCurrentSession();
      await OdooSessionManager.logout();
      if (session != null) {
        final index = _storedAccounts.indexWhere(
          (account) => _isAccountOf(account, session),
        );
        if (index != -1) {
          await removeStoredAccount(index);
        } else {
          await _purgeAccountSecrets({
            'userId': session.userId.toString(),
            'username': session.userLogin,
            'database': session.database,
          });
        }
      }
    } catch (_) {}
    clearSession();
  }

  /// The sessions [logout] ends on the server: the active one under its live
  /// id, and every saved account's.
  Future<List<Map<String, String>>> _sessionsToEnd() async {
    final ending = <Map<String, String>>[];
    try {
      final session = await OdooSessionManager.getCurrentSession();
      if (session != null) {
        ending.add({
          'url': session.serverUrl,
          'database': session.database,
          'sessionId': await OdooSessionManager.liveSessionId(),
        });
      }
      for (final account in _storedAccounts) {
        if (session != null && _isAccountOf(account, session)) continue;
        ending.add(await _sessionOf(account));
      }
    } catch (_) {}
    return ending;
  }

  /// Whether the stored [account] is [session]'s.
  static bool _isAccountOf(
    Map<String, dynamic> account,
    AppSessionData session,
  ) =>
      (account['userId'] ?? account['id'])?.toString() ==
          session.userId.toString() &&
      (account['serverUrl'] ?? account['url']) == session.serverUrl &&
      account['database'] == session.database;

  /// What [OdooSessionManager.endServerSession] needs of a stored [account].
  /// Its session id is read from secure storage, so before
  /// [_purgeAccountSecrets] or [_clearPasswordCaches] removes it.
  Future<Map<String, String>> _sessionOf(Map<String, dynamic> account) async {
    final userId = account['userId'] ?? account['id'];
    final database = account['database'];
    final sessionId = userId == null || database == null
        ? null
        : await SecureStorageService.instance.getSessionId(
            SecureStorageService.accountSessionKey(userId, database),
          );
    return {
      'url': (account['serverUrl'] ?? account['url'] ?? '').toString(),
      'database': (database ?? '').toString(),
      'sessionId': sessionId ?? '',
    };
  }

  // Account management methods

  /// Internal method to load accounts stored in SharedPreferences and Isar database.
  Future<void> _loadStoredAccounts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> storedAccountsJson =
          prefs.getStringList('stored_accounts') ?? [];

      final spAccounts = storedAccountsJson
          .map((json) {
            try {
              return Map<String, dynamic>.from(jsonDecode(json));
            } catch (_) {
              return null;
            }
          })
          .where((account) => account != null)
          .cast<Map<String, dynamic>>()
          .toList();

      // Also load from Isar
      final isar = await IsarDatabase.instance();
      final isarAccountsCount = await isar.accountEntitys.count();
      if (isarAccountsCount > 0) {
        final isarAccounts = await isar.accountEntitys.where().findAll();
        for (final account in isarAccounts) {
          final accountMap = {
            'id': account.userId,
            'name': account.userName,
            'email': account.userLogin,
            'url': account.url,
            'database': account.dbName,
            'username': account.userLogin,
            'isCurrent':
                account.userId == _currentSession?.userId.toString() &&
                account.url == _currentSession?.serverUrl &&
                account.dbName == _currentSession?.database,
            'lastLogin': account.lastLogin?.toIso8601String(),
            'imageBase64': account.image?.isNotEmpty == true
                ? account.image
                : null,
            'userId': account.userId,
            'userName': account.userName,
            'serverUrl': account.url,
          };

          // Merge: if account already in SP, skip or update?
          // Prefer keeping SP as source of truth for "known" accounts but augment with Isar
          final existsInSp = spAccounts.any(
            (a) =>
                a['id'] == accountMap['id'] &&
                a['url'] == accountMap['url'] &&
                a['database'] == accountMap['database'],
          );
          if (!existsInSp) {
            spAccounts.add(accountMap);
          }
        }
      }

      // Older versions kept each account's session id in this plain-text list:
      // move it to secure storage and drop it from the list.
      var movedSessionIds = false;
      for (final account in spAccounts) {
        final legacy = account.remove('sessionId');
        if (legacy is String && legacy.isNotEmpty) {
          await SecureStorageService.instance.storeSessionId(
            SecureStorageService.accountSessionKey(
              account['userId'] ?? account['id'],
              account['database'],
            ),
            legacy,
          );
        }
        if (legacy != null) movedSessionIds = true;
      }

      _storedAccounts = spAccounts;
      if (movedSessionIds) await _saveStoredAccountsWithRetry();

      // Clean up any duplicate accounts
      await _cleanupDuplicateAccounts();

      notifyListeners();
    } catch (e) {
      _storedAccounts = [];
    }
  }

  Future<void> _autoStoreCurrentSession() async {
    if (_currentSession == null) return;

    final currentExists = _storedAccounts.any(
      (account) =>
          account['userId'] == _currentSession!.userId.toString() &&
          account['serverUrl'] == _currentSession!.serverUrl &&
          account['database'] == _currentSession!.database,
    );

    if (!currentExists) {
      await storeAccount(
        _currentSession!,
        '',
      ); // Store with empty password initially
    }
  }

  Future<void> _cleanupDuplicateAccounts() async {
    final uniqueAccounts = <String, Map<String, dynamic>>{};

    for (final account in _storedAccounts) {
      final userId = account['userId']?.toString() ?? '';
      final serverUrl = account['serverUrl']?.toString() ?? '';
      final database = account['database']?.toString() ?? '';

      if (userId.isEmpty || serverUrl.isEmpty || database.isEmpty) {
        continue;
      }

      final key = '${userId}_${serverUrl}_$database';

      if (!uniqueAccounts.containsKey(key)) {
        uniqueAccounts[key] = account;
      } else {
        final existing = uniqueAccounts[key]!;
        final currentHasPassword =
            account['password']?.toString().isNotEmpty == true;
        final existingHasPassword =
            existing['password']?.toString().isNotEmpty == true;

        if (currentHasPassword && !existingHasPassword) {
          uniqueAccounts[key] = account;
        }
      }
    }

    final originalCount = _storedAccounts.length;
    _storedAccounts = uniqueAccounts.values.toList();

    if (_storedAccounts.length != originalCount) {
      await _saveStoredAccountsWithRetry();
    }
  }

  /// Stores a new account's session and password.
  Future<void> storeAccount(
    AppSessionData session,
    String password, {
    bool markAsCurrent = true,
  }) async {
    try {
      String? imageBase64;
      // Prefer the userName from the session object as the primary source
      String userDisplayName =
          (session.userName.isNotEmpty && session.userName != 'false')
          ? session.userName
          : session.userLogin;

      // Try to fetch user details including image
      try {
        // Create a fresh client scoped to THIS specific session, not the
        // globally active one. This prevents using the wrong user's session
        // when multiple accounts are stored in sequence.
        final OdooClient client = OdooClient(
          session.serverUrl,
          sessionId: session.odooSession,
          httpClient: OdooHttpClient(),
        );

        {
          // `image_1920` is an object on Odoo 20, a base64 string before it.
          final userDetails = OdooBinary.flatten(
            await client.callKw({
              'model': 'res.users',
              'method': 'read',
              'args': [
                [session.userId],
                ['name', 'image_1920'],
              ],
              'kwargs': {},
            }),
          );

          if (userDetails is List && userDetails.isNotEmpty) {
            final user = userDetails.first as Map;
            final n = user['name'];
            if (n != null && n != false) {
              userDisplayName = n.toString();
            }
            final img = user['image_1920'];
            if (img != null && img != false) {
              imageBase64 = img.toString();
            }
          }
        }
      } catch (e) {}

      // Create account data (WITHOUT password - stored securely)
      final accountData = {
        'id': session.userId.toString(),
        'name': userDisplayName,
        'email': session.userLogin,
        'url': session.serverUrl.trim(),
        'database': session.database,
        'username': session.userLogin,
        'isCurrent': markAsCurrent,
        'lastLogin': DateTime.now().toIso8601String(),
        'imageBase64': imageBase64?.isNotEmpty == true ? imageBase64 : null,
        // Keep compatibility fields
        'userId': session.userId.toString(),
        'userName': userDisplayName,
        'serverUrl': session.serverUrl,
        // DON'T store the password or session id here - use secure storage
      };

      // Mark all other accounts as not current only if this account is being marked as current
      if (markAsCurrent) {
        for (var account in _storedAccounts) {
          account['isCurrent'] = false;
        }
      }

      // Check if account already exists
      final existingIndex = _storedAccounts.indexWhere(
        (account) =>
            account['id'] == accountData['id'] &&
            account['url'] == accountData['url'] &&
            account['database'] == accountData['database'],
      );

      if (existingIndex != -1) {
        _storedAccounts[existingIndex] = accountData;
      } else {
        _storedAccounts.insert(0, accountData);
      }

      await _saveStoredAccountsWithRetry();

      await SecureStorageService.instance.storeSessionId(
        SecureStorageService.accountSessionKey(
          session.userId,
          session.database,
        ),
        session.sessionId,
      );

      // Store password with multiple patterns
      if (password.isNotEmpty) {
        await _storePasswordWithMultiplePatterns(session, password);
      }

      notifyListeners();
    } catch (e) {
      rethrow;
    }
  }

  /// Internal helper to store a session password under multiple key patterns.
  Future<void> _storePasswordWithMultiplePatterns(
    AppSessionData session,
    String password,
  ) async {
    if (password.isEmpty) return;

    try {
      final secureStorage = SecureStorageService.instance;

      // Store password with multiple patterns for reliable retrieval
      await secureStorage.storePassword(
        'password_${session.userId}_${session.database}',
        password,
      );
      await secureStorage.storePassword(
        'password_${session.userLogin}_${session.database}',
        password,
      );
    } catch (e) {}
  }

  /// Attempts to retrieve a stored password using several known key patterns.
  Future<String?> retrievePasswordWithMultiplePatterns(
    Map<String, dynamic> accountData,
  ) async {
    try {
      final secureStorage = SecureStorageService.instance;
      final userId = accountData['id'] ?? accountData['userId'];
      final username = accountData['username'] ?? accountData['email'];
      final database = accountData['database'];

      // Standardized password patterns
      List<String> passwordKeys = [
        'password_${userId}_$database',
        'password_${username}_$database',
      ];

      // Try each password key pattern
      for (String key in passwordKeys) {
        final password = await secureStorage.getPassword(key);
        if (password != null && password.isNotEmpty) {
          return password;
        }
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  Future<void> _saveStoredAccountsWithRetry() async {
    int maxRetries = 3;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      try {
        final prefs = await SharedPreferences.getInstance();

        // JSON encode accounts
        final updatedAccountsJson = _storedAccounts
            .map((account) => jsonEncode(account))
            .toList();

        await prefs.setStringList('stored_accounts', updatedAccountsJson);

        return; // Success
      } catch (e) {
        if (attempt == maxRetries) {
        } else {
          await Future.delayed(Duration(milliseconds: 100 * attempt));
        }
      }
    }
  }

  /// Removes a saved account and everything kept for it.
  ///
  /// With [endServerSession] its session is ended on the server too (fired
  /// and not awaited), since nothing on the device could end it once it is
  /// gone.
  Future<void> removeStoredAccount(
    int accountIndex, {
    bool endServerSession = false,
  }) async {
    if (accountIndex < 0 || accountIndex >= _storedAccounts.length) {
      return;
    }

    final accountData = _storedAccounts[accountIndex];
    final session = endServerSession ? await _sessionOf(accountData) : null;

    _storedAccounts.removeAt(accountIndex);
    await _saveStoredAccountsWithRetry();
    await _purgeAccountSecrets(accountData);
    await _removeAccountEntity(accountData);
    notifyListeners();

    if (session != null) {
      unawaited(
        OdooSessionManager.endServerSession(
          url: session['url']!,
          database: session['database']!,
          sessionId: session['sessionId']!,
        ),
      );
    }
  }

  /// Updates the current account's cached name/avatar in the stored-accounts
  /// list, so the Switch Account list reflects a profile edit right away
  /// instead of only picking it up on the next full login (storeAccount()
  /// is what normally fetches/caches these, and nothing previously called it
  /// again after a profile edit).
  Future<void> updateCurrentAccountDisplay({
    String? name,
    String? imageBase64,
  }) async {
    if (_currentSession == null) return;
    if (name == null && imageBase64 == null) return;

    final index = _storedAccounts.indexWhere(
      (account) =>
          account['userId'] == _currentSession!.userId.toString() &&
          account['serverUrl'] == _currentSession!.serverUrl &&
          account['database'] == _currentSession!.database,
    );
    if (index == -1) return;

    final current = _storedAccounts[index];
    final unchanged =
        (name == null || current['name'] == name) &&
        (imageBase64 == null || current['imageBase64'] == imageBase64);
    if (unchanged) return;

    if (name != null) {
      current['name'] = name;
      current['userName'] = name;
    }
    if (imageBase64 != null) {
      current['imageBase64'] = imageBase64;
    }

    await _saveStoredAccountsWithRetry();
    notifyListeners();
  }

  /// Deletes the secure-storage password entries for one removed account.
  ///
  /// storeAccount() writes the password under both the userId and
  /// username/email key patterns, so both must be cleared or the old
  /// password would silently resurface via
  /// retrievePasswordWithMultiplePatterns() if the same account is added
  /// again, or if a different account later reuses the same id/database.
  Future<void> _purgeAccountSecrets(Map<String, dynamic> accountData) async {
    try {
      final userId = accountData['id'] ?? accountData['userId'];
      final username = accountData['username'] ?? accountData['email'];
      final database = accountData['database'];
      if (database == null) return;

      final secureStorage = SecureStorageService.instance;
      if (userId != null) {
        await secureStorage.deletePassword('password_${userId}_$database');
        await secureStorage.deleteSessionId(
          SecureStorageService.accountSessionKey(userId, database),
        );
      }
      if (username != null) {
        await secureStorage.deletePassword('password_${username}_$database');
      }
    } catch (e) {}
  }

  /// Deletes the Isar AccountEntity row (if any) matching a removed account,
  /// so a stale row can't resurrect it on the next _loadStoredAccounts() merge.
  Future<void> _removeAccountEntity(Map<String, dynamic> accountData) async {
    try {
      final userId = (accountData['id'] ?? accountData['userId'])?.toString();
      final serverUrl = (accountData['url'] ?? accountData['serverUrl'])
          ?.toString();
      final database = accountData['database']?.toString();
      if (userId == null || serverUrl == null || database == null) return;

      final isar = await IsarDatabase.instance();
      final matches = await isar.accountEntitys
          .filter()
          .userIdEqualTo(userId)
          .urlEqualTo(serverUrl)
          .dbNameEqualTo(database)
          .findAll();
      if (matches.isEmpty) return;

      await isar.writeTxn(() async {
        for (final match in matches) {
          await isar.accountEntitys.delete(match.id);
        }
      });
    } catch (e) {}
  }

  /// Directly updates the active session without triggering a full re-authentication.
  Future<bool> updateSessionDirectly(AppSessionData newSession) async {
    try {
      // Update the current session
      _currentSession = newSession;

      // Update OdooSessionManager
      await OdooSessionManager.updateSession(newSession);

      // Also store this session as the active one in SharedPreferences for compatibility
      final prefs = await SharedPreferences.getInstance();
      try {
        // We use a custom JSON format here as expected by some walkthrough patterns
        await prefs.setString(
          'session_data',
          jsonEncode({
            'user_login': newSession.userLogin,
            'server_url': newSession.serverUrl,
            'database': newSession.database,
            'user_id': newSession.userId,
            // Add other relevant fields if available in toJson() or manually
          }),
        );
      } catch (e) {}

      // Notify listeners
      notifyListeners();

      return true;
    } catch (e) {
      return false;
    }
  }

  /// Switches the active session to a different stored account.
  Future<bool> switchToAccount(AppSessionData newSession) async {
    return await updateSessionDirectly(newSession);
  }

  // Legacy method for compatibility with login provider
  Future<void> updateAccountCredentials(
    String username,
    String password,
  ) async {
    if (_currentSession != null) {
      await _storePasswordWithMultiplePatterns(_currentSession!, password);
    }
  }

  Future<void> _clearStoredAccountsData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('stored_accounts');
      _storedAccounts = [];
    } catch (e) {}
  }

  /// Clears all secure password storage.
  Future<void> _clearPasswordCaches() async {
    try {
      // Clear all passwords from secure storage
      await SecureStorageService.instance.clearAll();
    } catch (e) {}
  }

  /// Migrate passwords from SharedPreferences to secure storage
  Future<void> _migratePasswordsToSecureStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Check if migration already done
      if (prefs.getBool('passwords_migrated') == true) {
        return;
      }

      final secureStorage = SecureStorageService.instance;
      int migratedCount = 0;

      // Migrate all password keys from SharedPreferences
      final allKeys = prefs.getKeys();
      for (final key in allKeys) {
        if (key.startsWith('password_')) {
          final password = prefs.getString(key);
          if (password != null && password.isNotEmpty) {
            await secureStorage.storePassword(key, password);
            await prefs.remove(key);
            migratedCount++;
          }
        }
      }

      // Mark migration as complete
      await prefs.setBool('passwords_migrated', true);
    } catch (e) {}
  }
}

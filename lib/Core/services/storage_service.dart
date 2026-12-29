import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:odoo_rpc/odoo_rpc.dart';

/// Reads and writes the session and the saved accounts on the device.
class StorageService {
  /// Persists a core Odoo session object to shared preferences.
  Future<void> saveSession(OdooSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('userId', session.userId);
    await prefs.setInt('partnerId', session.partnerId);
    await prefs.setString('userLogin', session.userLogin);
    await prefs.setString('userName', session.userName);
    await prefs.setString('userLang', session.userLang);
    await prefs.setString('userTz', session.userTz);
    await prefs.setBool('isSystem', session.isSystem);
    await prefs.setString('dbName', session.dbName);
    await prefs.setString('serverVersion', session.serverVersion);
    await prefs.setInt('companyId', session.companyId);
  }

  /// Saves basic login state and credentials to shared preferences.
  Future<void> saveLoginState({
    required bool isLoggedIn,
    required String database,
    required String url,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLoggedIn', isLoggedIn);
    await prefs.setString('dbName', database);
    await prefs.setString('uri', url);
  }

  /// Retrieves the persisted login status and credentials.
  Future<Map<String, dynamic>> getLoginStatus() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'isLoggedIn': prefs.getBool('isLoggedIn') ?? false,
      'logoutAction': prefs.getBool('logoutAction') ?? false,
      'dbName': prefs.getString('dbName') ?? '',
      'uri': prefs.getString('uri') ?? '',
    };
  }

  static const _accountsKey = 'loggedInAccounts';

  /// Adds or updates an account in the stored accounts list.
  Future<void> saveAccount(Map<String, dynamic> account) async {
    final prefs = await SharedPreferences.getInstance();
    final accounts = await getAccounts();

    accounts.removeWhere((a) =>
        a['userId'].toString() == account['userId'].toString() &&
        a['uri'] == account['uri'] &&
        a['dbName'] == account['dbName']);

    accounts.add(account);

    await prefs.setString(_accountsKey, jsonEncode(accounts));
  }

  /// Retrieves the list of all stored accounts.
  Future<List<Map<String, dynamic>>> getAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    final accountsJson = prefs.getString(_accountsKey);
    if (accountsJson == null) return [];
    try {
      final decoded = jsonDecode(accountsJson) as List<dynamic>;
      return decoded.cast<Map<String, dynamic>>();
    } catch (e) {
      return [];
    }
  }

  /// Clears the list of stored accounts from shared preferences.
  Future<void> clearAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accountsKey);
  }
}


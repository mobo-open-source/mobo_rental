import 'package:flutter/material.dart';
import 'package:mobo_rental/features/home/screens/home_screen.dart';
import 'package:mobo_rental/features/routing/page_transition.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:mobo_rental/Core/utils/module_missing_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'shared/widgets/loaders/loading_indicator.dart';
import 'features/login/pages/server_setup_screen.dart';
import 'features/login/pages/app_lock_screen.dart';
import 'Core/services/session_service.dart';
import 'Core/services/odoo_session_manager.dart';
import 'Core/services/rental_access_service.dart';
import 'Core/services/biometric_context_service.dart';

import 'Core/services/connectivity_service.dart';

/// Why [AppEntry] signs the saved account out.
enum _Refusal { databaseExpired, moduleMissing, portalUser }

/// The entry point for authenticated/unauthenticated routing.
///
/// Handles biometric authentication, session validation, and checks for
/// required Odoo modules before navigating to the appropriate screen.
class AppEntry extends StatefulWidget {
  /// Whether to skip the biometric authentication step.
  final bool skipBiometric;

  const AppEntry({super.key, this.skipBiometric = false});

  @override
  State<AppEntry> createState() => _AppEntryState();
}

class _AppEntryState extends State<AppEntry> {
  late Future<Map<String, dynamic>> _initFuture;
  bool _moduleDialogShown = false;

  @override
  void initState() {
    super.initState();
    ConnectivityService.instance.startMonitoring();
    _initFuture = _checkAuthStatus();
  }

  Future<Map<String, dynamic>> _checkAuthStatus() async {
    try {
      await SessionService.instance.initialize();

      final prefs = await SharedPreferences.getInstance();
      final session = SessionService.instance.currentSession;
      final isLoggedIn = session != null;
      final biometricEnabled = prefs.getBool('biometric_enabled') ?? false;

      bool sessionValid = false;
      bool signedOut = false;
      bool moduleMissingOnResume = false;
      bool databaseExpiredOnResume = false;
      bool sessionEnded = false;

      if (isLoggedIn) {
        sessionValid = await OdooSessionManager.isSessionValid();

        if (sessionValid) {
          try {
            // A server that never answers must not keep the app on the loader.
            // Nothing is signed out in there, so an answer that comes too late
            // changes nothing.
            final refusal = await _refusalByServer().timeout(_serverLimit);

            // Undone right here rather than left for a dialog button to do
            // later — otherwise `isLoggedIn` stays true in prefs and every
            // subsequent app start re-hits and re-shows the same failure
            // forever with nothing the user can do about it. Only the current
            // account is signed out — the other saved accounts stay, and each
            // is checked again when it is switched to.
            if (refusal != null) {
              await OdooSessionManager.logout();
              signedOut = true;
              databaseExpiredOnResume = refusal == _Refusal.databaseExpired;
              moduleMissingOnResume = refusal == _Refusal.moduleMissing;
              if (refusal == _Refusal.portalUser) {
                RentalAccessService.setPendingSignOutMessage(
                  RentalAccessService.portalUserMessage,
                );
              }
            } else {
              final currentSession =
                  await OdooSessionManager.getCurrentSession();
              if (currentSession != null) {
                await SessionService.instance
                    .storeAccount(
                      currentSession,
                      currentSession.password,
                      markAsCurrent: true,
                    )
                    .timeout(const Duration(seconds: 5));
              }
            }
          } on SessionEndedException {
            // Already signed out by the session manager's handler.
            sessionEnded = true;
          } catch (_) {
            // A server that failed to answer says nothing about the session,
            // the module or the access: the app opens as usual.
          }
        }
      }

      final finalResult = {
        'isLoggedIn': isLoggedIn && sessionValid && !signedOut && !sessionEnded,
        'biometricEnabled': biometricEnabled,
        'moduleMissingOnResume': moduleMissingOnResume,
        'databaseExpiredOnResume': databaseExpiredOnResume,
        'sessionEnded': sessionEnded,
      };

      return finalResult;
    } catch (e) {
      return {
        'isLoggedIn': false,
        'biometricEnabled': false,
        'moduleMissingOnResume': false,
        'databaseExpiredOnResume': false,
      };
    }
  }

  /// How long the server may take to answer the start-up checks.
  static const Duration _serverLimit = Duration(seconds: 16);

  /// Why the signed-in account can't be used any more, or null when it can.
  ///
  /// Re-validated on every resume, not only at login time: an admin may have
  /// uninstalled the module or revoked this user's access while the session
  /// was still active on the device.
  Future<_Refusal?> _refusalByServer() async {
    // Through the session manager, so a session the server ended while the
    // app was closed signs out here rather than at the first screen.
    final sessionInfo = await OdooSessionManager.safeCallRPC(
      '/web/session/get_session_info',
      'call',
      {},
    );

    // Judged on the answer just received, ahead of the module/access probes,
    // so an expired database is never mistaken for a missing module.
    if (sessionInfo is Map &&
        DatabaseExpiry.hasExpired(sessionInfo['expiration_date'])) {
      return _Refusal.databaseExpired;
    }

    final accessService = RentalAccessService();
    if (!await accessService.isRentalModuleInstalled()) {
      return _Refusal.moduleMissing;
    }
    return await accessService.isPortalUser() ? _Refusal.portalUser : null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _initFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: LoadingIndicator()));
        }

        if (!snapshot.hasData) {
          return const ServerSetupScreen();
        }

        final isLoggedIn = snapshot.data!['isLoggedIn'] as bool;
        final biometricEnabled = snapshot.data!['biometricEnabled'] as bool;
        final moduleMissingOnResume =
            snapshot.data!['moduleMissingOnResume'] as bool? ?? false;
        final databaseExpiredOnResume =
            snapshot.data!['databaseExpiredOnResume'] as bool? ?? false;
        final sessionEnded = snapshot.data!['sessionEnded'] as bool? ?? false;

        if (sessionEnded) {
          return const ServerSetupScreen(
            initialError: SessionEndedException.userMessage,
          );
        }

        final biometricContext = BiometricContextService();
        final shouldSkipBiometric =
            widget.skipBiometric || biometricContext.shouldSkipBiometric;

        if (biometricEnabled && isLoggedIn && !shouldSkipBiometric) {
          return AppLockScreen(
            onAuthenticationSuccess: () {
              Navigator.pushReplacement(
                context,
                dynamicRoute(context, const AppEntry(skipBiometric: true)),
              );
            },
          );
        }

        // The account was already signed out in `_checkAuthStatus` above —
        // this dialog is just a notification, so its own button only needs
        // to close it, not sign anything out itself.
        if (moduleMissingOnResume) {
          if (!_moduleDialogShown) {
            _moduleDialogShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              showModuleMissingDialog(context);
            });
          }
          return const ServerSetupScreen();
        }

        // Signed out in `_checkAuthStatus` above, like the module case — the
        // URL screen carries the reason, since that is where a different
        // server or database can be picked.
        if (databaseExpiredOnResume) {
          return const ServerSetupScreen(
            initialError: DatabaseExpiredException.message,
          );
        }

        if (isLoggedIn) {
          return const HomeScreen(initialIndex: 0);
        }

        return const ServerSetupScreen();
      },
    );
  }
}

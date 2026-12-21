import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobo_rental/features/customer/providers/customer_form_provider.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/home/provider/company_provider.dart';
import 'package:mobo_rental/app_entry.dart';
import 'package:mobo_rental/Core/providers/logout_view_model.dart';
import 'package:mobo_rental/Core/services/device_user_agent.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/session_service.dart';
import 'package:mobo_rental/Core/services/http_client_override.dart';
import 'package:mobo_rental/Core/theme/theme_provider.dart';
import 'package:mobo_rental/Core/utils/clear_provders.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/features/login/pages/app_lock_screen.dart';
import 'package:mobo_rental/Core/services/biometric_service.dart';
import 'package:mobo_rental/features/login/pages/credentials_screen.dart';
import 'package:mobo_rental/features/login/pages/server_setup_screen.dart';
import 'package:mobo_rental/features/profile/providers/profile_provider.dart';
import 'package:mobo_rental/features/settings/providers/settings_provider.dart';
import 'package:mobo_rental/features/products/provider/currency_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/features/home/provider/navigation_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/dashboard/screens/dashboard_screen.dart';
import 'package:mobo_rental/features/home/screens/home_screen.dart';
import 'package:mobo_rental/features/schedule_rental/provider/rental_schedule_provider.dart';
import 'package:mobo_rental/features/splash_screen/splash_screen.dart';
import 'package:mobo_rental/Core/utils/constants/colors.dart';
import 'package:mobo_rental/Core/utils/constants/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'Core/navigation/global_keys.dart';
import 'Core/services/review_service.dart';

/// The entry point of the Mobo Rental application.
///
/// Initializes Flutter bindings, sets up global HTTP client defaults,
/// and runs the [MyApp] widget.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Global HTTP client defaults (timeouts); certificates are verified.
  HttpOverrides.global = CustomHttpOverrides();

  // Before the first request, so Odoo's Devices list names this phone.
  await DeviceUserAgent.init();

  runApp(const MyApp());
}

/// The root widget of the application.
///
/// Provides global providers for state management and builds the [MaterialApp]
/// with internationalization, themes, and routing.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  /// How long the app may stay in the background before it asks to unlock again.
  static const Duration _relockAfter = Duration(seconds: 30);

  DateTime? _backgroundedAt;
  bool _lockShown = false;

  @override
  void initState() {
    super.initState();
    OdooSessionManager.onSessionEnded = _onSessionEnded;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    OdooSessionManager.onSessionEnded = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        // `inactive` is ignored: it also fires for permission dialogs and the
        // system biometric prompt, which are not the user leaving the app.
        if (!BiometricService.isAuthenticating) {
          _backgroundedAt ??= DateTime.now();
        }
      case AppLifecycleState.resumed:
        final since = _backgroundedAt;
        _backgroundedAt = null;
        if (since != null) {
          // The session may have been ended in Odoo while the app was away
          // (Preferences → Devices → Log out); land on the server screen now
          // rather than at the next refresh.
          unawaited(OdooSessionManager.verifySession());
        }
        if (since != null && DateTime.now().difference(since) >= _relockAfter) {
          _lockIfRequired();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// The server ended the session (Odoo's Preferences → Devices → Log out, a
  /// password change, `db_name` moving to another database): sign out of
  /// that account and open the server screen with the reason.
  ///
  /// The same steps as the logout dialog, except the server-side end (the
  /// server already did it) and the other saved accounts, which stay.
  Future<void> _onSessionEnded() async {
    await SessionService.instance.signOutEndedSession();
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => const ServerSetupScreen(
          initialError: SessionEndedException.userMessage,
        ),
      ),
      (_) => false,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      resetAllAppProviders(context);
      context.read<CompanyProvider>().resetCompanyProvider();
    });
  }

  /// Puts the lock screen on top of whatever the user was doing, so an
  /// unfinished form survives the unlock instead of being rebuilt.
  Future<void> _lockIfRequired() async {
    if (_lockShown || BiometricService.isAuthenticating) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool('biometric_enabled') ?? false;
      if (!enabled || SessionService.instance.currentSession == null) return;

      final navigator = navigatorKey.currentState;
      if (navigator == null || _lockShown) return;
      _lockShown = true;
      await navigator.push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (routeContext) => PopScope(
            canPop: false,
            child: AppLockScreen(
              onAuthenticationSuccess: () => Navigator.of(routeContext).pop(),
            ),
          ),
        ),
      );
    } catch (_) {
      // A failure to show the lock must never block the app.
    } finally {
      _lockShown = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => ProfileProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LogoutViewModel()),
        ChangeNotifierProvider<SessionService>.value(
          value: SessionService.instance,
        ),

        // Provide CompanyProvider globally and initialize companies on app start
        ChangeNotifierProvider<NavigationProvider>(
          create: (context) => NavigationProvider(),
        ),
        ChangeNotifierProvider<DashboardProvider>(
          create: (context) => DashboardProvider(),
        ),

        ChangeNotifierProvider<UserProvider>(
          create: (context) => UserProvider(),
        ),
        ChangeNotifierProvider<CreateRentalProvider>(
          create: (context) => CreateRentalProvider(),
        ),

        ChangeNotifierProvider<RentalOrderProvider>(
          create: (context) => RentalOrderProvider(),
        ),
        ChangeNotifierProvider<RentalScheduleProvider>(
          create: (context) => RentalScheduleProvider(),
        ),
        ChangeNotifierProvider<CurrencyProvider>(
          create: (context) => CurrencyProvider(),
        ),
        ChangeNotifierProvider<ProductProvider>(
          create: (context) => ProductProvider(),
        ),
        ChangeNotifierProvider<CustomerFormProvider>(
          create: (context) => CustomerFormProvider(),
        ),
        ChangeNotifierProvider<CustomerProvider>(
          create: (context) => CustomerProvider(),
        ),
        ChangeNotifierProvider<CompanyProvider>(
          create: (context) => CompanyProvider()..initialize(),
        ),
      ],

      child: Consumer<ThemeProvider>(
        builder: (context, provider, child) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            title: 'Mobo Rental App',
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: provider.themeMode,
            navigatorKey: navigatorKey,
            scaffoldMessengerKey: scaffoldMessengerKey,
            routes: {
              '/server_setup': (_) => const ServerSetupScreen(),
              '/home': (_) => const HomeScreen(initialIndex: 0),
            },
            // Entry decides between login flow and home based on saved session
            home: const SplashScreen(),
            onGenerateRoute: (settings) {
              if (settings.name == '/login') {
                final args = settings.arguments as Map<String, dynamic>?;
                return MaterialPageRoute(
                  builder: (_) => CredentialsScreen(
                    url: (args?['url'] ?? '') as String,
                    database: (args?['database'] ?? '') as String,
                  ),
                );
              }
              return null;
            },
          );
        },
      ),
    );
  }
}

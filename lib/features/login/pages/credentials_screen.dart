import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/app_entry.dart';
import 'package:mobo_rental/features/login/pages/reset_password_screen.dart';
import 'package:mobo_rental/features/login/pages/two_factor_authentication.dart';

import 'package:provider/provider.dart';
import '../../../shared/widgets/loaders/loading_widget.dart';
import '../providers/login_provider.dart';
import '../services/odoo_server_database.dart';
import 'login_layout.dart';
import '../../../Core/models/appsession.dart';
import '../../../Core/services/session_service.dart';
import '../../../Core/services/odoo_session_manager.dart';
import '../../../Core/services/rental_access_service.dart';
import '../../../Core/services/biometric_context_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../Core/services/haptics_service.dart';
import '../../../Core/utils/clear_provders.dart';
import '../../../Core/utils/database_expiry.dart';
import '../../../Core/utils/module_missing_dialog.dart';
import '../../../shared/widgets/dialogs/access_denied_dialog.dart';

/// Screen for entering user credentials (Email/Password) for authentication.
class CredentialsScreen extends StatefulWidget {
  final String url;
  final String database;
  final bool isAddingAccount;
  final String? prefilledUsername;
  final LoginProvider? provider;

  /// True when the server-setup screen pushed this one, so it is the route
  /// directly beneath. Passed explicitly rather than guessed from the
  /// navigator: a refusal that belongs on that screen — an expired database —
  /// is handed back to it only when it is really there.
  final bool fromServerSetup;

  /// The server hides its database list and picks its own database, so
  /// [database] is empty and the name is learnt while signing in.
  final bool serverPicksDatabase;

  const CredentialsScreen({
    super.key,
    required this.url,
    required this.database,
    this.isAddingAccount = false,
    this.prefilledUsername,
    this.provider,
    this.fromServerSetup = false,
    this.serverPicksDatabase = false,
  });

  @override
  State<CredentialsScreen> createState() => _CredentialsScreenState();
}

class _CredentialsScreenState extends State<CredentialsScreen> {
  late LoginProvider _provider;

  bool _shouldValidate = false;

  bool emailHasError = false;
  bool passwordHasError = false;

  String? inlineError;

  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _provider = widget.provider ?? LoginProvider();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _provider.urlController.text = widget.url;
      _provider.serverPicksDatabase = widget.serverPicksDatabase;
      _provider.setDatabase(widget.database);

      if (widget.prefilledUsername != null &&
          widget.prefilledUsername!.isNotEmpty) {
        _provider.emailController.text = widget.prefilledUsername!;
      }

      if (mounted) {
        if (_provider.emailController.text.isEmpty) {
          FocusScope.of(context).requestFocus(_emailFocus);
        } else {
          FocusScope.of(context).requestFocus(_passwordFocus);
        }
      }
    });
  }

  /// Abandons the whole Add Account flow and returns to the configuration
  /// screen it was launched from.
  ///
  /// That flow is Profile (configuration) → ServerSetupScreen (url) → this
  /// screen, so both of those are popped: neither a server without the module
  /// nor an account this app refuses can be completed from here, and leaving
  /// the user on either of the two forms only invites them to retry something
  /// that cannot succeed. Guarded with canPop() so a shallower-than-expected
  /// stack stops instead of popping past the app's own root.
  void _returnToConfiguration() {
    final navigator = Navigator.of(context);
    for (var i = 0; i < 2 && navigator.canPop(); i++) {
      navigator.pop();
    }
  }

  /// Goes back to the server-setup screen after a sign-in this app refuses
  /// (a portal user, a server without the module), so the user lands where the
  /// server or database can be changed rather than on a form that cannot
  /// succeed.
  ///
  /// Only when that screen is really the route beneath, as with
  /// [_rejectDatabaseExpired]: opened from the account switcher there is none,
  /// and the dialog just closes.
  void _returnToServerSetup() {
    if (!mounted || !widget.fromServerSetup) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  /// Leaves the sign-in because the database behind the account has expired.
  ///
  /// Opened from the server-setup screen, the message goes back to it: that is
  /// where the user can pick another server or database, and nothing was saved
  /// here, so there is nothing to undo. Opened from anywhere else — re-entering
  /// a saved account's password from the account switcher — no such screen is
  /// beneath this one to carry the message, so it is shown here instead.
  void _rejectDatabaseExpired(LoginProvider provider) {
    HapticsService.error();
    final navigator = Navigator.of(context);
    if (widget.fromServerSetup && navigator.canPop()) {
      navigator.pop(DatabaseExpiredException.message);
      return;
    }
    setState(() {
      provider.errorMessage = DatabaseExpiredException.message;
      inlineError = DatabaseExpiredException.message;
    });
  }

  /// Unified submit handler used by both the Sign In button and Enter key on password field
  Future<void> _handleSubmit(LoginProvider provider) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _shouldValidate = true;
    });
    final formValid = provider.formKey.currentState?.validate() ?? false;
    setState(() {
      emailHasError = provider.emailController.text.isEmpty;
      final pwd = provider.passwordController.text;
      passwordHasError = pwd.isEmpty || pwd.isEmpty;
      inlineError = null;
    });

    if (!formValid) {
      await HapticsService.warning();
      return;
    }

    if (widget.isAddingAccount) {
      bool success = false;
      try {
        success = await _addNewAccount(provider);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('two-factor') ||
            msg.contains('two factor') ||
            msg.contains('2fa') ||
            msg.contains('totp') ||
            msg.contains('token_expired') ||
            (msg.contains('null') && msg.contains('subtype'))) {
          if (!mounted) return;
          final result = await Navigator.push<Object?>(
            context,
            MaterialPageRoute(
              builder: (context) => TotpPage(
                serverUrl: provider.getFullUrl(),
                database: widget.database,
                username: provider.emailController.text.trim(),
                password: provider.passwordController.text,
                protocol: provider.selectedProtocol,
                isAddingAccount: true,
              ),
            ),
          );
          if (result == true) {
            success = true;
          } else if (result == TotpRejection.databaseExpired) {
            provider.databaseExpired = true;
          }
        }
      }

      if (!mounted) return;
      if (success) {
        HapticsService.success();

        setState(() {
          inlineError = null;
        });
        if (mounted) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (context) => AppEntry()),
            (route) => false,
          );
        }
      } else if (provider.databaseExpired) {
        _rejectDatabaseExpired(provider);
      } else if (provider.moduleMissing) {
        setState(() {
          inlineError = null;
          provider.errorMessage = null;
        });
        showModuleMissingDialog(
          context,
          onClose: _returnToConfiguration,
        );
      } else if (provider.accessDenied) {
        final message =
            provider.errorMessage ?? RentalAccessService.portalUserMessage;
        setState(() {
          inlineError = null;
          provider.errorMessage = null;
        });
        showAccessDeniedDialog(
          context,
          message: message,
          onClose: _returnToConfiguration,
        );
      } else {
        HapticsService.error();
        if (!mounted) return;
        setState(() {
          inlineError = provider.errorMessage ?? 'Failed to add account';
        });
      }
    } else {
      final biometricContext = BiometricContextService();
      biometricContext.startAccountOperation('login');

      bool ok = false;
      try {
        ok = await provider.login(context);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('two-factor') ||
            msg.contains('two factor') ||
            msg.contains('2fa') ||
            msg.contains('totp') ||
            msg.contains('token_expired') ||
            (msg.contains('null') && msg.contains('subtype'))) {
          if (!mounted) return;
          final result = await Navigator.push<Object?>(
            context,
            MaterialPageRoute(
              builder: (context) => TotpPage(
                serverUrl: provider.getFullUrl(),
                database: widget.database,
                username: provider.emailController.text.trim(),
                password: provider.passwordController.text,
                protocol: provider.selectedProtocol,
              ),
            ),
          );
          if (result == true) {
            ok = true;
          } else if (result == TotpRejection.databaseExpired) {
            provider.databaseExpired = true;
          }
        }
      }

      if (!mounted) return;
      if (ok) {
        HapticsService.success();
        setState(() {
          inlineError = null;
        });

        await Future.delayed(const Duration(milliseconds: 100));

        TextInput.finishAutofillContext(shouldSave: true);
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => AppEntry()),
          (route) => false,
        );
      } else if (provider.databaseExpired) {
        _rejectDatabaseExpired(provider);
      } else if (provider.moduleMissing) {
        setState(() => inlineError = null);
        showModuleMissingDialog(context, onClose: _returnToServerSetup);
      } else if (provider.accessDenied) {
        final message = provider.errorMessage ?? RentalAccessService.portalUserMessage;
        setState(() => inlineError = null);
        showAccessDeniedDialog(
          context,
          message: message,
          onClose: _returnToServerSetup,
        );
      }
    }
  }

  @override
  void dispose() {
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _provider.dispose();
    super.dispose();
  }

  Future<bool> _addNewAccount(LoginProvider provider) async {
    try {
      provider.setLoading(true);
      provider.moduleMissing = false;
      provider.accessDenied = false;
      provider.databaseExpired = false;
      final biometricContext = BiometricContextService();
      biometricContext.startAccountOperation('add_account');

      final sessionService = SessionService.instance;
      final current = sessionService.currentSession;
      String serverUrl = widget.url.isNotEmpty
          ? widget.url
          : (current?.serverUrl ?? '');
      // Learnt while signing in when the server picks its own database.
      String database = widget.serverPicksDatabase
          ? ''
          : widget.database.isNotEmpty
          ? widget.database
          : (current?.database ?? '');

      serverUrl = _ensureScheme(serverUrl);

      if (serverUrl.isEmpty ||
          (database.isEmpty && !widget.serverPicksDatabase)) {
        provider.errorMessage =
            'Server URL or Database is missing. Please go back and try again.';
        biometricContext.endAccountOperation('add_account');
        provider.setLoading(false);
        return false;
      }

      // A server that hides its database list names the database it picks
      // only to a signed-in user, so the account signs in through Odoo's
      // login form and that session is kept as the sign-in. Its two-factor
      // prompt is rethrown below like any other.
      String? sessionId;
      if (widget.serverPicksDatabase) {
        final signIn = await provider.signInOnServerDatabase(
          serverUrl: serverUrl,
          login: provider.emailController.text.trim(),
          password: provider.passwordController.text,
        );
        database = signIn.database;
        sessionId = signIn.sessionId;
      }

      // Nothing this account touches is written to the device until it has
      // passed every check below — an account this app refuses must not be
      // left saved anywhere, and the probes themselves would otherwise
      // persist it on their way through the session manager.
      OdooSessionManager.beginProvisionalSession();

      final AppSessionData? newSession;
      try {
        newSession = await OdooSessionManager.authenticate(
          serverUrl: serverUrl,
          database: database,
          username: provider.emailController.text.trim(),
          password: provider.passwordController.text,
          sessionId: sessionId,
        );
      } catch (_) {
        await OdooSessionManager.discardProvisionalSession(current);
        rethrow;
      }

      if (newSession == null) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.errorMessage =
            'Authentication failed. Please check your credentials.';
        biometricContext.endAccountOperation('add_account');
        provider.setLoading(false);
        return false;
      }

      // Module is checked first: a server missing sale_renting is always
      // reported as that, rather than blamed on the user's own access
      // rights. Portal/access is only checked once the module is confirmed
      // present.
      final accessService = RentalAccessService();
      final rentalInstalled = await accessService.isRentalModuleInstalled();
      if (!rentalInstalled) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.moduleMissing = true;
        biometricContext.endAccountOperation('add_account');
        provider.setLoading(false);
        return false;
      }

      final isPortal = await accessService.isPortalUser();
      if (isPortal) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.accessDenied = true;
        provider.errorMessage = RentalAccessService.portalUserMessage;
        biometricContext.endAccountOperation('add_account');
        provider.setLoading(false);
        return false;
      }

      // Cleared every check — this account may now be written to the device.
      await OdooSessionManager.commitProvisionalSession();

      // Pin the new account's own company scope before it is stored or made
      // current. Without this the session inherits whatever company context
      // the previously active account left behind, which then scopes this
      // account's RPCs to a company it may not even belong to.
      await OdooSessionManager.getClientEnsured();
      await OdooSessionManager.getAllowedCompaniesList();

      final fixedSession = newSession.copyWith(
        selectedCompanyId: newSession.companyId,
        allowedCompanyIds: newSession.allowedCompanyIds,
      );
      await fixedSession.saveToPrefs();
      await OdooSessionManager.updateSession(fixedSession);
      sessionService.updateSession(fixedSession);

      await sessionService.storeAccount(
        fixedSession,
        provider.passwordController.text,
        markAsCurrent: true,
      );

      // The previous account's data must not survive into this one.
      if (mounted) {
        resetAllAppProviders(context);
      }

      try {
        final prefs = await SharedPreferences.getInstance();

        List<String> urls = prefs.getStringList('previous_server_urls') ?? [];
        if (!urls.contains(serverUrl)) {
          urls.insert(0, serverUrl);
          if (urls.length > 10) {
            urls = urls.take(10).toList();
          }
          await prefs.setStringList('previous_server_urls', urls);
        }

        await prefs.setString('server_db_$serverUrl', database);
      } catch (_) {}

      await sessionService.switchToAccount(fixedSession);

      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => AppEntry()),
          (route) => false,
        );
      }

      biometricContext.endAccountOperation('add_account');
      provider.setLoading(false);
      return true;
    } catch (e) {
      // Covers any way out that isn't a completed add — including the 2FA
      // hand-off rethrown below, where the OTP screen starts the account
      // over. A no-op once the account was committed above.
      await OdooSessionManager.discardProvisionalSession(
        SessionService.instance.currentSession,
      );
      provider.setLoading(false);
      // By type, ahead of the text matching below. It was thrown before the new
      // account became the active one, so there is nothing to roll back.
      if (e is DatabaseExpiredException) {
        provider.databaseExpired = true;
        provider.errorMessage = DatabaseExpiredException.message;
        BiometricContextService().endAccountOperation('add_account');
        return false;
      }
      // Refused while learning the database, before anything was changed.
      if (e is ServerDatabaseSignInException) {
        provider.errorMessage = e.message;
        BiometricContextService().endAccountOperation('add_account');
        return false;
      }
      final msg = e.toString().toLowerCase();
      if (msg.contains('two-factor') ||
          msg.contains('two factor') ||
          msg.contains('2fa') ||
          msg.contains('totp') ||
          msg.contains('token_expired') ||
          (msg.contains('null') && msg.contains('subtype'))) {
        rethrow;
      }
      provider.errorMessage = _friendlyAddAccountError(e);
      final biometricContext = BiometricContextService();
      biometricContext.endAccountOperation('add_account');
      return false;
    }
  }

  /// Turns whatever adding the account threw into a sentence the user can act
  /// on. The raw exception text — an Odoo error map with a Python class path in
  /// it — is only meaningful to a developer, so it goes to the log instead.
  String _friendlyAddAccountError(Object e) {
    if (e is SocketException) {
      return 'No internet connection. Please check your network and try again.';
    }
    if (e is TimeoutException) {
      return 'Connection timed out. The server may be slow or unreachable. '
          'Please try again.';
    }
    if (e is HandshakeException || e is TlsException) {
      return 'Secure connection failed. Please check the server address and '
          'try again.';
    }

    final msg = e.toString().toLowerCase();
    if (msg.contains('accessdenied') ||
        msg.contains('access denied') ||
        msg.contains('wrong login') ||
        msg.contains('invalid login') ||
        msg.contains('authentication failed')) {
      return 'Incorrect email or password. Please check your login '
          'credentials.';
    }
    if (msg.contains('database')) {
      return 'Database access failed. Please verify the selected database is '
          'correct.';
    }
    if (msg.contains('404') || msg.contains('not found')) {
      return 'Server not found. Please verify your server URL is correct and '
          'the server is running.';
    }
    if (msg.contains('500') || msg.contains('internal server error')) {
      return 'Server error occurred. Please contact your system administrator '
          'or try again later.';
    }
    return 'Could not add the account. Please try again.';
  }

  String _ensureScheme(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    final hasScheme =
        trimmed.startsWith('http://') || trimmed.startsWith('https://');
    return hasScheme ? trimmed : 'https://$trimmed';
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _provider,
      child: Consumer<LoginProvider>(
        builder: (context, provider, child) {
          if (provider.errorMessage != inlineError) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                inlineError = provider.errorMessage;
              });
            });
          }

          return LoginLayout(
            title: widget.isAddingAccount ? 'Add Account' : 'Sign In',
            subtitle: widget.isAddingAccount
                ? 'Enter credentials for the new account'
                : 'Enter your credentials to continue',
            backButton: Positioned(
              top: 24,
              left: 0,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  borderRadius: BorderRadius.circular(32),
                  child: Container(
                    height: 64,
                    width: 64,
                    alignment: Alignment.center,
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowLeft01,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
            child: Form(
              key: provider.formKey,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LoginTextField(
                      autofillHints: const [
                        AutofillHints.username,
                        AutofillHints.email,
                      ],
                      controller: provider.emailController,
                      hint: 'Email',
                      prefixIcon: HugeIcons.strokeRoundedMail01,
                      keyboardType: TextInputType.emailAddress,
                      enabled: !provider.disableFields,
                      focusNode: _emailFocus,
                      textInputAction: TextInputAction.next,
                      hasError: emailHasError,
                      autovalidateMode: _shouldValidate
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      validator: (value) {
                        if (provider.isLoadingDatabases || !_shouldValidate) {
                          return null;
                        }
                        if (value == null || value.isEmpty) {
                          return 'Email is required';
                        }
                        return null;
                      },
                      onChanged: (val) {
                        // inlineError mirrors this, so clearing only the copy
                        // lets the next rebuild put it back.
                        provider.clearError();
                        setState(() {
                          emailHasError = val.isEmpty;
                          if (inlineError != null) {
                            inlineError = null;
                          }
                        });
                      },
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(_passwordFocus);
                      },
                    ),
                    const SizedBox(height: 16),

                    LoginTextField(
                      autofillHints: const [AutofillHints.password],
                      controller: provider.passwordController,
                      hint: 'Password',
                      prefixIcon: HugeIcons.strokeRoundedLockPassword,
                      obscureText: provider.obscurePassword,
                      enabled: !provider.disableFields,
                      focusNode: _passwordFocus,
                      textInputAction: TextInputAction.done,
                      hasError: passwordHasError,
                      autovalidateMode: _shouldValidate
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      validator: (value) {
                        if (provider.isLoadingDatabases || !_shouldValidate) {
                          return null;
                        }
                        if (value == null || value.isEmpty) {
                          return 'Password is required';
                        }
                        if (value.isEmpty) {
                          return 'Password must be at least 1 characters';
                        }
                        return null;
                      },
                      suffixIcon: IconButton(
                        icon: Icon(
                          provider.obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: Colors.black54,
                          size: 20,
                        ),
                        onPressed: provider.togglePasswordVisibility,
                      ),
                      onChanged: (val) {
                        provider.clearError();
                        setState(() {
                          passwordHasError = val.isEmpty || val.isEmpty;
                          if (inlineError != null) {
                            inlineError = null;
                          }
                        });
                      },
                      onFieldSubmitted: (_) async {
                        if (!(provider.isLoading ||
                            provider.isLoadingDatabases)) {
                          await _handleSubmit(provider);
                        }
                      },
                    ),
                    const SizedBox(height: 8),

                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => ResetPasswordScreen(
                                url: provider.getFullUrl(),
                                database: provider.database,
                              ),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          'Forgot Password?',
                          style: GoogleFonts.manrope(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),

                    LoginErrorDisplay(error: inlineError),

                    LoginButton(
                      text: widget.isAddingAccount ? 'Add Account' : 'Sign In',
                      isLoading: provider.isLoading,
                      loadingWidget: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            widget.isAddingAccount
                                ? 'Adding Account'
                                : 'Signing In',
                            style: GoogleFonts.manrope(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: 12),
                          LoadingWidget(
                            color: Colors.white,
                            size: 28,
                            variant: LoadingVariant.staggeredDots,
                          ),
                        ],
                      ),
                      onPressed:
                          provider.isLoading || provider.isLoadingDatabases
                          ? null
                          : () async {
                              await _handleSubmit(provider);
                            },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

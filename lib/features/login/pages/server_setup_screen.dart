import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/features/login/pages/credentials_screen.dart';
import 'package:provider/provider.dart';

import '../providers/login_provider.dart';
import '../../../Core/services/rental_access_service.dart';
import '../../../shared/widgets/snackbars/custom_snackbar.dart';

import 'login_layout.dart';

/// Initial screen for configuring the Odoo server URL and selecting a database.
class ServerSetupScreen extends StatefulWidget {
  final bool isAddingAccount;
  final LoginProvider? provider;
  final String? initialUrl;
  final String? initialDatabase;

  /// Shown on arrival, for a user sent back here because their sign-in was
  /// refused — an expired database — rather than because of anything typed on
  /// this screen.
  final String? initialError;

  const ServerSetupScreen({
    super.key,
    this.isAddingAccount = false,
    this.provider,
    this.initialUrl,
    this.initialDatabase,
    this.initialError,
  });

  @override
  State<ServerSetupScreen> createState() => _ServerSetupScreenState();
}

class _ServerSetupScreenState extends State<ServerSetupScreen>
    with TickerProviderStateMixin {
  late AnimationController _databaseFadeController;
  late Animation<double> _databaseFadeAnimation;

  bool _shouldValidate = false;

  bool urlHasError = false;
  bool dbHasError = false;

  String? inlineError;

  /// A refusal handed to this screen — on arrival, through
  /// [ServerSetupScreen.initialError], or back from the credentials screen.
  ///
  /// Kept apart from [inlineError] on purpose: that one mirrors the provider's
  /// `errorMessage`, which loading the database list clears — and that load
  /// starts by itself when the last server is restored, so the message would be
  /// gone before anyone could read it. Dropped only when the user changes the
  /// URL, protocol or database.
  String? _notice;

  /// How long the URL must sit unedited before the server is asked for its
  /// databases.
  static const Duration _urlFetchDelay = Duration(seconds: 1);

  Timer? _urlDebounce;

  bool _awaitingSuggestionSelection = false;

  @override
  void initState() {
    super.initState();
    _notice = widget.initialError;
    _databaseFadeController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );

    _databaseFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _databaseFadeController, curve: Curves.easeInOut),
    );

    // Set by AppEntry when an already-logged-in session fails the
    // module/access check on resume and gets signed out — surfaced here,
    // once, instead of as a dialog that would otherwise reappear on every
    // subsequent app start.
    final signOutMessage = RentalAccessService.consumePendingSignOutMessage();
    if (signOutMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) CustomSnackbar.showError(context, signOutMessage);
      });
    }
  }

  @override
  void dispose() {
    _urlDebounce?.cancel();
    _databaseFadeController.dispose();
    super.dispose();
  }

  /// Restarts the wait before the database list is fetched for the URL as it
  /// stands then. The one place a typed, pasted or protocol-changed URL turns
  /// into a fetch, so they can never fetch twice.
  void _scheduleUrlFetch(LoginProvider provider) {
    _urlDebounce?.cancel();
    provider.clearSettledDatabase();
    _urlDebounce = Timer(_urlFetchDelay, () {
      if (!mounted || _awaitingSuggestionSelection) return;
      final url = provider.urlController.text.trim();
      if (url.isEmpty || !provider.isValidUrl(url)) return;
      if (dbHasError || inlineError != null) {
        setState(() {
          dbHasError = false;
          inlineError = null;
        });
        provider.formKey.currentState?.validate();
      }
      provider.fetchDatabaseList();
    });
  }

  void _handleDatabaseFetch(LoginProvider provider) {
    if (!provider.databaseSettled &&
        provider.urlCheck &&
        provider.dropdownItems.isNotEmpty) {
      _databaseFadeController.forward();
    } else {
      _databaseFadeController.reverse();
    }
  }

  Future<void> _goToCredentials(LoginProvider provider) async {
    // The credentials screen pops with a message when the sign-in was refused
    // in a way only this screen can act on (an expired database).
    final notice = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (context) => CredentialsScreen(
          url: provider.getFullUrl(),
          database: provider.serverPicksDatabase ? '' : provider.database!,
          isAddingAccount: widget.isAddingAccount,
          fromServerSetup: true,
          serverPicksDatabase: provider.serverPicksDatabase,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _notice = notice);
  }

  bool _canProceedToCredentials(LoginProvider provider) {
    return provider.urlController.text.trim().isNotEmpty &&
        (provider.serverPicksDatabase ||
            (provider.database != null && provider.database!.isNotEmpty)) &&
        !provider.isLoadingDatabases &&
        provider.urlCheck;
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<LoginProvider>(
      create: (_) {
        final provider = widget.provider ?? LoginProvider();

        if (widget.initialUrl != null && widget.initialUrl!.isNotEmpty) {
          provider.setUrlFromFullUrl(widget.initialUrl!);

          if (widget.initialDatabase != null &&
              widget.initialDatabase!.isNotEmpty) {
            provider.setDatabase(widget.initialDatabase);
            if (provider.isValidUrl(provider.urlController.text)) {
              Future.microtask(() => provider.fetchDatabaseList());
            }
          }
        }
        return provider;
      },
      child: Consumer<LoginProvider>(
        builder: (context, provider, child) {
          _handleDatabaseFetch(provider);

          if (!provider.isLoadingDatabases &&
              provider.errorMessage != inlineError) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                inlineError = provider.errorMessage;
              });
            });
          }

          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              FocusScope.of(context).unfocus();
            },
            child: LoginLayout(
              title: 'Sign In',
              subtitle: 'Configure your server connection',
              child: Form(
                key: provider.formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CustomAutocompleteField(
                      controller: provider.urlController,
                      suggestions: provider.previousUrls,
                      enableSuggestions:
                          !provider.isLoadingDatabases &&
                          !(provider.urlCheck &&
                              provider.dropdownItems.isNotEmpty),
                      onSuggestionSelected: (String selection) {
                        provider.setUrlFromFullUrl(selection);

                        provider.seedUrlToHistory(selection);

                        final domain = provider.extractDomain(selection);

                        setState(() {
                          urlHasError = domain.isEmpty;
                          _notice = null;

                          _awaitingSuggestionSelection = false;
                        });

                        if (domain.trim().isNotEmpty) {
                          _urlDebounce?.cancel();
                          if (!provider.isLoadingDatabases &&
                              provider.isValidUrl(domain)) {
                            setState(() {
                              dbHasError = false;
                              inlineError = null;
                              _shouldValidate = false;
                            });
                            provider.formKey.currentState?.validate();
                            provider.fetchDatabaseList();
                          }
                        }
                      },
                      child: LoginUrlTextField(
                        controller: provider.urlController,
                        hint: 'Enter Server Address',
                        prefixIcon: Icons.dns,
                        enabled: !provider.disableFields,
                        hasError: urlHasError,
                        selectedProtocol: provider.selectedProtocol,
                        isLoading: provider.isLoadingDatabases,
                        onProtocolAutoDetected: () {
                          setState(() {
                            _awaitingSuggestionSelection = false;
                            inlineError = null;
                            _notice = null;
                            dbHasError = false;
                            _shouldValidate = false;
                          });
                          // No fetch here. The controller listener that calls
                          // this goes on to call onChanged with the protocol
                          // stripped, which schedules the one debounced fetch.
                          final trimmed = provider.urlController.text.trim();
                          if (trimmed.isNotEmpty &&
                              provider.isValidUrl(trimmed)) {
                            provider.formKey.currentState?.validate();
                          }
                        },
                        autovalidateMode: _shouldValidate
                            ? AutovalidateMode.onUserInteraction
                            : AutovalidateMode.disabled,
                        validator: (value) {
                          if (provider.isLoadingDatabases || !_shouldValidate) {
                            return null;
                          }
                          if (value == null || value.isEmpty) {
                            return 'Server URL is required';
                          }
                          return null;
                        },
                        onChanged: (val) {
                          // The screen's inlineError mirrors this, so clearing
                          // only the copy lets the next rebuild put it back.
                          provider.clearError();

                          final newUrlHasError = val.isEmpty;
                          if (urlHasError != newUrlHasError ||
                              dbHasError ||
                              inlineError != null ||
                              _notice != null ||
                              _shouldValidate) {
                            setState(() {
                              urlHasError = newUrlHasError;
                              dbHasError = false;
                              inlineError = null;
                              _notice = null;
                              _shouldValidate = false;
                            });
                            provider.formKey.currentState?.validate();
                          }

                          _scheduleUrlFetch(provider);
                        },
                        onProtocolChanged: (protocol) {
                          provider.setProtocol(protocol);
                          if (_notice != null) setState(() => _notice = null);

                          _scheduleUrlFetch(provider);
                        },
                      ),
                    ),
                    const SizedBox(height: 16),

                    AnimatedBuilder(
                      animation: _databaseFadeAnimation,
                      builder: (context, child) {
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: _databaseFadeAnimation.value > 0 ? null : 0,
                          child: Opacity(
                            opacity: _databaseFadeAnimation.value,
                            child: Transform.translate(
                              offset: Offset(
                                0,
                                (1 - _databaseFadeAnimation.value) * -20,
                              ),
                              child: Column(
                                children: [
                                  LoginDropdownField(
                                    hint: provider.isLoadingDatabases
                                        ? 'Loading...'
                                        : provider.errorMessage != null
                                        ? 'Unable to load'
                                        : 'Database',
                                    value: provider.database,
                                    items:
                                        provider.urlCheck &&
                                            provider.dropdownItems.isNotEmpty
                                        ? provider.dropdownItems
                                        : [],
                                    onChanged:
                                        (provider.disableFields ||
                                            provider.isLoadingDatabases)
                                        ? null
                                        : (val) {
                                            provider.setDatabase(val);
                                            setState(() {
                                              dbHasError =
                                                  (val == null || val.isEmpty);
                                              inlineError = null;
                                              _notice = null;
                                            });
                                            provider.formKey.currentState
                                                ?.validate();
                                          },
                                    validator: (value) {
                                      if (provider.isLoadingDatabases ||
                                          !_shouldValidate) {
                                        return null;
                                      }
                                      if (value == null || value.isEmpty) {
                                        return 'Database is required';
                                      }
                                      return null;
                                    },
                                    hasError: dbHasError,
                                    autovalidateMode: _shouldValidate
                                        ? AutovalidateMode.onUserInteraction
                                        : AutovalidateMode.disabled,
                                  ),
                                  const SizedBox(height: 16),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),

                    LoginErrorDisplay(error: inlineError ?? _notice),

                    LoginButton(
                      text: 'Next',
                      onPressed: _canProceedToCredentials(provider)
                          ? () => _goToCredentials(provider)
                          : null,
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

class _CustomAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final List<String> suggestions;
  final Function(String) onSuggestionSelected;
  final Widget child;
  final bool enableSuggestions;

  const _CustomAutocompleteField({
    required this.controller,
    required this.suggestions,
    required this.onSuggestionSelected,
    required this.child,
    this.enableSuggestions = true,
  });

  @override
  State<_CustomAutocompleteField> createState() =>
      _CustomAutocompleteFieldState();
}

class _CustomAutocompleteFieldState extends State<_CustomAutocompleteField> {
  bool _showSuggestions = false;
  List<String> _filteredSuggestions = [];
  late FocusNode _focusNode;
  OverlayEntry? _overlayEntry;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(_CustomAutocompleteField oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.suggestions != widget.suggestions) {
      if (_focusNode.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (!widget.enableSuggestions) {
            _hideSuggestions();
            return;
          }
          _updateSuggestions();
          if (_filteredSuggestions.isNotEmpty && _overlayEntry == null) {
            _showSuggestionsOverlay();
          } else if (_overlayEntry != null) {
            try {
              _overlayEntry!.markNeedsBuild();
            } catch (_) {}
          }
        });
      }
    }

    if (oldWidget.enableSuggestions && !widget.enableSuggestions) {
      _hideSuggestions();
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    _focusNode.dispose();
    _removeOverlay();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      if (!widget.enableSuggestions) return;
      _updateSuggestions();
      if (_filteredSuggestions.isNotEmpty) {
        _showSuggestionsOverlay();
      }
    } else {
      _hideSuggestions();
    }
  }

  void _onTextChanged() {
    if (_focusNode.hasFocus) {
      if (!widget.enableSuggestions) {
        _hideSuggestions();
        return;
      }
      _updateSuggestions();
      if (_overlayEntry != null) {
        if (_showSuggestions && _filteredSuggestions.isNotEmpty) {
          _overlayEntry!.markNeedsBuild();
        } else {
          _removeOverlay();
        }
      }
    }
  }

  void _updateSuggestions() {
    final text = widget.controller.text.toLowerCase().trim();

    if (!widget.enableSuggestions) {
      _filteredSuggestions = [];
      if (!mounted) return;
      setState(() {
        _showSuggestions = false;
      });
      _removeOverlay();
      return;
    }

    if (text.isEmpty) {
      _filteredSuggestions = List.from(widget.suggestions);
    } else {
      _filteredSuggestions = widget.suggestions.where((suggestion) {
        final suggestionLower = suggestion.toLowerCase();

        if (text.startsWith('http://') || text.startsWith('https://')) {
          return suggestionLower.startsWith(text);
        }

        final textDomain = _extractDomainFromUrl(text);
        final suggestionDomain = _extractDomainFromUrl(suggestionLower);
        if (suggestionDomain.startsWith(textDomain)) {
          return true;
        }

        return suggestionLower.contains(textDomain);
      }).toList();
    }

    for (int i = 0; i < _filteredSuggestions.length; i++) {}

    if (!mounted) return;
    setState(() {
      _showSuggestions = _filteredSuggestions.isNotEmpty;
    });

    if (_overlayEntry != null) {
      if (_filteredSuggestions.isEmpty) {
        _removeOverlay();
      } else {
        try {
          _overlayEntry!.markNeedsBuild();
        } catch (_) {}
      }
    } else if (_filteredSuggestions.isNotEmpty) {
      _showSuggestionsOverlay();
    }
  }

  String _extractDomainFromUrl(String url) {
    if (url.startsWith('https://')) {
      return url.substring(8);
    } else if (url.startsWith('http://')) {
      return url.substring(7);
    }
    return url;
  }

  void _showSuggestionsOverlay() {
    if (_filteredSuggestions.isEmpty || !widget.enableSuggestions) {
      return;
    }

    if (_overlayEntry != null) {
      return;
    }

    final renderBox = context.findRenderObject() as RenderBox?;
    final fieldWidth =
        renderBox?.size.width ?? (MediaQuery.of(context).size.width - 48);

    // The suggestion list is always white, in both light and dark mode.
    const backgroundColor = Colors.white;
    const textColor = Colors.black87;
    final hoverColor = Colors.black.withOpacity(0.05);

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        // Keep the list above the keyboard: cap its height to the space
        // between the dropdown's top edge and the top of the keyboard.
        const dropdownOffset = 60.0;
        final media = MediaQuery.of(overlayContext);
        final fieldBox = context.findRenderObject() as RenderBox?;
        final fieldTop = fieldBox != null && fieldBox.attached
            ? fieldBox.localToGlobal(Offset.zero).dy
            : 0.0;
        final availableHeight =
            media.size.height -
            media.viewInsets.bottom -
            (fieldTop + dropdownOffset) -
            12;
        final maxListHeight = availableHeight.clamp(56.0, 240.0);

        return Positioned(
          width: fieldWidth,
          child: CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            offset: const Offset(0, dropdownOffset),
            child: Material(
              elevation: 12.0,
              color: backgroundColor,
              borderRadius: BorderRadius.circular(12),
              shadowColor: Colors.black.withOpacity(0.2),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.black.withOpacity(0.1),
                    width: 1,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxListHeight),
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shrinkWrap: true,
                    itemCount: _filteredSuggestions.length,
                    itemBuilder: (context, index) {
                      final suggestion = _filteredSuggestions[index];
                      return InkWell(
                        onTap: () {
                          widget.onSuggestionSelected(suggestion);
                          _hideSuggestions();
                          _focusNode.unfocus();
                        },
                        hoverColor: hoverColor,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  suggestion,
                                  style: GoogleFonts.manrope(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: textColor,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _overlayEntry == null) return;
      final overlayState = Overlay.maybeOf(context);
      if (overlayState != null && overlayState.mounted) {
        overlayState.insert(_overlayEntry!);
      } else {}
    });
  }

  void _hideSuggestions() {
    _removeOverlay();
    setState(() {
      _showSuggestions = false;
    });
  }

  void _removeOverlay() {
    if (_overlayEntry != null) {
      _overlayEntry?.remove();
      _overlayEntry = null;
    }
  }

  final LayerLink _layerLink = LayerLink();

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: Focus(focusNode: _focusNode, child: widget.child),
    );
  }
}

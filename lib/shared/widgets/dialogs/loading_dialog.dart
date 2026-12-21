import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import '../loaders/loading_widget.dart';

/// Reusable loading dialog
///
/// Modal in every way a save needs: the barrier swallows taps, so nothing on
/// the form behind it can be edited, and [PopScope] swallows the system back
/// button and gesture, so the screen cannot be left half way through a write.
///
/// Close it with the handle [show] returns:
///
/// ```dart
/// final loading = LoadingDialog.show(context, message: 'Saving...');
/// try {
///   await save();
/// } finally {
///   loading.close();
/// }
/// ```
class LoadingDialog {
  /// With [subtitle] the dialog takes the billing app's create-invoice look:
  /// a tinted circle holding rotating dots, a bold title and a grey line under
  /// it. Without it the compact dialog is unchanged.
  static LoadingDialogHandle show(
    BuildContext context, {
    String? message,
    String? subtitle,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final navigator = Navigator.of(context, rootNavigator: true);

    // Pushed as a route of our own, rather than through showDialog, so the
    // handle can close exactly this route. A bare Navigator.pop closes
    // whichever route is on top, which is not this one if anything else got
    // pushed meanwhile.
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (ctx) => PopScope(
        canPop: false,
        child: subtitle != null
            // The events app's loading popup (dialogBox): 16 radius, 25
            // padding, a 60px tinted circle (12 padding) holding a 30px
            // animation, a bold title and a 14px grey line. 280 wide: the
            // Dialog's own minimum, kept as the maximum so a longer line
            // wraps instead of stretching the popup.
            ? MoboLoadingDialogBox(title: message, subtitle: subtitle)
            : Center(
                child: IntrinsicWidth(
                  child: Card(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                    elevation: 8,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 22,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          LoadingWidget(
                            color: theme.primaryColor,
                            size: 48,
                            variant: LoadingVariant.staggeredDots,
                          ),
                          if (message != null && message.trim().isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(
                              message,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? Colors.grey[300]
                                    : Colors.black87,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
    navigator.push(route);
    return LoadingDialogHandle._(navigator, route);
  }

  static void hide(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }
}

/// Closes the one dialog [LoadingDialog.show] opened.
class LoadingDialogHandle {
  LoadingDialogHandle._(this._navigator, this._route);

  final NavigatorState _navigator;
  final Route<void> _route;

  /// Safe to call twice, or once the navigator or route is already gone.
  void close() {
    if (!_navigator.mounted || !_route.isActive) return;
    if (_route.isCurrent) {
      _navigator.pop();
    } else {
      _navigator.removeRoute(_route);
    }
  }
}

/// The events app's loading popup (dialogBox): 16 radius, 25 padding, a 60px
/// tinted circle (12 padding) holding a 30px animation, a bold title and a
/// 14px grey line, 230 wide. Every blocking "please wait" dialog in the app
/// uses this one box so they are all the same size.
class MoboLoadingDialogBox extends StatelessWidget {
  const MoboLoadingDialogBox({super.key, this.title, required this.subtitle});

  final String? title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: isDark ? Colors.grey[900] : Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(25),
        child: SizedBox(
          width: 230,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                height: 60,
                width: 60,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(
                    alpha: isDark ? 0.25 : 0.12,
                  ),
                  shape: BoxShape.circle,
                ),
                child: LoadingAnimationWidget.fourRotatingDots(
                  color: theme.colorScheme.primary,
                  size: 30,
                ),
              ),
              const SizedBox(height: 20),
              if (title != null)
                Text(
                  title!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white : Colors.black,
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

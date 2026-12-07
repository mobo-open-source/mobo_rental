import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_button.dart';

/// Displays a blocking dialog for a server that doesn't have the required
/// "Rental" module installed.
///
/// [onClose] runs after the dialog has been popped — callers reached
/// mid-flow (adding a second account, switching accounts) use it to pop back
/// to where that flow started, instead of leaving the user on a form for a
/// server they can't use. Matches [showAccessDeniedDialog]'s shape so both
/// blocking dialogs in the login flow behave and close the same way.
Future<void> showModuleMissingDialog(
  BuildContext context, {
  String actionLabel = 'Back to Login',
  VoidCallback? onClose,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return showDialog(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: isDark ? Colors.grey[900] : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 30),
      title: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Module Missing',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        'The required "Rental" module is not installed. Please contact your '
        'administrator to enable it.',
        style: TextStyle(
          fontSize: 14,
          height: 1.4,
          color: isDark ? Colors.grey[300] : Colors.black87,
        ),
      ),
      actions: [
        MoboButton.filled(
          label: actionLabel,
          onPressed: () {
            Navigator.of(dialogContext).pop();
            onClose?.call();
          },
        ),
      ],
    ),
  );
}

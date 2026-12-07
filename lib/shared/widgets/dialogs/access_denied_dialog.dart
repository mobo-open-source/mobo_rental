import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_button.dart';

/// Displays a blocking "Access Denied" dialog for an account that cannot use
/// this app (currently: a portal user).
///
/// [onClose] runs after the dialog has been popped — callers reached
/// mid-flow (adding a second account, switching accounts) use it to pop back
/// to where that flow started, instead of leaving the user on a form for an
/// account that can never sign in here.
Future<void> showAccessDeniedDialog(
  BuildContext context, {
  required String message,
  String actionLabel = 'OK',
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
              'Access Denied',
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
        message,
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

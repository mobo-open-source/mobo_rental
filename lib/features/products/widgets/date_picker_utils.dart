import 'package:flutter/material.dart';

import '../../../shared/widgets/pickers/mobo_date_picker.dart';

/// The product forms' date and time pickers.
///
/// Drawn by the Mobo design system, like every other picker in the app — this
/// delegates to `shared/widgets/pickers/mobo_date_picker.dart` so there is one
/// calendar rather than several that drift apart.
class DatePickerUtils {
  static Future<DateTime?> showStandardDatePicker({
    required BuildContext context,
    DateTime? initialDate,
    DateTime? firstDate,
    DateTime? lastDate,
    String? helpText,
    String? cancelText,
    String? confirmText,
  }) {
    return showMoboDatePicker(
      context,
      initialDate: initialDate,
      firstDate: firstDate ?? DateTime(2020),
      lastDate: lastDate ?? DateTime(2030),
      helpText: helpText,
      cancelText: cancelText,
      confirmText: confirmText,
    );
  }

  static Future<TimeOfDay?> showStandardTimePicker({
    required BuildContext context,
    TimeOfDay? initialTime,
    String? helpText,
    String? cancelText,
    String? confirmText,
  }) {
    return showMoboTimePicker(
      context,
      initialTime: initialTime,
      helpText: helpText,
      cancelText: cancelText,
      confirmText: confirmText,
    );
  }
}

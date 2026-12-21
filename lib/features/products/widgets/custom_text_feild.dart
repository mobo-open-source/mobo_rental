import 'package:flutter/material.dart';

import '../../../shared/widgets/mobo/mobo_text_field.dart';

/// The product form's text field.
///
/// Drawn by the Mobo design system, like every other create/edit form field —
/// see `shared/widgets/forms/custom_text_field.dart`, which this matches.
///
/// [isDark] is accepted but ignored: the shell resolves light and dark from
/// `Theme.of(context).brightness` itself.
class CustomTextField extends StatelessWidget {
  final TextEditingController controller;
  final String labelText;
  final String? hintText;
  final String? Function(String?)? validator;
  final bool isDark;

  /// Marks the label with a red asterisk. Explicit rather than inferred from
  /// [validator], since optional fields here carry validators too.
  final bool isRequired;
  final TextInputType? keyboardType;
  final int? maxLines;
  final Widget? suffixIcon;

  const CustomTextField({
    required this.controller,
    required this.labelText,
    this.hintText,
    this.validator,
    this.isDark = false,
    this.isRequired = false,
    this.keyboardType,
    this.maxLines = 1,
    this.suffixIcon,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return MoboTextField(
      controller: controller,
      label: labelText,
      isRequired: isRequired,
      hintText: hintText,
      validator: validator,
      keyboardType: keyboardType,
      maxLines: maxLines,
      suffixIcon: suffixIcon,
    );
  }
}

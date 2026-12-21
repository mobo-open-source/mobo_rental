import 'package:flutter/material.dart';

import '../../../shared/widgets/forms/custom_dropdown_field.dart' as forms;

/// The product form's dropdown.
///
/// Drawn by the Mobo design system, like every other create/edit form field —
/// this delegates to `shared/widgets/forms/custom_dropdown_field.dart` so
/// there is one implementation rather than two that drift apart.
///
/// [isDark] is accepted but ignored: the shell resolves light and dark from
/// `Theme.of(context).brightness` itself.
class CustomDropdownField extends StatelessWidget {
  final String? value;
  final String labelText;
  final String? hintText;
  final ValueChanged<String?>? onChanged;
  final String? Function(String?)? validator;
  final bool isDark;
  final List<DropdownMenuItem<String>> items;

  /// Null lets the shared field decide by option count — see
  /// [forms.CustomGenericDropdownField.searchThreshold].
  final bool? searchable;

  /// Marks the label with a red asterisk.
  final bool isRequired;

  const CustomDropdownField({
    required this.value,
    required this.labelText,
    required this.onChanged,
    this.validator,
    required this.items,
    this.hintText,
    this.isDark = false,
    this.searchable,
    this.isRequired = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return forms.CustomDropdownField(
      value: value,
      labelText: labelText,
      hintText: hintText,
      onChanged: onChanged,
      validator: validator,
      items: items,
      searchable: searchable,
      isRequired: isRequired,
    );
  }
}

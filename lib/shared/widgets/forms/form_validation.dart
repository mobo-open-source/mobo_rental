import 'package:flutter/material.dart';

/// Validates the [Form] behind [formKey] and, when it fails, scrolls the first
/// invalid field into view. Returns whether the form is valid.
///
/// A save button pinned to the bottom of the screen can be tapped from
/// anywhere in the form, so the field that failed is often not the one on
/// screen. `Form.validate()` alone would paint its error somewhere the user
/// cannot see and the tap would appear to do nothing.
///
/// Every field has to be mounted for this to be complete: `validate()` only
/// reaches fields that currently exist, and a lazy `ListView` drops the ones
/// scrolled away. Put a long form in a `SingleChildScrollView` + `Column`.
bool validateAndReveal(GlobalKey<FormState> formKey) {
  final form = formKey.currentState;
  if (form == null) return false;
  if (form.validate()) return true;

  FormFieldState<dynamic>? firstInvalid;
  void visit(Element element) {
    if (firstInvalid != null) return;
    if (element is StatefulElement) {
      final state = element.state;
      if (state is FormFieldState && state.hasError) {
        firstInvalid = state;
        return;
      }
    }
    element.visitChildren(visit);
  }

  formKey.currentContext?.visitChildElements(visit);

  final target = firstInvalid;
  if (target != null && target.context.mounted) {
    Scrollable.ensureVisible(
      target.context,
      alignment: 0.2,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }
  return false;
}

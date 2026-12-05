import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_button.dart';

/// Reusable quantity input dialog
class QuantityDialog {
  static Future<double?> show(
    BuildContext context, {
    String title = 'Enter Quantity',
    double initialValue = 1.0,
  }) {
    final controller = TextEditingController(text: initialValue.toString());

    return showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Quantity',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          MoboButtonRow(
            secondaryLabel: 'Cancel',
            onSecondary: () => Navigator.pop(ctx),
            primaryLabel: 'Confirm',
            onPrimary: () {
              final value = double.tryParse(controller.text);
              Navigator.pop(ctx, value);
            },
          ),
        ],
      ),
    );
  }
}

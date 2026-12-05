import 'package:flutter/material.dart';

import '../../design/mobo_tokens.dart';

/// One entry in a [MoboViewDropdown].
///
/// An entry with [isAction] set fires [MoboViewDropdown.onAction] and leaves
/// the selected view alone — Download is a thing you do, not a view you are
/// looking at.
class MoboViewOption<T> {
  const MoboViewOption({
    required this.value,
    required this.label,
    required this.icon,
    this.isAction = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool isAction;
}

/// A compact dropdown for switching a view — Graph · Table · Download —
/// rather than picking a value on a form.
class MoboViewDropdown<T> extends StatelessWidget {
  const MoboViewDropdown({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.onAction,
    this.enabled = true,
  });

  final List<MoboViewOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Fired for options marked [MoboViewOption.isAction].
  final ValueChanged<T>? onAction;

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;

    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          // One level lighter than the scaffold in dark mode, so it reads as
          // a surface rather than leaving the border to do all the work.
          color: colors.isDark ? Colors.grey[850] : Colors.white,
          borderRadius: BorderRadius.circular(MoboRadius.field),
          border: Border.all(
            color: colors.isDark ? Colors.white24 : Colors.grey.shade300,
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isDense: true,
            dropdownColor: colors.isDark ? Colors.grey[850] : Colors.white,
            borderRadius: BorderRadius.circular(MoboRadius.field),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: colors.isDark ? Colors.white70 : Colors.black54,
            ),
            onChanged: enabled
                ? (selected) {
                    if (selected == null) return;
                    final option = options.firstWhere(
                      (option) => option.value == selected,
                    );
                    if (option.isAction) {
                      onAction?.call(selected);
                      return;
                    }
                    onChanged(selected);
                  }
                : null,
            items: [
              for (final option in options)
                DropdownMenuItem<T>(
                  value: option.value,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(option.icon, size: 18, color: colors.textSecondary),
                      const SizedBox(width: 8),
                      Text(
                        option.label,
                        style: MoboType.body(
                          colors.textPrimary,
                        ).copyWith(fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

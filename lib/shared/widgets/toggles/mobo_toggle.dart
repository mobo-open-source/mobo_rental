import 'package:flutter/material.dart';
import 'package:mobo_rental/Core/utils/constants/theme/app_theme.dart';

/// The app's on/off switch.
class MoboToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const MoboToggle({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      toggled: value,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          width: 56,
          height: isDark ? 32 : 30,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(isDark ? 16 : 15),
            // Dark follows the billing app's switch: a see-through track with
            // a grey outline when off, a solid outline when on.
            color: value
                ? AppTheme.primaryColor
                : (isDark ? Colors.transparent : Colors.white),
            border: isDark
                ? Border.all(
                    color: value ? AppTheme.primaryColor : Colors.grey[400]!,
                    width: 2,
                  )
                : (value
                      ? null
                      : Border.all(color: AppTheme.primaryColor, width: 1.5)),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOut,
              width: 24,
              height: 24,
              margin: EdgeInsets.all(isDark ? 3 : 2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: value ? Colors.white : AppTheme.primaryColor,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.15),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

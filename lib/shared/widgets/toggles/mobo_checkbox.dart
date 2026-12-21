import 'package:flutter/material.dart';
import 'package:mobo_rental/Core/utils/constants/theme/app_theme.dart';
import '../../design/mobo_tokens.dart';

/// MoboCheckbox
/// A design-accurate checkbox matching the provided UI spec with states:
/// - default (outline)
/// - hover (tinted background)
/// - selected (filled with check)
/// - indeterminate (filled with minus)
/// - disabled (low-contrast outline/fill)
///
/// Use [value] as bool? to support tri-state. null -> indeterminate.
class MoboCheckbox extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final double size;
  final double radius;

  /// Edge length of the area that takes taps and of the space the box occupies
  /// in layout, with the box centred in it. Defaults to [size]. Raise it (48 is
  /// the usual minimum) for a box that has to be hit with a fingertip.
  final double? tapTargetSize;

  /// A null [onChanged] normally dims the box as disabled. Set this for a row
  /// whose own tap does the toggling, or a value that can't be changed (such as
  /// the active company): the box is then drawn at full strength.
  final bool displayOnly;

  const MoboCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 22,
    this.tapTargetSize,
    this.displayOnly = false,
    // The design system's checkbox radius, shared with the one the multi-select
    // panel draws — at 6 they read as noticeably different shapes side by side.
    this.radius = MoboRadius.checkbox,
  });

  @override
  State<MoboCheckbox> createState() => _MoboCheckboxState();
}

class _MoboCheckboxState extends State<MoboCheckbox> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final primary = AppTheme.primaryColor;
    final isDisabled = widget.onChanged == null;
    final dimmed = isDisabled && !widget.displayOnly;
    final borderColor = dimmed ? primary.withOpacity(0.35) : primary;

    final target = widget.tapTargetSize ?? widget.size;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: isDisabled ? null : () => widget.onChanged!(!widget.value),
        child: SizedBox.square(
          dimension: target,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeInOut,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(color: borderColor, width: 2),
                color: widget.value
                    ? (primary) // ✅ selected / disabled
                    : (!isDisabled && _hovering
                          ? primary.withOpacity(0.10) // ✅ hover
                          : Colors.transparent), // ✅ default
              ),
              child: widget.value
                  ? Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: dimmed
                          ? Colors.white.withOpacity(0.85)
                          : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

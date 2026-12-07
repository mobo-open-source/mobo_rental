import 'package:flutter/material.dart';

import '../../design/mobo_tokens.dart';

/// A status pill: no border, the status colour behind it at low opacity, and
/// the status colour as the label.
///
/// Takes a resolved [color] rather than a status string, so the app that owns
/// the statuses decides what each one means and a card and its detail screen
/// can be handed the same colour.
class MoboStatusBadge extends StatelessWidget {
  const MoboStatusBadge({
    super.key,
    required this.label,
    this.color = MoboStatusColors.grey,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = context.mobo.isDark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.15)
            : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(label, style: MoboType.badge(isDark ? Colors.white : color)),
    );
  }
}

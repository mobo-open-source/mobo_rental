import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

/// A row with an icon, a title and an action when it is tapped.
class ActionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<List<dynamic>> icon;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  /// The settings screen's look: a 22px icon, a 12px caption and a small arrow
  /// in the muted grey. Off by default so other screens keep theirs.
  final bool settingsStyle;

  /// Overrides the leading icon's colour.
  final Color? iconColorOverride;

  /// Overrides the title's colour — events' `accentColor`, which tints the
  /// icon and the title together.
  final Color? titleColorOverride;

  /// Overrides the title's weight (otherwise w500, or w600 when [destructive]).
  final FontWeight? titleWeightOverride;

  const ActionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
    this.trailing,
    this.destructive = false,
    this.settingsStyle = false,
    this.iconColorOverride,
    this.titleColorOverride,
    this.titleWeightOverride,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color titleColor =
        titleColorOverride ??
        (destructive
            ? const Color(0xFFD32F2F)
            : (isDark ? Colors.white : Colors.black87));
    final Color iconColor =
        iconColorOverride ??
        (destructive
            ? const Color(0xFFD32F2F)
            : (isDark ? Colors.grey[400]! : Colors.grey[600]!));

    return ListTile(
      leading: settingsStyle
          ? SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: HugeIcon(
                  icon: icon,
                  color:
                      iconColorOverride ??
                      (isDark ? Colors.grey[400]! : Colors.black),
                  size: 20,
                ),
              ),
            )
          : HugeIcon(icon: icon, color: iconColor, size: 24),
      title: Text(
        title,
        style: TextStyle(
          color: titleColor,
          fontWeight:
              titleWeightOverride ??
              (destructive ? FontWeight.w600 : FontWeight.w500),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: settingsStyle ? 12 : 13,
          color: isDark ? Colors.grey[400] : Colors.grey[600],
        ),
      ),
      trailing:
          trailing ??
          (settingsStyle
              ? HugeIcon(
                  icon: HugeIcons.strokeRoundedArrowRight01,
                  size: 18,
                  color: isDark ? Colors.grey[400]! : Colors.grey[600]!,
                )
              : const Icon(Icons.chevron_right_rounded)),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';

/// A titled card that groups related settings or details.
class SectionCard extends StatelessWidget {
  final String title;
  final List<List<dynamic>> icon;
  final List<Widget> children;
  final Widget? headerTrailing;

  /// Sits each child on the field-fill background, inset from the card edge.
  final bool tintChildren;

  const SectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.headerTrailing,
    this.tintChildren = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Dark: a step lighter than the page (grey[900]), so the card reads as a
    // surface rather than disappearing into the background.
    final cardColor = isDark ? Colors.grey[850] : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          // Light follows the CRM card; dark follows the billing app's softer,
          // wider shadow.
          isDark
              ? BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 16,
                  spreadRadius: 2,
                  offset: const Offset(0, 6),
                )
              : BoxShadow(
                  color: Colors.black.withOpacity(0.07),
                  blurRadius: 8,
                  spreadRadius: 0,
                  offset: const Offset(0, 2),
                ),
        ],
      ),
      // Its own Material, clipped to the card, so the tiles' ink stays inside
      // the rounded corners instead of painting on the page behind.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  if (headerTrailing != null) ...[headerTrailing!],
                ],
              ),
            ),
            if (tintChildren)
              for (final child in children)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  decoration: BoxDecoration(
                    color: context.mobo.inputFill,
                    borderRadius: BorderRadius.circular(MoboRadius.field),
                  ),
                  child: child,
                )
            else
              ...children,
          ],
        ),
      ),
    );
  }
}

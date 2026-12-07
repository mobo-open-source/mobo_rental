import 'package:flutter/material.dart';

/// Shared card surface: layered, wide-blur shadows with no spread so the edge
/// fades out softly instead of ending in a hard outline.
BoxDecoration dashboardCardDecoration(bool isDark, {double radius = 12}) {
  return BoxDecoration(
    color: isDark ? Colors.grey[850] : Colors.white,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: isDark
        ? const []
        : [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
  );
}

/// The sale app's "nothing here yet" card: a white surface with a hairline
/// border and a small, tight shadow, so an empty section still reads as a
/// card rather than as a gap on the page.
BoxDecoration dashboardEmptyCardDecoration(bool isDark) {
  return BoxDecoration(
    color: isDark ? Colors.grey[850] : Colors.white,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(
      color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
      width: 1,
    ),
    boxShadow: [
      BoxShadow(
        color: isDark ? Colors.black26 : Colors.grey.withOpacity(0.1),
        blurRadius: 4,
        offset: const Offset(0, 2),
      ),
    ],
  );
}

/// Cross-fades [child] whenever [stateKey] changes (e.g. loading -> loaded).
/// The stack passes incoming constraints straight through, so the child lays
/// out exactly as it would without the fade.
Widget dashboardCrossFade({required Object stateKey, required Widget child}) {
  return AnimatedSwitcher(
    duration: const Duration(milliseconds: 300),
    switchInCurve: Curves.easeOut,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.passthrough,
      alignment: Alignment.topLeft,
      children: [...previous, if (current != null) current],
    ),
    child: KeyedSubtree(key: ValueKey<Object>(stateKey), child: child),
  );
}

/// Clips left and right at the widget's bounds but lets painting spill above
/// and below, so a horizontally scrolling row is cut cleanly at the page
/// margin while its soft card shadows still fade out fully.
class HorizontalRowClipper extends CustomClipper<Rect> {
  const HorizontalRowClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -48, size.width, size.height + 48);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}

import 'package:flutter/material.dart';

import '../../design/mobo_tokens.dart';

/// The strip a form's submit action is pinned to.
///
/// Give it to `Scaffold.bottomNavigationBar` rather than putting the button
/// at the end of the scrolling body: on a long form the button is then always
/// under the thumb instead of a full scroll away, and the three forms that
/// share it (rental order, product, customer) put their action in the same
/// place.
///
/// It paints its own surface, so the content scrolling underneath is cut off
/// cleanly at a hairline and shadow rather than running behind the button.
/// The surface extends under the system navigation inset while the button
/// stays clear of it.
class MoboBottomActionBar extends StatelessWidget {
  const MoboBottomActionBar({super.key, required this.child});

  /// Usually a [MoboButton] — one action per form.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;

    return DecoratedBox(
      decoration: BoxDecoration(
        // White behind the button (dark: the surface tone), so the form scrolling
        // underneath does not show through the pinned bar.
        color: colors.isDark ? colors.surface : Colors.white,

        boxShadow: MoboShadows.bar,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MoboSpacing.page,
            vertical: 12,
          ),
          child: child,
        ),
      ),
    );
  }
}

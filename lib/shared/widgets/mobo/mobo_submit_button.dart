import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';

import '../../design/mobo_tokens.dart';

/// The save button of a create/edit form — the look the rental order's
/// "Create Rental" button always had, now shared by the product and customer
/// forms so the three read as one.
///
/// A full-width brand-colour button with an icon beside its label. It goes
/// grey while the form is not ready to submit, and while a save is running it
/// stays brand-coloured and swaps the label for a progress message with
/// animated dots, so a slow save reads as work in progress rather than as a
/// dead button.
///
/// Meant for [MoboBottomActionBar]. For everything else in the app use
/// [MoboButton].
class MoboSubmitButton extends StatelessWidget {
  const MoboSubmitButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = HugeIcons.strokeRoundedFileAdd,
    this.isLoading = false,
    this.loadingLabel,
  });

  final String label;

  /// Null greys the button out and disables it.
  final VoidCallback? onPressed;

  final List<List<dynamic>> icon;

  /// Blocks the tap, so a slow save cannot be submitted twice, and shows
  /// [loadingLabel] with animated dots in place of [label].
  final bool isLoading;

  /// What the button says while saving. Defaults to [label].
  final String? loadingLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final onBrand = Theme.of(context).colorScheme.secondary;
    final enabled = onPressed != null && !isLoading;
    final idle = colors.isDark ? Colors.grey[700]! : Colors.grey[400]!;

    // Fixed 48px tall, as the events app's action button (it was ~56: the
    // 50 minimum plus 16px of padding above and below the label).
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: Colors.white,
          // Grey when the form is not ready — but not while saving, when the
          // button is blocked yet still the thing doing the work.
          disabledBackgroundColor: isLoading ? colors.primary : idle,
          disabledForegroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          textStyle: MoboType.button(),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MoboRadius.button),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.zero,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // While saving, billing's wave of dots takes the icon's place
              // (left of the label) rather than trailing the text.
              if (isLoading)
                LoadingAnimationWidget.staggeredDotsWave(
                  color: Colors.white,
                  size: 20,
                )
              else
                HugeIcon(icon: icon, color: onBrand),
              SizedBox(width: isLoading ? 10 : 8),
              Flexible(
                child: Text(
                  isLoading ? (loadingLabel ?? label) : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: isLoading ? FontWeight.bold : FontWeight.w600,
                    color: onBrand,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

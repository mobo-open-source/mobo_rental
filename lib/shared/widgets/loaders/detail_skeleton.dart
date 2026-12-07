import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// One solid block of a [DetailSkeleton]: roughly the size of the card it
/// stands in for.
class SkeletonCard {
  const SkeletonCard(this.height, {this.radius = 12, this.gapAfter = 12});

  final double height;
  final double radius;

  /// Space below this block, before the next one.
  final double gapAfter;
}

/// The loading state of a whole detail screen: every card as a solid block,
/// all under ONE shimmer, so the sweep runs across the page in step.
///
/// A detail screen shows this until everything it needs has arrived and then
/// swaps to the real content in one go (see [DetailLoadSwitcher]). Cards that
/// each shimmered until their own request finished appeared one after another
/// and animated out of step with each other, because every card ran its own
/// shimmer.
class DetailSkeleton extends StatelessWidget {
  const DetailSkeleton({super.key, required this.cards});

  final List<SkeletonCard> cards;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Shimmer.fromColors(
      baseColor: isDark ? const Color(0xFF2A2A2A) : Colors.grey[300]!,
      highlightColor: isDark ? const Color(0xFF3A3A3A) : Colors.grey[100]!,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            Container(
              height: cards[i].height,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(cards[i].radius),
              ),
            ),
            if (i < cards.length - 1) SizedBox(height: cards[i].gapAfter),
          ],
        ],
      ),
    );
  }
}

/// Cross-fades between a [DetailSkeleton] and the real content, so the page
/// comes in as one piece rather than popping.
class DetailLoadSwitcher extends StatelessWidget {
  const DetailLoadSwitcher({
    super.key,
    required this.loading,
    required this.skeleton,
    required this.child,
  });

  final bool loading;
  final Widget skeleton;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, if (current != null) current],
      ),
      child: KeyedSubtree(
        key: ValueKey<bool>(loading),
        child: loading ? skeleton : child,
      ),
    );
  }
}

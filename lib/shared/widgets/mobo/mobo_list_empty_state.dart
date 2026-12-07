import 'package:flutter/material.dart';

import '../empty_state.dart';

/// What a list screen shows when it has nothing to list.
///
/// Two different situations, and they need different words and a different
/// way out:
///
/// * a filter or search is narrowing the list to nothing — the way out is to
///   clear it, and the list is not really empty;
/// * there is genuinely nothing there yet — the way out is to try again or to
///   create something, and offering "Clear Filter" would be nonsense.
///
/// Telling someone "something went wrong" when their filter simply matched
/// nothing sends them looking for a fault that is not there, which is what
/// several of these screens used to do.
class MoboListEmptyState extends StatelessWidget {
  const MoboListEmptyState({
    super.key,
    required this.entityPlural,
    required this.isFiltered,
    this.onClearFilters,
    this.onRetry,
  });

  /// Capitalised and plural: "Products", "Customers", "Rental Orders".
  final String entityPlural;

  /// True when a filter, group-by or search is in force.
  final bool isFiltered;

  final VoidCallback? onClearFilters;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final lower = entityPlural.toLowerCase();

    // Scrollable so pull-to-refresh still works on an empty list, and sized
    // to the viewport so the content sits in the middle of the screen rather
    // than just under the search bar.
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: EmptyState(
                lottieAsset: 'assets/lotties/empty ghost.json',
                lottieSize: 300,
                title: 'No $entityPlural Found',
                subtitle: isFiltered
                    ? 'No $lower match your current filter'
                    : 'You have no $lower yet',
                actionLabel: isFiltered ? 'Clear Filter' : 'Retry',
                onAction: isFiltered ? onClearFilters : onRetry,
              ),
            ),
          ),
        );
      },
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/widgets/filters.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_search_filter_bar.dart';

/// The orders list header — the same bar the products and customers lists
/// use, so the three screens read as one app.
class SearchAndPaginationBar extends StatefulWidget {
  final RentalOrderProvider rentalProvider;
  final VoidCallback onOpenFilter;

  /// Ignored — the bar resolves light and dark from the theme.
  final bool isdark;

  const SearchAndPaginationBar({
    super.key,
    required this.rentalProvider,
    required this.onOpenFilter,
    required this.isdark,
  });

  @override
  State<SearchAndPaginationBar> createState() => _SearchAndPaginationBarState();
}

class _SearchAndPaginationBarState extends State<SearchAndPaginationBar> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Every keystroke used to be its own round trip to Odoo; typing a customer
  /// name fired a dozen searches and the last to return won, which is not
  /// necessarily the last one typed.
  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      widget.rentalProvider.searchRentalOrders(
        context,
        searchQuery: value.isEmpty ? null : value,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      // The page's own background (events' scaffold tone), so the search bar
      // area is not a different shade from the list beneath it.
      color: Theme.of(context).scaffoldBackgroundColor,
      // No wrapper padding, exactly as the products screen mounts the same bar.
      child: MoboSearchFilterBar(
        title: 'rental ID or customer',
        controller: _controller,
        onChanged: _onSearchChanged,
        onFilterTap: widget.onOpenFilter,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoboActiveFiltersBadge(
              count: widget.rentalProvider.appliedFilters.length,
              hasGroupBy: widget.rentalProvider.isGrouped,
            ),
            if (widget.rentalProvider.isGrouped) ...[
              if (widget.rentalProvider.appliedFilters.isNotEmpty)
                const SizedBox(width: 6),
              MoboGroupByPill(
                label: widget.rentalProvider.selectedGroupByLabel ?? '',
              ),
            ],
          ],
        ),
        trailing: paginationWidget(context, widget.rentalProvider),
      ),
    );
  }
}

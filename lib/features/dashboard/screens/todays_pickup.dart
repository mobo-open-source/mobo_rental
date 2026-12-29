import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/dashboard/widgets/pagination_controllers.dart';
import 'package:mobo_rental/features/dashboard/widgets/todays_pickup_card.dart';
import 'package:mobo_rental/Core/Widgets/common/text_styles.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_list_empty_state.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/features/dashboard/widgets/todays_card_shimmer.dart';

/// All orders that are due for pickup today.
class TodaysPickup extends StatefulWidget {
  const TodaysPickup({super.key});

  @override
  State<TodaysPickup> createState() => _TodaysPickupState();
}

class _TodaysPickupState extends State<TodaysPickup> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DashboardProvider>().fetchTodaysPickup(resetPage: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: isDark
            ? Colors.grey[900]
            : Theme.of(context).colorScheme.secondary,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: HugeIcon(
            size: 30,
            icon: HugeIcons.strokeRoundedArrowLeft01,
            color: isDark ? Colors.white : Colors.black,
          ),
        ),
        title: Text(
          'Today\'s Pickup',
          style: CommonTextStyles().appBarStyle.copyWith(
            color: isDark
                ? Theme.of(context).colorScheme.secondary
                : Colors.black,
          ),
        ),
      ),
      body: Consumer<DashboardProvider>(
        builder: (context, provider, child) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                if (!provider.isfetchTodaysPickLoading &&
                    provider.todaysPickupItem.isNotEmpty)
                  PaginationControlsDashboard(
                    startIndex: provider.pickupStartIndex,
                    endIndex: provider.pickupEndIndex,
                    totalCount: provider.todaysPickupCount,
                    canGoNext: provider.canGoNextPickup,
                    canGoPrevious: provider.canGoPreviousPickup,
                    onNext: () => provider.nextPickupPage(),
                    onPrevious: () => provider.previousPickupPage(),
                  ),

                if (!provider.isfetchTodaysPickLoading &&
                    provider.todaysPickupItem.isNotEmpty)
                  const SizedBox(height: 10),

                Expanded(
                  child: provider.isfetchTodaysPickLoading
                      ? ListView.builder(
                          padding: const EdgeInsets.only(bottom: 20),
                          itemCount: 6,
                          itemBuilder: (context, index) =>
                              TodaysCardShimmer(isDark: isDark),
                        )
                      : provider.todaysPickupItem.isNotEmpty
                      ? ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 20),
                          itemCount: provider.todaysPickupItem.length,
                          itemBuilder: (context, index) {
                            return TodaysPickupCard(
                              item: provider.todaysPickupItem[index],
                            );
                          },
                        )
                      : MoboListEmptyState(
                          entityPlural: 'Pickups',
                          isFiltered: false,
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

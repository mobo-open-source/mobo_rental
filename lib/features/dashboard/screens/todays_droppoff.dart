import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/dashboard/widgets/pagination_controllers.dart';
import 'package:mobo_rental/features/dashboard/widgets/todays_drop_card.dart';
import 'package:mobo_rental/Core/Widgets/common/text_styles.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_list_empty_state.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/features/dashboard/widgets/todays_card_shimmer.dart';

/// All orders that are due back today.
class TodaysDroppoff extends StatefulWidget {
  const TodaysDroppoff({super.key});

  @override
  State<TodaysDroppoff> createState() => _TodaysDroppoffState();
}

class _TodaysDroppoffState extends State<TodaysDroppoff> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DashboardProvider>().fetchTodaysDropOff(resetPage: true);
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
          'Today\'s DropOff',
          style: CommonTextStyles().appBarStyle.copyWith(
            color: isDark ? Colors.white : Colors.black,
          ),
        ),
      ),
      body: Consumer<DashboardProvider>(
        builder: (context, provider, child) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                if (!provider.isfetchTodaysDropLoading &&
                    provider.todaysDroppOffItem.isNotEmpty)
                  PaginationControlsDashboard(
                    startIndex: provider.dropOffStartIndex,
                    endIndex: provider.dropOffEndIndex,
                    totalCount: provider.todaysDropOffCount,
                    canGoNext: provider.canGoNextDropOff,
                    canGoPrevious: provider.canGoPreviousDropOff,
                    onNext: () => provider.nextDropOffPage(),
                    onPrevious: () => provider.previousDropOffPage(),
                  ),

                if (!provider.isfetchTodaysDropLoading &&
                    provider.todaysDroppOffItem.isNotEmpty)
                  const SizedBox(height: 10),

                Expanded(
                  child: provider.isfetchTodaysDropLoading
                      ? ListView.builder(
                          padding: const EdgeInsets.only(bottom: 20),
                          itemCount: 6,
                          itemBuilder: (context, index) =>
                              TodaysCardShimmer(isDark: isDark),
                        )
                      : provider.todaysDroppOffItem.isNotEmpty
                      ? ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 20),
                          itemCount: provider.todaysDroppOffItem.length,
                          itemBuilder: (context, index) {
                            return TodaysDropOffCard(
                              item: provider.todaysDroppOffItem[index],
                            );
                          },
                        )
                      : MoboListEmptyState(
                          entityPlural: 'Drop-offs',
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

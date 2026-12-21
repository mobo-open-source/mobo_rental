import 'package:buttons_tabbar/buttons_tabbar.dart';
import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';
import 'package:mobo_rental/shared/widgets/empty_state.dart';
import 'package:mobo_rental/features/home/widgets/floating_action_widgets.dart';
import 'package:mobo_rental/features/products/widgets/permission_error_view.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/rental_orders/widgets/filters.dart';
import 'package:mobo_rental/features/rental_orders/widgets/pagination.dart';
import 'package:mobo_rental/features/rental_orders/widgets/renatl_order_card.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_filter_sheet.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_list_empty_state.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_grouped_list.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:shimmer/shimmer.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';

class RentalOrdersScreen extends StatefulWidget {
  final isTest;

  const RentalOrdersScreen({super.key, this.isTest = false});

  @override
  State<RentalOrdersScreen> createState() => _RentalOrdersScreenState();
}

class _RentalOrdersScreenState extends State<RentalOrdersScreen> {
  String search = '';

  @override
  void initState() {
    final provider = Provider.of<RentalOrderProvider>(context, listen: false);
    // TODO: implement initState
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (provider.rentalOrderScreenList.isEmpty) {
        provider.searchRentalOrders(context, searchQuery: null);
      }
    });

    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final mediaQuery = MediaQuery.of(context);
    final width = mediaQuery.size.width;
    final height = mediaQuery.size.height;

    return Consumer<RentalOrderProvider>(
      builder: (context, rentalProvider, child) {
        return Scaffold(
          floatingActionButton:
              rentalProvider.error != null ||
                  rentalProvider.isRentalOrderScreenLoading
              ? SizedBox.shrink()
              : ordersFab(context),
          body: Column(
            children: [
              SearchAndPaginationBar(
                rentalProvider: rentalProvider,
                onOpenFilter: () => openFilter(context),
                isdark: isDark,
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    await rentalProvider.searchRentalOrders(
                      context,
                      searchQuery: null,
                    );
                  },
                  child: Builder(
                    builder: (context) {
                      if (rentalProvider.isRentalOrderScreenLoading) {
                        return orderCardsShimmer(isdark: isDark);
                      }
                      final isPermissionError =
                          rentalProvider.error != null &&
                          (rentalProvider.error!.toLowerCase().contains(
                                'permission',
                              ) ||
                              rentalProvider.error!.toLowerCase().contains(
                                'access',
                              ));

                      if (isPermissionError) {
                        return ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            Padding(
                              padding: EdgeInsets.only(top: height * 0.15),
                              child: PermissionErrorView(
                                title: 'Access Error',
                                message: rentalProvider.error!,
                                onRetry: () {
                                  rentalProvider.searchRentalOrders(
                                    context,
                                    searchQuery: null,
                                  );
                                },
                              ),
                            ),
                          ],
                        );
                      } else if (rentalProvider.error != null) {
                        return RefreshIndicator(
                          onRefresh: () async {
                            await rentalProvider.searchRentalOrders(
                              context,
                              searchQuery: null,
                            );
                          },
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              EmptyState(
                                title: "Something Went Wrong!",
                                subtitle:
                                    'Server side is not responding please check',
                                lottieAsset: 'assets/lotties/Error 404.json',
                                onAction: () {
                                  rentalProvider.searchRentalOrders(
                                    context,
                                    searchQuery: null,
                                  );
                                },
                                actionLabel: 'Retry',
                              ),
                            ],
                          ),
                        );
                      } else if (rentalProvider.rentalOrderScreenList.isEmpty) {
                        return MoboListEmptyState(
                          entityPlural: 'Rental Orders',
                          isFiltered:
                              rentalProvider.appliedFilters.isNotEmpty ||
                              rentalProvider.isGrouped,
                          onClearFilters: () {
                            rentalProvider.clearFilters();
                            rentalProvider.setGroupBy(context, null);
                          },
                          onRetry: () => rentalProvider.searchRentalOrders(
                            context,
                            searchQuery: null,
                          ),
                        );
                      } else if (rentalProvider.isGrouped) {
                        return _buildGroupedList(rentalProvider, isDark);
                      } else {
                        return ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 80),
                          itemCount:
                              rentalProvider.rentalOrderScreenList.length,
                          itemBuilder: (context, index) {
                            return RentalOrdersCard(
                              item: rentalProvider.rentalOrderScreenList[index],
                              isdark: isDark,
                            );
                          },
                        );
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget orderCardsShimmer({required bool isdark}) {
    final Color baseColor = isdark ? Colors.grey[850]! : Colors.grey.shade300;
    final Color highlightColor = isdark
        ? Colors.grey[600]!
        : Colors.grey.shade100;
    final Color blockColor = isdark ? Colors.grey[800]! : Colors.white;

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: 5,
      itemBuilder: (context, index) {
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
          margin: const EdgeInsets.only(bottom: 12, right: 12, left: 12),
          decoration: BoxDecoration(
            color: isdark ? Colors.grey[850] : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isdark ? Colors.grey[850]! : Colors.grey[200]!,
              width: 0.5,
            ),
            boxShadow: MoboShadows.card,
          ),
          child: Shimmer.fromColors(
            baseColor: baseColor,
            highlightColor: highlightColor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(width: 120, height: 20, color: blockColor),
                    const Spacer(),
                    Container(width: 80, height: 30, color: blockColor),
                  ],
                ),
                const SizedBox(height: 10),
                Container(width: 180, height: 15, color: blockColor),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 14, height: 14, color: blockColor),
                    const SizedBox(width: 4),
                    Container(width: 100, height: 15, color: blockColor),
                    const SizedBox(width: 10),
                    Container(width: 14, height: 14, color: blockColor),
                    const SizedBox(width: 4),
                    Container(width: 100, height: 15, color: blockColor),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(width: 80, height: 15, color: blockColor),
                    Container(width: 100, height: 20, color: blockColor),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The list split into collapsible sections, one per group.
  ///
  /// Headers carry the server's own count from `read_group`, so they describe
  /// the whole group rather than the page that happens to be loaded, and a
  /// section's orders are fetched the first time it is opened.
  Widget _buildGroupedList(RentalOrderProvider provider, bool isDark) {
    if (provider.groups.isEmpty) {
      return MoboListEmptyState(
        entityPlural: 'Rental Orders',
        isFiltered: true,
        onClearFilters: () {
          provider.clearFilters();
          provider.setGroupBy(context, null);
        },
      );
    }

    return MoboGroupedList<RentalOrderItem>(
      padding: const EdgeInsets.only(bottom: 80, top: 8),
      groups: [
        for (final group in provider.groups)
          MoboListGroup<RentalOrderItem>(
            key: group.key,
            label: group.label,
            count: group.count,
            records: provider.groupRecords[group.key],
          ),
      ],
      loadingKeys: provider.loadingGroups,
      groupErrors: provider.groupErrors,
      recordKey: (order) => '${order.id}',
      onExpand: (listGroup) {
        final match = provider.groups.firstWhere(
          (g) => g.key == listGroup.key,
          orElse: () => provider.groups.first,
        );
        provider.loadGroupRecords(match);
      },
      itemBuilder: (context, order) =>
          RentalOrdersCard(item: order, isdark: isDark),
    );
  }

  /// Odoo's own rental filters and Group By options.
  ///
  /// Both lists come from [RentalOrderSearchCatalog], which mirrors
  /// `rental_order_view_search` in `sale_renting` — the same view in 17, 18
  /// and 19.
  void openFilter(BuildContext context) {
    final provider = Provider.of<RentalOrderProvider>(context, listen: false);

    showMoboFilterSheet(
      context: context,
      filters: provider.availableFilters,
      groupBys: provider.availableGroupBys,
      selectedFilterIds: provider.appliedFilters,
      groupBy: provider.selectedGroupBy,
      sectionLabels: RentalOrderSearchCatalog.sectionLabels(),
      dateSectionLabel: 'Order Date',
      dateFrom: provider.appliedStartDate,
      dateTo: provider.appliedEndDate,
      onClearAll: () {
        provider.clearFilters();
        provider.setGroupBy(context, null);
      },
      onApply: (result) {
        provider.setFilters(
          result.filterIds,
          from: result.dateFrom,
          to: result.dateTo,
        );
        // Handles both branches: a field fetches the group headers, null
        // refetches the flat list.
        provider.setGroupBy(context, result.groupBy);
      },
    );
  }
}

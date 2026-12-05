import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_list_empty_state.dart';
import 'package:mobo_rental/Core/Widgets/common/text_styles.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/products/widgets/permission_error_view.dart';
import 'package:mobo_rental/features/schedule_rental/model/renatl_shcedule_model.dart';
import 'package:mobo_rental/features/schedule_rental/provider/rental_schedule_provider.dart';
import 'package:mobo_rental/features/schedule_rental/widgets/shimmer.dart';
import 'package:provider/provider.dart';

import '../../../shared/widgets/empty_state.dart';

class ScheduledRental extends StatefulWidget {
  const ScheduledRental({super.key});

  @override
  State<ScheduledRental> createState() => _ScheduledRentalState();
}

class _ScheduledRentalState extends State<ScheduledRental> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<RentalScheduleProvider>();
      if (provider.items.isEmpty) {
        provider.fetchRentalSchedule(context);
      }
    });
  }

  Future<void> _refreshSchedule() async {
    await context.read<RentalScheduleProvider>().fetchRentalSchedule(context);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Consumer<RentalScheduleProvider>(
        builder: (context, provider, _) {
          final grouped = provider.groupedByProduct.entries.toList();
          return Column(
            children: [
              // Always visible, in every state: it is how the user moves
              // between months, and hiding it on an error or an empty month
              // strands them there with no way back.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: _monthHeader(context, provider, isDark),
              ),
              // Loading, then error, then empty, then the list — the same
              // order the orders, products and customers screens use.
              if (provider.loading)
                Expanded(child: SheduledRentalShimmer(isdark: isDark))
              else if (provider.error != null)
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refreshSchedule,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        EmptyState(
                          title:
                              provider.error!.toLowerCase().contains(
                                'permission',
                              )
                              ? 'Access Error'
                              : 'Something Went Wrong!',
                          subtitle:
                              'Server side is not responding please check',
                          lottieAsset: 'assets/lotties/Error 404.json',
                          onAction: () async {
                            await provider.fetchRentalSchedule(context);
                          },
                          actionLabel: 'Retry',
                        ),
                      ],
                    ),
                  ),
                )
              else if (grouped.isEmpty)
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refreshSchedule,
                    child: MoboListEmptyState(
                      entityPlural: 'Schedules',
                      isFiltered: false,
                      onRetry: _refreshSchedule,
                    ),
                  ),
                )
              else
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refreshSchedule,
                    child: Container(
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 20),
                        itemCount: grouped.length,
                        itemBuilder: (context, index) {
                          final entry = grouped[index];

                          String productName = entry.key;
                          if (entry.key.contains('|')) {
                            final parts = entry.key.split('|');
                            if (parts.length > 1) {
                              productName = parts[1];
                            }
                          }
                          productName = productName.replaceAll(
                            RegExp(r'\s*\([^)]*\)$'),
                            '',
                          );

                          final imageBase64 =
                              entry.value.first.productImageBase64;

                          return Theme(
                            data: Theme.of(
                              context,
                            ).copyWith(dividerColor: Colors.transparent),
                            child: Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              // The events group card: 12px radius, soft wide
                              // shadow.
                              decoration: BoxDecoration(
                                color: isDark ? Colors.grey[850] : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: isDark
                                    ? []
                                    : [
                                        BoxShadow(
                                          offset: const Offset(0, 6),
                                          blurRadius: 16,
                                          spreadRadius: 2,
                                          color: Colors.black.withValues(
                                            alpha: 0.08,
                                          ),
                                        ),
                                      ],
                              ),
                              child: ExpansionTile(
                                // No pressed/expanded tint over the heading.
                                // 16 at the sides; the tile's own 72px minimum
                                // (with a subtitle) sets the height, so the
                                // heading has equal space above and below.
                                tilePadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                // Black chevron (white in dark mode) instead of
                                // the theme's brand red.
                                iconColor: isDark ? Colors.white : Colors.black,
                                collapsedIconColor: isDark
                                    ? Colors.white
                                    : Colors.black,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                collapsedShape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: imageBase64 != null
                                      ? Image.memory(
                                          base64Decode(imageBase64),
                                          width: 40,
                                          height: 40,
                                          fit: BoxFit.cover,
                                        )
                                      : Container(
                                          width: 40,
                                          height: 40,
                                          color: isDark
                                              ? Colors.grey[700]
                                              : Colors.grey.shade300,
                                          child: Icon(
                                            Icons.inventory_2_outlined,
                                            size: 22,
                                            color: isDark
                                                ? Colors.grey[300]
                                                : Colors.grey.shade700,
                                          ),
                                        ),
                                ),
                                backgroundColor: Colors.transparent,
                                collapsedBackgroundColor: Colors.transparent,
                                title: Text(
                                  productName,
                                  // Black, as the group headings are on the
                                  // events dashboard.
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                                subtitle: Text(
                                  '${entry.value.length} Item${entry.value.length > 1 ? 's' : ''}',
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.grey[400]
                                        : Colors.grey.shade600,
                                    fontSize: 14,
                                  ),
                                ),
                                childrenPadding: EdgeInsets.zero,
                                children: [
                                  // The grey rule under the heading, edge to
                                  // edge.
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: isDark
                                        ? Colors.grey[700]
                                        : Colors.grey.shade200,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      16,
                                      16,
                                      6,
                                    ),
                                    child: Column(
                                      children: entry.value
                                          .map(
                                            (item) => _rentalTile(
                                              context,
                                              item,
                                              isDark,
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _monthHeader(
    BuildContext context,
    RentalScheduleProvider provider,
    bool isdark,
  ) {
    final primary = Theme.of(context).primaryColor;

    // Three separate pieces, as in the helpdesk/billing month switcher: a
    // brand-coloured arrow button each side of a brand-coloured month pill.
    Widget arrow(IconData icon, int delta) {
      return Material(
        color: primary,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            provider.changeMonth(
              DateTime(
                provider.selectedMonth.year,
                provider.selectedMonth.month + delta,
              ),
              context,
            );
          },
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, color: Colors.white, size: 24),
          ),
        ),
      );
    }

    return Row(
      children: [
        arrow(Icons.chevron_left, -1),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: primary,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              DateFormat.yMMMM().format(provider.selectedMonth),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        arrow(Icons.chevron_right, 1),
      ],
    );
  }

  Widget _rentalTile(
    BuildContext context,
    RentalScheduleItem item,
    bool isdark,
  ) {
    // White (dark grey in dark mode) for every status.
    final Color bg = isdark ? Colors.grey[850]! : Colors.white;
    // Black (white in dark mode) for every status.
    final Color textColor = isdark ? Colors.white : Colors.black;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isdark ? Colors.grey[700]! : Colors.grey[200]!,
          width: 0.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF000000).withValues(alpha: 0.05),
            offset: const Offset(0, 6),
            blurRadius: 16,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${item.customerName}, ${item.orderName}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              // Heading in the brand colour.
              color: Theme.of(context).primaryColor,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              // The stroke calendar used on the product's rentals badge.
              HugeIcon(
                icon: HugeIcons.strokeRoundedCalendar03,
                size: 14,
                color: textColor.withAlpha(190),
              ),
              const SizedBox(width: 6),
              Text(
                '${DateFormat('MMM dd').format(item.startDate)} - ${DateFormat('MMM dd, yyyy').format(item.endDate)}',
                style: TextStyle(fontSize: 13, color: textColor.withAlpha(190)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

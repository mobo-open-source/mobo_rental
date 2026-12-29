import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/features/dashboard/models/todays_pickup_model.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:mobo_rental/features/dashboard/widgets/dashboard_card_style.dart';
import 'package:mobo_rental/features/rental_orders/screens/view_rental_order.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';

/// One of the orders to be picked up today.
class TodaysPickupCard extends StatelessWidget {
  final TodaysPickUpItem item;
  const TodaysPickupCard({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final date = DateFormat('dd-MM-yyyy HH:mm').parse(item.pickupDate);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        decoration: dashboardCardDecoration(isDark),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ViewRentalOrder(
                    orderID: item.orderId,
                    states: _state(item.status),
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CustomText(
                        text: item.code,
                        fontweight: FontWeight.bold,
                        textcolor: Theme.of(context).colorScheme.primary,
                        size: 15.6,
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 3.5,
                          horizontal: 10.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.green.withAlpha(30),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          _state(item.status),
                          style: const TextStyle(
                            color: Color.fromARGB(255, 91, 156, 7),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    item.customer,
                    style: TextStyle(
                      color: isDark ? Colors.grey.shade300 : Colors.grey[800],
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 0,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HugeIcon(
                          icon: HugeIcons.strokeRoundedCalendar03,
                          color: isDark
                              ? Colors.grey.shade400
                              : Colors.grey.shade600,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          DateFormat('MMM dd, yyyy').format(date),
                          style: TextStyle(
                            color: isDark
                                ? Colors.grey.shade400
                                : Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CustomText(
                        text: 'Total Amount:',
                        size: 13,
                        textcolor: isDark ? Colors.grey.shade300 : null,
                      ),
                      Text(
                        "\$ ${item.amount.toStringAsFixed(2)}",
                        style: TextStyle(
                          fontSize: 15.6,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : Colors.black,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Same fix as the order card, the detail view, and the other dashboard
  // cards: a hand-copied switch (spelling 'draft' as "Qutation", with no
  // 'sent' case), delegated to the one place this vocabulary is defined.
  // The badge colour here is a fixed green rather than per-status — this
  // card only ever lists pickup-status orders — so only the label changes.
  String _state(String state) => RentalOrderSearchCatalog.statusLabel(state);
}

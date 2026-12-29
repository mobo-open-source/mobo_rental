import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/features/products/provider/currency_provider.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/screens/view_rental_order.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';

/// One rental order in the list, with its status and amount.
class RentalOrdersCard extends StatelessWidget {
  final RentalOrderItem item;
  final bool isdark;

  const RentalOrdersCard({super.key, required this.item, required this.isdark});

  @override
  Widget build(BuildContext context) {
    String formattedDate = '';
    try {
      formattedDate = item.startDate != 'no date'
          ? DateFormat('MMM dd, yyyy').format(DateTime.parse(item.startDate))
          : 'No Date';
    } catch (_) {
      formattedDate = 'Invalid Date';
    }

    String validUntil = '';
    try {
      validUntil = item.startDate != 'no date'
          ? DateFormat('MMM dd').format(DateTime.parse(item.startDate))
          : 'No Date';
    } catch (_) {
      validUntil = 'Invalid Date';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12, right: 12, left: 12),
      child: Container(
        decoration: BoxDecoration(
          color: isdark ? Colors.grey[850] : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isdark ? Colors.grey[850]! : Colors.grey[200]!,
            width: 0.5,
          ),
          boxShadow: MoboShadows.card,
        ),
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
                    orderID: item.id,
                    states: state(item.status).toString(),
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CustomText(
                        text: item.code,
                        fontweight: FontWeight.bold,
                        textcolor: isdark
                            ? Colors.white
                            : Theme.of(context).colorScheme.primary,
                        size: 15.6,
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 10,
                        ),
                        // Billing's status badge: 12% tint, no border.
                        decoration: BoxDecoration(
                          color: statusColor(
                            item.status,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          state(item.status),
                          style: TextStyle(
                            color: statusColor(item.status),
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    item.customer,
                    style: TextStyle(
                      color: isdark ? Colors.grey[300] : Colors.grey[800],
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedCalendar03,
                        color: isdark ? Colors.grey[400] : Colors.grey.shade600,
                        size: 14,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        formattedDate,
                        style: TextStyle(
                          color: isdark
                              ? Colors.grey[400]
                              : Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 10),
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedCalendar03,
                        color: isdark ? Colors.grey[400] : Colors.grey.shade600,
                        size: 14,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'valid until $validUntil',
                        style: TextStyle(
                          color: isdark
                              ? Colors.grey[400]
                              : Colors.grey.shade600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CustomText(
                        text: 'Total Amount:',
                        size: 13,
                        textcolor: isdark ? Colors.grey[300] : Colors.black,
                      ),
                      Consumer<CurrencyProvider>(
                        builder: (context, pro, child) {
                          return Text(
                            "${pro.formatAmount(item.amount, currency: item.currencyName)} ",
                            style: TextStyle(
                              fontSize: 15.6,
                              fontWeight: FontWeight.bold,
                              color: isdark ? Colors.white : Colors.black,
                            ),
                          );
                        },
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

  /// The label and colour for a `rental_status`.
  ///
  /// Both come from [RentalOrderSearchCatalog], the single place this now
  /// lives — it used to be a switch statement copied into this card, the
  /// detail view, and three dashboard cards, each of which independently
  /// forgot 'sent' and drew it white-on-white or with an empty label.
  String state(String state) => RentalOrderSearchCatalog.statusLabel(state);

  Color statusColor(String status) =>
      RentalOrderSearchCatalog.statusColor(status);
}

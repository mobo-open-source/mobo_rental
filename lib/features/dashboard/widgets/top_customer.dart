import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/features/dashboard/models/top_customer_model.dart';
import 'package:shimmer/shimmer.dart';
import '../../../shared/widgets/odoo_avatar.dart';
import 'dashboard_card_style.dart';

/// The customers with the most rentals.
class TopCustomersListTile extends StatelessWidget {
  final bool isLoading;
  final bool isdark;
  final List<TopCustomerItem> customers;

  const TopCustomersListTile({
    super.key,
    required this.isLoading,
    required this.isdark,
    required this.customers,
  });

  @override
  Widget build(BuildContext context) {
    // Loaded rows are each their own card (as on the sale app's dashboard),
    // so only the empty state keeps an outer box.
    final isEmpty = !isLoading && customers.isEmpty;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: isEmpty ? dashboardEmptyCardDecoration(isdark) : null,
      child: dashboardCrossFade(
        stateKey: isLoading ? 0 : (customers.isEmpty ? 1 : 2),
        child: isLoading
            ? _buildShimmer()
            : customers.isEmpty
            ? dashbordErrorState(
                isdark: isdark,
                icon: HugeIcons.strokeRoundedUserMultiple,
                title: 'No top customers',
                subtitle:
                    'Customers with confirmed rental orders\nwill appear here',
              )
            : ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: customers.length,
                separatorBuilder: (_, __) => const SizedBox.shrink(),
                itemBuilder: (context, index) {
                  final customer = customers[index];

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: dashboardCardDecoration(isdark),
                    child: ListTile(
                      dense: true,
                      leading: OdooAvatar(
                        imageBase64:
                            customer.avatarBase64 ??
                            (customer.avatarBytes != null
                                ? base64Encode(customer.avatarBytes!)
                                : null),
                        size: 36,
                        iconSize: 18,
                        placeholderColor: isdark
                            ? Colors.grey[700]
                            : Colors.grey[100],
                        iconColor: isdark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      title: Text(
                        customer.customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: isdark ? Colors.white : Colors.black,
                        ),
                      ),
                      subtitle: Text(
                        'Rentals',
                        style: TextStyle(
                          fontSize: 12,
                          color: isdark ? Colors.grey[500] : Colors.black54,
                        ),
                      ),
                      trailing: Text(
                        customer.rentalCount.toString(),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isdark ? Colors.white : Colors.black,
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildShimmer() {
    final Color baseColor = isdark ? Colors.grey[800]! : Colors.grey.shade200;
    final Color highlightColor = isdark
        ? Colors.grey[700]!
        : Colors.grey.shade50;
    const Color blockColor = Colors.white;

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 5,
      itemBuilder: (_, __) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Shimmer.fromColors(
            baseColor: baseColor,
            highlightColor: highlightColor,
            child: Row(
              children: [
                const CircleAvatar(radius: 18, backgroundColor: blockColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 12,
                        width: double.infinity,
                        color: blockColor,
                      ),
                      const SizedBox(height: 6),
                      Container(height: 10, width: 80, color: blockColor),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(height: 14, width: 24, color: blockColor),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Empty state shared by the dashboard lists (matches the sale app's
/// "No recent items" placeholder).
class dashbordErrorState extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<List<dynamic>> icon;
  const dashbordErrorState({
    super.key,
    required this.isdark,
    required this.title,
    required this.subtitle,
    this.icon = HugeIcons.strokeRoundedClock01,
  });

  final bool isdark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(
            icon: icon,
            size: 32,
            color: isdark ? Colors.grey[600]! : Colors.grey[400]!,
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: TextStyle(
              color: isdark ? Colors.grey[400] : Colors.grey[600],
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isdark ? Colors.grey[500] : Colors.grey[500],
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

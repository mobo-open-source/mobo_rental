import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import 'dashboard_card_style.dart';

/// Loading placeholder for [TodaysPickupCard] / [TodaysDropOffCard].
///
/// The card itself is solid — same surface, radius, padding, margin and shadow
/// as the real card, so nothing shifts when the data arrives — and only the
/// blocks inside it shimmer. The blocks mirror the real layout line for line:
/// code and status pill, customer, date, total.
class TodaysCardShimmer extends StatelessWidget {
  final bool isDark;

  const TodaysCardShimmer({super.key, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final base = isDark ? Colors.grey[800]! : Colors.grey.shade200;
    final highlight = isDark ? Colors.grey[700]! : Colors.grey.shade50;

    Widget block(double width, double height, {double radius = 6}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: dashboardCardDecoration(isDark),
      child: Shimmer.fromColors(
        baseColor: base,
        highlightColor: highlight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Order code + status pill.
            Row(
              children: [
                block(96, 16),
                const Spacer(),
                block(72, 24, radius: 16),
              ],
            ),
            const SizedBox(height: 12),
            // Customer.
            block(170, 14),
            const SizedBox(height: 10),
            // Date row: icon + date, with the real row's 3px vertical padding.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  block(14, 14, radius: 4),
                  const SizedBox(width: 4),
                  block(96, 12),
                ],
              ),
            ),
            // Total amount label + value.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [block(92, 13), block(72, 16)],
            ),
          ],
        ),
      ),
    );
  }
}

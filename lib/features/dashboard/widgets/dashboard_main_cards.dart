import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import 'dashboard_card_style.dart';

Widget dashBordMainCard({
  required String title,
  required String amount,
  required String subtitle,
  required Widget icon,
  required Color bgColor,
  required VoidCallback ontap,
  required BuildContext ctx,
  required bool isdark,
  bool? isLoading,
}) {
  return dashboardCrossFade(
    stateKey: isLoading == true,
    child: _mainCardBody(
      title: title,
      amount: amount,
      subtitle: subtitle,
      icon: icon,
      bgColor: bgColor,
      ontap: ontap,
      isdark: isdark,
      isLoading: isLoading,
    ),
  );
}

Widget _mainCardBody({
  required String title,
  required String amount,
  required String subtitle,
  required Widget icon,
  required Color bgColor,
  required VoidCallback ontap,
  required bool isdark,
  bool? isLoading,
}) {
  final radius = BorderRadius.circular(12);

  if (isLoading == true) {
    final Color baseColor = isdark ? Colors.grey[800]! : Colors.grey.shade200;
    final Color highlightColor = isdark
        ? Colors.grey[700]!
        : Colors.grey.shade50;

    return Container(
      decoration: dashboardCardDecoration(isdark),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: radius,
          onTap: ontap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Shimmer.fromColors(
              baseColor: baseColor,
              highlightColor: highlightColor,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Mirrors the loaded card: value + icon chip, title, caption.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _shimmerBlock(40, 18, 4),
                      _shimmerBlock(34, 34, 10),
                    ],
                  ),
                  _shimmerBlock(100, 14, 4),
                  _shimmerBlock(130, 9, 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  return GestureDetector(
    onTap: ontap,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isdark ? Colors.grey[850] : Colors.white,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: isdark
                ? Colors.black.withOpacity(0.15)
                : bgColor.withOpacity(0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // A short card (small screen, large text) has no room for
                  // a two-line caption under a two-line title.
                  final roomy = constraints.maxHeight >= 120;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        amount,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: isdark ? Colors.white : Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                      const SizedBox(height: 4),
                      Flexible(
                        child: Text(
                          title.trim(),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: isdark ? Colors.grey[300] : Colors.grey[700],
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Flexible(
                        child: Text(
                          subtitle.replaceAll('\n', ' '),
                          style: TextStyle(
                            fontSize: 11,
                            color: isdark ? Colors.grey[400] : Colors.grey[600],
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: roomy ? 2 : 1,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: bgColor.withOpacity(isdark ? 0.6 : 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: icon,
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _shimmerBlock(double width, double height, double radius) => Container(
  width: width,
  height: height,
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(radius),
  ),
);

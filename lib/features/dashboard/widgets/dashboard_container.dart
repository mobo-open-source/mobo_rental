import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:shimmer/shimmer.dart';

import 'dashboard_card_style.dart';

/// Greets the user by name on the dashboard.
class GreetingContainer extends StatelessWidget {
  final UserProvider userProvider;
  final bool? isLoading;

  const GreetingContainer({
    super.key,
    required this.userProvider,
    this.isLoading,
  });
  @override
  Widget build(BuildContext context) {
    final hasImage =
        userProvider.userImage != null && userProvider.userImage!.isNotEmpty;

    if (isLoading == true) {
      return Container(
        margin: EdgeInsets.only(bottom: 20),

        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: Theme.of(context).primaryColor,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 28),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Shimmer.fromColors(
                    baseColor: Colors.black45.withAlpha(50),
                    highlightColor: Colors.white54.withAlpha(50),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      height: 28,
                      width: 150,
                    ),
                  ),
                  SizedBox(height: 8),
                  Shimmer.fromColors(
                    baseColor: Colors.black45.withAlpha(50),
                    highlightColor: Colors.white54.withAlpha(50),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      height: 18,
                      width: 200,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 12),
            Shimmer.fromColors(
              baseColor: Colors.black45.withAlpha(50),
              highlightColor: Colors.white54.withAlpha(50),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.grey,
                  borderRadius: BorderRadius.circular(30),
                ),
                height: 60,
                width: 60,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: EdgeInsets.only(bottom: 20),
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: Theme.of(context).primaryColor,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 28),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "${userProvider.getGreeting()} ${userProvider.userName ?? 'Unknown'}!",
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.secondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  "Manage Your Rental Operation \nEfficiently",
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w400,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 12),
          Container(
            height: 40,
            width: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.grey,
              image: hasImage
                  ? DecorationImage(
                      image: MemoryImage(base64Decode(userProvider.userImage!)),
                      fit: BoxFit.cover,
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// A metric in the dashboard's horizontal card row. [dollar] marks a money
/// value, which is shown with the "≈" prefix; counts are shown plain.
Widget analyticCardWidget({
  required String title,
  required String amount,
  required bool dollar,
  required String sub,
  required Color color,
  bool? isLoading,
  required bool isdark,
}) {
  return dashboardCrossFade(
    stateKey: isLoading == true,
    child: _analyticCardBody(
      title: title,
      amount: amount,
      sub: sub,
      color: color,
      isApproximate: dollar,
      isLoading: isLoading,
      isdark: isdark,
    ),
  );
}

Widget _analyticCardBody({
  required String title,
  required String amount,
  required String sub,
  required Color color,
  required bool isApproximate,
  bool? isLoading,
  required bool isdark,
}) {
  const constraints = BoxConstraints(
    minWidth: 228,
    maxWidth: 228,
    minHeight: 120,
  );
  const margin = EdgeInsets.symmetric(vertical: 8, horizontal: 6);
  final decoration = BoxDecoration(
    color: isdark ? Colors.grey[850] : Colors.white,
    borderRadius: BorderRadius.circular(16),
    boxShadow: [
      BoxShadow(
        color: isdark
            ? Colors.black.withOpacity(0.3)
            : Colors.black.withOpacity(0.05),
        blurRadius: 4,
        spreadRadius: 2,
        offset: const Offset(0, 2),
      ),
    ],
  );

  if (isLoading == true) {
    final Color baseColor = isdark ? Colors.grey[800]! : Colors.grey.shade200;
    final Color highlightColor = isdark
        ? Colors.grey[700]!
        : Colors.grey.shade50;

    Widget block(double width, double height, double radius) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    );

    // The card stays solid; only the blocks inside it shimmer.
    return Container(
      constraints: constraints,
      margin: margin,
      padding: const EdgeInsets.all(20),
      decoration: decoration,
      child: Shimmer.fromColors(
        baseColor: baseColor,
        highlightColor: highlightColor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            block(100, 13, 4),
            const SizedBox(height: 12),
            block(80, 24, 6),
            const SizedBox(height: 8),
            block(120, 11, 4),
            const SizedBox(height: 12),
            block(40, 3, 2),
          ],
        ),
      ),
    );
  }

  return Container(
    constraints: constraints,
    margin: margin,
    padding: const EdgeInsets.all(20),
    decoration: decoration,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: isdark ? Colors.grey[300] : Colors.grey[600],
            letterSpacing: 0.2,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (isApproximate)
              Text(
                '≈ ',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w400,
                  color: isdark ? Colors.grey[400] : Colors.grey[500],
                ),
              ),
            Flexible(
              child: Text(
                amount,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: isdark ? Colors.white : Colors.grey[900],
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          sub,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: isdark ? Colors.grey[400] : Colors.grey[500],
            height: 1.3,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          height: 3,
          width: 40,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    ),
  );
}

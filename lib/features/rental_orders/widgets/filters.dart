import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:provider/provider.dart';

Widget buildBottomButtons(BuildContext context) {
  final bool isDark = Theme.of(context).brightness == Brightness.dark;

  return Consumer<RentalOrderProvider>(
    builder: (context, provider, child) => Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF121212) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 1,
            child: OutlinedButton(
              onPressed: () {
                provider.clearFilters();
                provider.searchRentalOrders(context, searchQuery: null);
                Navigator.pop(context);
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
                side: BorderSide(
                  color: isDark ? Colors.grey.shade700 : Colors.grey.shade300,
                ),
              ),
              child: Text(
                "Clear All",
                style: TextStyle(color: isDark ? Colors.white : Colors.black),
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            flex: 2,
            child: ElevatedButton(
              onPressed: () {
                provider.applyFilters();
                provider.searchRentalOrders(context, searchQuery: null);
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
              child: const Text("Apply", style: TextStyle(color: Colors.white)),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget statusFilterContainer(
  String label, {
  required bool isSelected,
  required VoidCallback ontap,
  required BuildContext context,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final theme = Theme.of(context);

  return InkWell(
    onTap: ontap,
    borderRadius: BorderRadius.circular(8),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isSelected
            ? theme.primaryColor
            : (isDark
                  ? Colors.white.withOpacity(.08)
                  : theme.primaryColor.withOpacity(0.08)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isSelected)
            const Icon(Icons.check, size: 16, color: Colors.black),
          if (isSelected) const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              color: isSelected
                  ? Colors.white
                  : (isDark ? Colors.white : Colors.black87),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget paginationWidget(BuildContext context, RentalOrderProvider provider) {
  if (provider.rentalOrderScreenList.isEmpty) {
    return const SizedBox();
  }

  final ThemeData theme = Theme.of(context);
  final bool isDark = theme.brightness == Brightness.dark;

  final Color disabledColor = isDark
      ? theme.colorScheme.onSurface.withAlpha(72)
      : theme.colorScheme.onSurface.withAlpha(72);

  return Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isDark ? Colors.grey[800] : Colors.grey[100],
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
          ),
        ),
        child: Text(
          '${provider.startIndex}-${provider.endIndex}/${provider.totalCount}',
          style: TextStyle(
            color: isDark ? Colors.white70 : Colors.black87,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      if (provider.canGoPrevious || provider.canGoNext) ...[
        const SizedBox(width: 12),
        InkWell(
          onTap: provider.canGoPrevious
              ? () => provider.previousPage(context)
              : null,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedArrowLeft01,
              size: 20,
              color: provider.canGoPrevious
                  ? theme.colorScheme.primary
                  : disabledColor,
            ),
          ),
        ),
        const SizedBox(width: 3),
        InkWell(
          onTap: provider.canGoNext ? () => provider.nextPage(context) : null,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: HugeIcon(
              icon: HugeIcons.strokeRoundedArrowRight01,
              size: 20,
              color: provider.canGoNext
                  ? theme.colorScheme.primary
                  : disabledColor,
            ),
          ),
        ),
      ],
    ],
  );
}

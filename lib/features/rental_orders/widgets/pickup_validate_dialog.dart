import 'package:flutter/material.dart';
import '../../../shared/widgets/dialogs/common_dialog.dart';
import '../models/fetched_order_line_model.dart';

/// Mirrors Odoo's own "Validate a pickup"/"Validate a return" wizard: same
/// title, same column headers ("Reserved"/"Picked-up" for pickup,
/// "Picked-up"/"Returned" for return) and the same 2-decimal quantities.
///
/// The second column is the quantity being processed now, not a history:
/// Odoo defaults it to what is still outstanding (Reserved − already picked
/// up, or Picked-up − already returned), and this computes the same number.
class PickupValidateDialog extends StatelessWidget {
  final bool isPickup;
  final List<FetchedOrderLineModel> lines;

  const PickupValidateDialog({
    super.key,
    required this.isPickup,
    required this.lines,
  });

  static Future<bool?> show(
    BuildContext context, {
    required bool isPickup,
    required List<FetchedOrderLineModel> lines,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => PickupValidateDialog(isPickup: isPickup, lines: lines),
    );
  }

  // Wide enough for "Picked-up" at the header size and "9999.00" in a row,
  // so the numbers line up under their headers on every screen width
  // instead of sharing a flex ratio with the product name.
  static const double _qtyColumnWidth = 74;
  static const double _cellPadding = 12;

  String _qty(double value) => value.toStringAsFixed(2);

  double _referenceQty(FetchedOrderLineModel line) =>
      isPickup ? line.quantity : line.qtyDelivered;

  double _toProcess(FetchedOrderLineModel line) {
    final reference = _referenceQty(line);
    final done = isPickup ? line.qtyDelivered : line.qtyReturned;
    return (reference - done).clamp(0.0, reference);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.primaryColor;
    final borderColor = isDark ? Colors.grey[700]! : Colors.grey[300]!;
    final screenSize = MediaQuery.sizeOf(context);

    // Scales with the viewport so the list never pushes the buttons off a
    // short (landscape) screen, and never leaves dead space on a tall one.
    final double listMaxHeight = (screenSize.height * 0.4).clamp(120.0, 360.0);

    final pendingCount = lines.where((l) => _toProcess(l) > 0).length;

    final String message;
    if (lines.isEmpty) {
      message = isPickup
          ? 'There is nothing left to pick up on this order.'
          : 'There is nothing left to return on this order.';
    } else if (pendingCount == 0) {
      message = isPickup
          ? 'Every item on this order has already been picked up.'
          : 'Every item on this order has already been returned.';
    } else {
      final items = pendingCount == 1 ? '1 item' : '$pendingCount items';
      message = isPickup
          ? 'Check the quantities below, then tap Validate to mark $items as picked up.'
          : 'Check the quantities below, then tap Validate to mark $items as returned.';
    }

    return CommonDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: isPickup ? 'Validate a pickup' : 'Validate a return',
      message: message,
      primaryLabel: 'Validate',
      onPrimary: () => Navigator.of(context).pop(true),
      secondaryLabel: 'Cancel',
      onSecondary: () => Navigator.of(context).pop(false),
      body: lines.isEmpty
          ? null
          : ConstrainedBox(
              // Caps the table on tablets; on phones the dialog is narrower
              // than this anyway.
              constraints: const BoxConstraints(maxWidth: 480),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: borderColor),
                  borderRadius: BorderRadius.circular(10),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(isDark, borderColor),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: listMaxHeight),
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: lines.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          thickness: 1,
                          color: borderColor,
                        ),
                        itemBuilder: (_, index) =>
                            _buildRow(lines[index], isDark, primary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildHeader(bool isDark, Color borderColor) {
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: isDark ? Colors.grey[300] : Colors.grey[800],
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: _cellPadding,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[850] : Colors.grey[100],
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Row(
        children: [
          Expanded(child: Text('Product', style: style, maxLines: 1)),
          SizedBox(
            width: _qtyColumnWidth,
            child: Text(
              isPickup ? 'Reserved' : 'Picked-up',
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
            ),
          ),
          SizedBox(
            width: _qtyColumnWidth,
            child: Text(
              isPickup ? 'Picked-up' : 'Returned',
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(FetchedOrderLineModel line, bool isDark, Color primary) {
    final toProcess = _toProcess(line);
    final isDone = toProcess <= 0;
    final mutedColor = isDark ? Colors.grey[500] : Colors.grey[500];

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _cellPadding,
        vertical: 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              line.productName.isNotEmpty ? line.productName : line.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
                color: isDone
                    ? mutedColor
                    : (isDark ? Colors.white : Colors.black87),
              ),
            ),
          ),
          SizedBox(
            width: _qtyColumnWidth,
            child: Text(
              _qty(_referenceQty(line)),
              maxLines: 1,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[300] : Colors.grey[700],
              ),
            ),
          ),
          SizedBox(
            width: _qtyColumnWidth,
            child: isDone
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 15,
                        color: Colors.green[600],
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Done',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.green[600],
                        ),
                      ),
                    ],
                  )
                : Text(
                    _qty(toProcess),
                    maxLines: 1,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: primary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

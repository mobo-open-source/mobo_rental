import 'package:flutter/material.dart';
import 'package:mobo_rental/features/rental_orders/models/fetched_order_line_model.dart';

/// The order-line table on the rental order detail view.
///
/// Styled after the sale app's quotation order-line table: a white card with a
/// soft shadow and a 1px grey outline, a pale header row, and 1px grey rules
/// between rows. Rows are given room (64) rather than packed tight, and the
/// table keeps a minimum height so a one- or two-line order doesn't collapse
/// to a thin strip.
class OrderLineTable extends StatefulWidget {
  final List<FetchedOrderLineModel> orderItems;

  const OrderLineTable({super.key, required this.orderItems});

  @override
  State<OrderLineTable> createState() => _OrderLineTableState();
}

class _OrderLineTableState extends State<OrderLineTable> {
  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  static const double _radius = 6;
  static const double _headerMinHeight = 52;
  static const double _rowMinHeight = 64;
  static const double _tableMinHeight = 220;

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final lineColor = isDark ? Colors.grey[700]! : Colors.grey[300]!;
    final surface = isDark ? const Color(0xFF2D2D2D) : Colors.white;

    return Container(
      // No minimum height here: the outline sits on an inner box that only
      // wraps the rows, so a taller outer box left the shadowed surface (and its
      // rounded corners) poking out below the outline. The table hugs its rows;
      // only the empty state keeps a minimum.
      constraints: BoxConstraints(
        maxHeight: height * 0.4 < _tableMinHeight
            ? _tableMinHeight
            : height * 0.4,
      ),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(_radius),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black26 : Colors.grey.withOpacity(0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      // A strip in the surface colour covers the outline's right edge, so the
      // top, left and bottom lines stay but no vertical line cuts the
      // scrolling columns off at the right.
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: lineColor, width: 1),
              borderRadius: BorderRadius.circular(_radius),
            ),
            child: widget.orderItems.isEmpty
                ? SizedBox(
                    height: _tableMinHeight,
                    child: Center(
                      child: Text(
                        'No order lines found',
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                    ),
                  )
                // Clipped to the outline's inner curve (radius - 1px border):
                // the pale header row is square, and its corners otherwise
                // poke out over the rounded outline.
                : ClipRRect(
                    borderRadius: BorderRadius.circular(_radius - 1),
                    child: Scrollbar(
                      controller: _verticalController,
                      thickness: 4,
                      radius: const Radius.circular(5),
                      child: SingleChildScrollView(
                        controller: _verticalController,
                        child: SingleChildScrollView(
                          controller: _horizontalController,
                          scrollDirection: Axis.horizontal,
                          child: _buildTable(context, isDark, lineColor),
                        ),
                      ),
                    ),
                  ),
          ),
          Positioned(
            top: 1,
            bottom: 1,
            right: 0,
            width: 1,
            child: IgnorePointer(child: ColoredBox(color: surface)),
          ),
        ],
      ),
    );
  }

  Widget _buildTable(BuildContext context, bool isDark, Color lineColor) {
    final headerColor = isDark
        ? const Color(0xFF3A3A3A)
        : const Color(0xFFF8F9FA);
    final headerText = isDark ? Colors.white : Colors.grey[800]!;
    final bodyText = isDark ? Colors.grey[300]! : Colors.grey[700]!;
    final strongText = isDark ? Colors.white : Colors.grey[800]!;

    Widget headerCell(String label) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _headerMinHeight),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: headerText,
            ),
          ),
        ),
      ),
    );

    Widget cell(Widget child) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _rowMinHeight),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: child,
        ),
      ),
    );

    Text bodyLabel(String text, {bool strong = false}) => Text(
      text,
      style: TextStyle(
        fontSize: 15,
        fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
        color: strong ? strongText : bodyText,
      ),
    );

    // The right-hand outline is hidden (see build), so the table carries its own
    // closing rule: it scrolls in with the last column and shows where the
    // columns end.
    //
    // The box keeps a minimum height (the outline and the closing rule run
    // down it) even for a one-line order; the rows stay at the top.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: lineColor, width: 1)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _tableMinHeight - 2),
        child: Align(
          alignment: Alignment.topLeft,
          widthFactor: 1,
          child: _table(
            headerColor,
            headerText,
            bodyText,
            strongText,
            lineColor,
            headerCell,
            cell,
            bodyLabel,
          ),
        ),
      ),
    );
  }

  Widget _table(
    Color headerColor,
    Color headerText,
    Color bodyText,
    Color strongText,
    Color lineColor,
    Widget Function(String) headerCell,
    Widget Function(Widget) cell,
    Text Function(String, {bool strong}) bodyLabel,
  ) {
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(
        horizontalInside: BorderSide(color: lineColor, width: 1),
      ),
      columnWidths: const {
        0: FixedColumnWidth(200),
        1: FixedColumnWidth(120),
        2: FixedColumnWidth(120),
        3: FixedColumnWidth(140),
        4: FixedColumnWidth(120),
      },
      children: [
        TableRow(
          decoration: BoxDecoration(color: headerColor),
          children: [
            headerCell('Product'),
            headerCell('Quantity'),
            headerCell('Unit Price'),
            headerCell('Tax'),
            headerCell('Total'),
          ],
        ),
        for (var index = 0; index < widget.orderItems.length; index++)
          _buildRow(
            context,
            index,
            widget.orderItems[index],
            cell,
            bodyLabel,
            bodyText,
          ),
      ],
    );
  }

  TableRow _buildRow(
    BuildContext context,
    int index,
    FetchedOrderLineModel item,
    Widget Function(Widget) cell,
    Text Function(String, {bool strong}) bodyLabel,
    Color bodyText,
  ) {
    final taxDisplay = item.taxes.isEmpty
        ? '-'
        : item.taxes.map((t) => t.name).join(', ');

    return TableRow(
      children: [
        cell(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 20,
                child: Text(
                  '${index + 1}.',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: bodyText,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  item.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: bodyText,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
        cell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              item.quantity.toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
        ),
        cell(bodyLabel('\$${item.priceUnit}')),
        cell(bodyLabel(taxDisplay)),
        cell(bodyLabel('\$${item.priceTotal}', strong: true)),
      ],
    );
  }
}

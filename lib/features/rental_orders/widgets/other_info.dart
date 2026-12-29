import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';

/// The order's "Other Info" tab: sales, invoicing and delivery details.
class OtherInfoView extends StatelessWidget {
  final RentalOrderItem order;
  final double height;

  const OtherInfoView({super.key, required this.order, required this.height});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      child: Container(
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoCard(context, isDark, 'Sales', [
              _buildOtherInfoRow(
                context,
                isDark,
                "Salesperson",
                order.salesperson,
              ),
              _buildOtherInfoRow(
                context,
                isDark,
                "Sales Team",
                order.salesTeam,
              ),
              _buildOtherInfoRow(
                context,
                isDark,
                "Online\nSignature",
                order.onlineSignature ? "Yes" : "No",
              ),
              _buildOtherInfoRow(
                context,
                isDark,
                "Online\nPayment",
                order.onlinePayment ? "Yes" : "No",
              ),
              _buildOtherInfoRow(context, isDark, "Reference", order.reference),
              _buildOtherInfoRow(
                context,
                isDark,
                "Tags",
                order.tagIds.isEmpty
                    ? "Not specified"
                    : order.tagIds.join(', '),
                isLast: true,
              ),
            ]),
            _buildInfoCard(context, isDark, 'Invoicing', [
              _buildOtherInfoRow(
                context,
                isDark,
                "Payment\nTerms",
                order.paymentTerm ?? 'No Payment Terms',
              ),
              _buildOtherInfoRow(
                context,
                isDark,
                "Fiscal Position",
                order.fiscalPosition,
                isLast: true,
              ),
            ]),
            _buildInfoCard(context, isDark, 'Shipping', [
              _buildOtherInfoRow(context, isDark, "Incoterm", order.incoterm),
              _buildOtherInfoRow(context, isDark, "Warehouse", order.warehouse),
              _buildOtherInfoRow(
                context,
                isDark,
                "Delivery Date",
                order.deliveryDate,
                isLast: true,
              ),
            ]),
            _buildInfoCard(context, isDark, 'Tracking', [
              _buildOtherInfoRow(
                context,
                isDark,
                "Source\nDocument",
                order.sourceDocument,
              ),
              _buildOtherInfoRow(
                context,
                isDark,
                "Opportunity",
                order.opportunity,
              ),
              _buildOtherInfoRow(context, isDark, "Campaign", order.campaign),
              _buildOtherInfoRow(context, isDark, "Source", order.source),
              _buildOtherInfoRow(
                context,
                isDark,
                "Medium",
                order.medium,
                isLast: true,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  /// A section drawn like the Order Lines table: a white box (radius 6, soft
  /// shadow, 1px outline) with a pale grey header band carrying the section
  /// name, then the rows split by thin rules.
  Widget _buildInfoCard(
    BuildContext context,
    bool isDark,
    String title,
    List<Widget> children,
  ) {
    final headerColor = isDark
        ? const Color(0xFF3A3A3A)
        : const Color(0xFFF8F9FA);
    final headerText = isDark ? Colors.white : Colors.grey[800]!;
    final lineColor = isDark ? Colors.grey[700]! : Colors.grey[300]!;

    return Container(
      // The screen already pads this view by 10, so 6 here puts the box at
      // the 16px the order lines table sits at.
      margin: const EdgeInsets.all(6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2D2D2D) : Colors.white,
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black26 : Colors.grey.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      // A full 1px outline on all four sides (the section does not scroll
      // sideways, so the right edge closes it). The content is clipped to the
      // outline's inner curve so the square header band cannot poke out over the
      // rounded corners.
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: lineColor, width: 1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                color: headerColor,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: headerText,
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: lineColor),
              ...children,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOtherInfoRow(
    BuildContext context,
    bool isDark,
    String label,
    String value, {
    bool isLast = false,
  }) {
    final bool isNotSpecified =
        value.isEmpty ||
        value == "Not specified" ||
        value == "false" ||
        value == "null";

    final String displayValue = isNotSpecified ? "Not specified" : value;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                // The order lines' body text: 15px medium, soft grey.
                style: TextStyle(
                  fontSize: 15,
                  color: isDark ? Colors.grey[300] : Colors.grey[700],
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 20),
              Flexible(
                child: Text(
                  displayValue,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 15,
                    color: isNotSpecified
                        ? (isDark ? Colors.grey[500] : Colors.grey.shade400)
                        : (isDark ? Colors.white : Colors.grey[800]),
                    fontStyle: isNotSpecified
                        ? FontStyle.italic
                        : FontStyle.normal,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!isLast)
          Divider(
            height: 1,
            thickness: 1,
            color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
            indent: 0,
            endIndent: 0,
          ),
      ],
    );
  }
}

/// Heading of a group in the "Other Info" tab.
class OtherInfoHeading extends StatelessWidget {
  final String title;
  const OtherInfoHeading({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(left: 12, top: 10),
      child: Text(
        title,
        style: GoogleFonts.montserrat(
          letterSpacing: 1.2,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: isDark ? Colors.grey[400] : Colors.grey.shade600,
        ),
      ),
    );
  }
}

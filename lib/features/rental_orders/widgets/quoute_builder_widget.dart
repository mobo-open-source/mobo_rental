import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/shared/widgets/toggles/mobo_checkbox.dart';
import 'package:provider/provider.dart';

/// Heading of the quote builder tab.
class quoteBuilderHeading extends StatelessWidget {
  final String title;
  const quoteBuilderHeading({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Text(
      title,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: isDark ? Colors.white : Colors.black,
      ),
    );
  }
}

/// The documents Odoo's quote builder adds to an order.
class quoteBuilderContainer extends StatefulWidget {
  const quoteBuilderContainer({
    super.key,
    required this.order,
    required this.height,
  });

  final RentalOrderItem order;
  final double height;

  @override
  State<quoteBuilderContainer> createState() => _quoteBuilderContainerState();
}

class _quoteBuilderContainerState extends State<quoteBuilderContainer> {
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer<RentalOrderProvider>(
      builder: (context, provider, child) {
        final quoteData = provider.quoteBuilderData;
        final headers = quoteData?.headers ?? [];

        if (widget.order.isQuoteAvailable != true) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                HugeIcon(
                  icon: HugeIcons.strokeRoundedFile02,
                  size: 60,
                  color: Colors.grey,
                ),
                SizedBox(height: widget.height * 0.01),
                Center(
                  child: Text(
                    "Quote Builder",
                    style: TextStyle(fontSize: 16, color: Colors.grey),
                  ),
                ),
                SizedBox(height: widget.height * 0.01),
                Center(
                  child: Text(
                    "This feature is only available in Odoo 18 or 19",
                    style: TextStyle(fontSize: 16, color: Colors.grey),
                    textAlign: TextAlign.center,
                    softWrap: true,
                  ),
                ),
              ],
            ),
          );
        }

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Heading band, then the grey rule running edge to edge across
              // the card (events' formCardHeader).
              Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Quote Builder',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                    ),
                    if (provider.savingQuote)
                      SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: isDark ? Colors.grey[700] : Colors.grey.shade200,
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    quoteBuilderHeading(title: 'Headers'),
                    SizedBox(height: widget.height * 0.01),

                    if (headers.isNotEmpty)
                      ...headers.map((doc) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10.0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  doc.name,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,

                                    color: isDark ? Colors.white : Colors.black,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              MoboCheckbox(
                                value: doc.isSelected,
                                onChanged: provider.savingQuote
                                    ? null
                                    : (_) => provider.toggleDocumentAndSave(
                                        context,
                                        widget.order.id,
                                        doc.id,
                                        true,
                                      ),
                              ),
                            ],
                          ),
                        );
                      }).toList()
                    else
                      NoDocumentState(),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Says that there are no documents to add.
class NoDocumentState extends StatelessWidget {
  const NoDocumentState({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isDark ? Colors.grey[700]! : Colors.grey),
        color: isDark ? Colors.grey[850] : Colors.grey.shade300,
      ),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.folder_open, color: Colors.grey, size: 45),
            Text(
              'No document Available',
              style: TextStyle(
                color: isDark ? Colors.grey[400] : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

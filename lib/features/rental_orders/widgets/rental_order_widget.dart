import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/shared/widgets/snackbars/custom_snackbar.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';
import 'package:mobo_rental/features/rental_orders/models/order_line_model.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_multi_select_field.dart';
import 'package:mobo_rental/shared/widgets/dialogs/common_dialog.dart';

Widget productShowing(BuildContext context) {
  // 1. Detect Dark Mode
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Consumer<CreateRentalProvider>(
    builder: (context, provider, child) {
      return Column(
        children: [
          Container(
            decoration: const BoxDecoration(),
            child: Column(
              // single products 1
              children: [
                for (final line in provider.selectedProducts)
                  RentalLineCard(key: ValueKey(line.id), line: line),
              ],
            ),
          ),
          // The billing app's totals box: the brand colour at 10% fill and
          // 30% border, two-decimal amounts, black/white text throughout.
          Container(
            margin: const EdgeInsets.only(left: 10, right: 10, top: 4),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Theme.of(context).primaryColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).primaryColor.withOpacity(0.3),
              ),
            ),
            child: Column(
              children: [
                _totalRow('Subtotal:', provider.subtotal, isDark, false),
                const SizedBox(height: 8),
                _totalRow('Tax:', provider.totalTax, isDark, false),
                const SizedBox(height: 12),
                _totalRow('Total Amount:', provider.grandTotal, isDark, true),
              ],
            ),
          ),
        ],
      );
    },
  );
}

Widget _totalRow(String label, double amount, bool isDark, bool isBold) {
  final style = TextStyle(
    fontSize: isBold ? 18 : 14,
    fontWeight: isBold ? FontWeight.w600 : FontWeight.normal,
    color: isDark ? Colors.white : Colors.black87,
  );
  return Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: style),
      Text('\$${amount.toStringAsFixed(2)}', style: style),
    ],
  );
}

/// Grey rounded box around a customer field.
class CustomerDataFeild extends StatelessWidget {
  final Widget child;
  const CustomerDataFeild({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(left: 10, top: 5, bottom: 5, right: 10),
      decoration: BoxDecoration(
        color: Colors.grey.withAlpha(50),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

Future<bool?> _confirmRemoveLine(BuildContext context, String title) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => CommonDialog(
      title: 'Remove Product?',
      message: 'Remove this product from the order? This cannot be undone.',
      icon: HugeIcons.strokeRoundedAlert02,
      topIconCentered: true,
      secondaryLabel: 'Cancel',
      onSecondary: () => Navigator.pop(ctx, false),
      primaryLabel: 'Remove',
      destructivePrimary: true,
      onPrimary: () => Navigator.pop(ctx, true),
    ),
  );
}

/// One order line, edited in place: quantity, unit price and taxes change on
/// the card and the line total follows. Fields keep their own text and only
/// re-sync from the incoming line while they are not focused, so typing is
/// never overwritten by a rebuild.
class RentalLineCard extends StatefulWidget {
  const RentalLineCard({super.key, required this.line});

  final ProductLine line;

  @override
  State<RentalLineCard> createState() => _RentalLineCardState();
}

class _RentalLineCardState extends State<RentalLineCard> {
  late final TextEditingController _qtyController;
  late final TextEditingController _priceController;
  final FocusNode _qtyFocus = FocusNode();
  final FocusNode _priceFocus = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _qtyController = TextEditingController(
      text: widget.line.quantity.toString(),
    );
    _priceController = TextEditingController(text: _formatPrice(widget.line));
  }

  @override
  void didUpdateWidget(covariant RentalLineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_qtyFocus.hasFocus &&
        (int.tryParse(_qtyController.text) ?? 0) != widget.line.quantity) {
      _qtyController.text = widget.line.quantity.toString();
    }
    if (!_priceFocus.hasFocus &&
        (double.tryParse(_priceController.text) ?? 0) != widget.line.price) {
      _priceController.text = _formatPrice(widget.line);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _qtyController.dispose();
    _priceController.dispose();
    _qtyFocus.dispose();
    _priceFocus.dispose();
    super.dispose();
  }

  String _formatPrice(ProductLine line) => line.price.toStringAsFixed(2);

  CreateRentalProvider get _provider =>
      Provider.of<CreateRentalProvider>(context, listen: false);

  /// Waits for a pause in typing before asking Odoo to reprice.
  void _later(Future<void> Function() update) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), update);
  }

  void _onQtyChanged(String text) {
    final qty = int.tryParse(text);
    if (qty == null || qty <= 0 || qty == widget.line.quantity) return;
    _later(() async {
      _provider.editingOrderLineId = widget.line.id;
      await _provider.updateLineQty(qty);
    });
  }

  void _onPriceChanged(String text) {
    final price = double.tryParse(text);
    if (price == null || price == widget.line.price) return;
    _later(() async {
      _provider.editingOrderLineId = widget.line.id;
      await _provider.updateLinePrice(
        price,
        widget.line.taxes.map((t) => t.id).toList(),
      );
    });
  }

  Future<void> _remove(String title) async {
    final confirmed = await _confirmRemoveLine(context, title);
    if (confirmed != true || !mounted) return;

    final provider = _provider;
    provider.editingOrderLineId = widget.line.id;
    final result = await provider.cancelEditingLine();
    if (!mounted) return;

    // Odoo's refusal to unlink a confirmed order's line used to reach the
    // user as a red screen.
    final message = result.message;
    if (message == null) return;
    result.ok
        ? CustomSnackbar.showSuccess(context, message)
        : CustomSnackbar.showError(context, message);
  }

  /// Steps the quantity by one, never below 1.
  void _step(int delta) {
    final current = int.tryParse(_qtyController.text) ?? widget.line.quantity;
    final next = current + delta < 1 ? 1 : current + delta;
    final text = next.toString();
    _qtyController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
    _onQtyChanged(text);
  }

  Widget _stepButton(IconData icon, String tooltip, VoidCallback? onPressed) {
    return IconButton(
      icon: Icon(icon, size: 18),
      tooltip: tooltip,
      onPressed: onPressed,
      color: Theme.of(context).primaryColor,
      disabledColor: Colors.grey[400],
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 40),
    );
  }

  /// Filled, rounded numeric field shared by quantity and unit price, so the
  /// two sit side by side as one matched pair.
  InputDecoration _numberDecoration({
    String? hint,
    Widget? prefix,
    Widget? suffix,
    EdgeInsets padding = const EdgeInsets.symmetric(
      vertical: 12,
      horizontal: 12,
    ),
  }) {
    final colors = context.mobo;
    OutlineInputBorder border(BorderSide side) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(MoboRadius.field),
      borderSide: side,
    );
    return InputDecoration(
      hintText: hint,
      prefixIcon: prefix,
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      suffixIcon: suffix,
      suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      isDense: true,
      filled: true,
      fillColor: colors.inputFill,
      contentPadding: padding,
      border: border(BorderSide.none),
      enabledBorder: border(BorderSide.none),
      focusedBorder: border(
        BorderSide(color: Theme.of(context).primaryColor, width: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = context.mobo;
    final theme = Theme.of(context);
    final provider = context.watch<CreateRentalProvider>();
    final line = widget.line;
    final secondary = isDark ? Colors.grey[400] : Colors.grey[600];
    final qty = int.tryParse(_qtyController.text) ?? line.quantity;

    // Odoo's line description is "[REF] Name" when the product has an
    // internal reference, so the SKU is already here — it just needs
    // separating out instead of being shown inline as part of the title.
    final match = RegExp(r'^\[([^\]]+)\]\s*(.*)$').firstMatch(line.name.trim());
    final lineSku = match?.group(1);
    final withoutRef = match?.group(2)?.trim() ?? '';
    // Falls back to the whole description: a line whose name is only a
    // reference would otherwise render with no title.
    final lineTitle = withoutRef.isEmpty ? line.name : withoutRef;

    final valueStyle = MoboType.fieldValue(colors.textPrimary);

    return Container(
      margin: const EdgeInsets.only(bottom: 12, left: 10, right: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[850] : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.grey[700]! : Colors.grey[200]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lineTitle.isEmpty ? 'Unnamed Product' : lineTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'SKU: ${lineSku ?? '-'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => _remove(lineTitle),
                icon: HugeIcon(
                  icon: HugeIcons.strokeRoundedDelete02,
                  color: Colors.red[400],
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Quantity and price share the full row; the line total gets a row
          // of its own so neither input is squeezed by it.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quantity',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: secondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 44,
                      child: TextField(
                        controller: _qtyController,
                        focusNode: _qtyFocus,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        cursorColor: theme.primaryColor,
                        style: valueStyle,
                        decoration: _numberDecoration(
                          hint: '1',
                          prefix: _stepButton(
                            Icons.remove,
                            'Decrease quantity',
                            qty > 1 ? () => _step(-1) : null,
                          ),
                          suffix: _stepButton(
                            Icons.add,
                            'Increase quantity',
                            () => _step(1),
                          ),
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 4,
                          ),
                        ),
                        onChanged: (text) {
                          // Rebuild so − disables once a typed quantity
                          // reaches 1.
                          setState(() {});
                          _onQtyChanged(text);
                        },
                        onTap: () => _qtyController.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _qtyController.text.length,
                        ),
                        onTapOutside: (_) {
                          if ((int.tryParse(_qtyController.text) ?? 0) <= 0) {
                            _qtyController.text = line.quantity.toString();
                          }
                          _qtyFocus.unfocus();
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Unit Price',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: secondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 44,
                      child: TextField(
                        controller: _priceController,
                        focusNode: _priceFocus,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        cursorColor: theme.primaryColor,
                        style: valueStyle,
                        decoration: _numberDecoration(
                          prefix: Padding(
                            padding: const EdgeInsets.only(left: 12, right: 8),
                            child: Text(
                              '\$',
                              style: TextStyle(
                                fontSize: 15,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                        onChanged: _onPriceChanged,
                        onTap: () => _priceController.selection = TextSelection(
                          baseOffset: 0,
                          extentOffset: _priceController.text.length,
                        ),
                        onTapOutside: (_) => _priceFocus.unfocus(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Rental lines carry taxes the billing card does not have, so the
          // picker stays, between the numbers and the total.
          MoboMultiSelectField<int>(
            label: 'Taxes',
            hintText: 'No taxes',
            title: 'Taxes',
            searchable: provider.taxesList.length >= 8,
            maxVisibleChips: 2,
            options: [
              for (final tax in provider.taxesList)
                MoboOption(value: tax.id, label: tax.name),
            ],
            values: line.taxes.map((t) => t.id).toList(),
            onChanged: (ids) async {
              provider.editingOrderLineId = line.id;
              await provider.updateLineTaxes(ids);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                'Total',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: secondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: provider.pricingLines
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.primaryColor,
                          ),
                        ),
                      )
                    : Text(
                        '\$${line.lineTotal.toStringAsFixed(2)}',
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.primaryColor,
                        ),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

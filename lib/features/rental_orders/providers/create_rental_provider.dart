
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/shared/widgets/dialogs/common_dialog.dart';
import 'package:mobo_rental/shared/widgets/snackbars/custom_snackbar.dart';
import 'package:mobo_rental/Core/Widgets/common/alert_dialog.dart';
import 'package:mobo_rental/Core/services/review_service.dart';
import 'package:mobo_rental/features/rental_orders/models/customer_model.dart';
import 'package:mobo_rental/features/rental_orders/models/fetched_order_line_model.dart';
import 'package:mobo_rental/features/rental_orders/models/order_line_model.dart';
import 'package:mobo_rental/features/rental_orders/models/product_model.dart';
import 'package:mobo_rental/features/rental_orders/models/payment_term_model.dart';
import 'package:mobo_rental/features/rental_orders/models/product_varient_model.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/models/tax_model.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/service/rental_order_onchange_service.dart';
import 'package:mobo_rental/features/rental_orders/widgets/varient_dialog.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:provider/provider.dart';

/// A provider that manages the state and logic for creating a new rental order.
///
/// Handles customer selection, product selection, date management,
/// and synchronization with the Odoo backend for draft orders.
class CreateRentalProvider extends ChangeNotifier {
  bool showCustomerDropdown = false;
  bool customerIsSelected = false;
  bool showPricelistDropdown = false;
  bool showPaymentDropdown = false;
  bool isCustomerloading = false;
  bool paymentTermLoading = false;
  bool isUpdatingRental = false;
  TextEditingController customerController = TextEditingController();
  TextEditingController pricelistController = TextEditingController();
  TextEditingController paymentTermController = TextEditingController();

  List<Customer> customerList = [];
  List<Pricelist> pricelistsList = [];
  List<PaymentTerm> paymentTermsList = [];
  List<ProductModel> prductsList = [];
  List<ProductLine> selectedProducts = [];
  List<TaxModel> taxesList = [];

  Customer? selectedCustomer;
  PaymentTerm? selectedPaymentTerm;
  Pricelist? selectedPricelist;

  /// Whether the form can be saved — the state of its submit button.
  ///
  /// A new order needs someone to rent to and something to rent. Everything
  /// else has a default, and the dates cannot disagree — moving one past the
  /// other drags it along.
  ///
  /// An existing order needs a customer and a change: Update on an untouched
  /// order would only write back what is already there. It is not required to
  /// have products, because Odoo allows a quotation with no lines and one that
  /// has none must still be able to move its dates or customer — but one that
  /// had products may not be saved emptied, which is almost always a slip.
  bool get canSubmitOrder {
    if (selectedCustomer == null) return false;
    if (!isEditingExistingOrder) return selectedProducts.isNotEmpty;
    return hasOrderChanges &&
        (selectedProducts.isNotEmpty || _loadedLineCount == 0);
  }

  /// What an existing order held when it finished loading, as the things
  /// [updateRentalOrder] writes: customer, rental period, expiry, quotation
  /// date, payment terms and every line. Null until an order has been loaded.
  String? _loadedSignature;

  /// The header values as loaded. Update writes only those that differ from
  /// these, so saving never overwrites something the user did not touch.
  DateTime? _loadedQuotationDate;
  DateTime? _loadedExpirationDate;
  int? _loadedPaymentTermId;

  /// A date as the day it falls on. The date pickers only choose a day, so the
  /// time of day is not something the user can have changed.
  static int _day(DateTime d) =>
      DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;

  /// How many lines the order had when it loaded.
  int _loadedLineCount = 0;

  String _orderSignature() {
    final lines = [
      for (final line in selectedProducts)
        '${line.id}:${line.productId}:${line.quantity}:${line.price}:'
            '${(line.taxes.map((t) => t.id).toList()..sort()).join(',')}',
    ];
    return '${selectedCustomer?.id}|${fromDate.millisecondsSinceEpoch}|'
        '${toDate.millisecondsSinceEpoch}|${_day(quotationDate)}|'
        '${_day(expirationDate)}|${selectedPaymentTerm?.id}|${lines.join(';')}';
  }

  /// Records the order as it stands as the thing changes are measured from.
  void captureLoadedState() {
    _loadedSignature = _orderSignature();
    _loadedLineCount = selectedProducts.length;
    _loadedQuotationDate = quotationDate;
    _loadedExpirationDate = expirationDate;
    _loadedPaymentTermId = selectedPaymentTerm?.id;
  }

  /// True when the order differs from how it was loaded — a different
  /// customer, period, expiry, quotation date or payment terms, or an added,
  /// removed or edited line.
  bool get hasOrderChanges =>
      _loadedSignature != null &&
      (_orderSignature() != _loadedSignature || hasPendingLineDeletions);

  DateTime quotationDate = DateTime.now();
  DateTime expirationDate = DateTime.now().add(const Duration(days: 365));
  DateTime fromDate = DateTime.now();
  DateTime toDate = DateTime.now().add(const Duration(days: 1));

  double orderSubtotal = 0.0;
  double orderTaxTotal = 0.0;
  double orderGrandTotal = 0.0;

  int? editingOrderId;
  int? editingOrderLineId;
  String? editingOrderName;

  /// The `state` of the order being edited.
  ///
  /// Decides whether a line can be deleted at all: Odoo's
  /// `_unlink_except_confirmed` refuses to unlink a line once its order is
  /// confirmed, because it has to keep it to track what was invoiced or
  /// delivered.
  String? editingOrderState;

  /// Lines the user removed while editing, not yet applied to the server.
  ///
  /// Editing an existing order used to delete a line the moment the bin was
  /// tapped, so abandoning the edit still left it gone — the order was changed
  /// by a button the user never confirmed. These are held until Update, and
  /// dropped if the form is left.
  final Set<int> _pendingLineDeletions = {};

  bool get hasPendingLineDeletions => _pendingLineDeletions.isNotEmpty;

  /// True when this screen opened an order that already existed, as opposed to
  /// the draft it creates itself for a new one.
  ///
  /// [isEditMode] cannot answer this: it is true as soon as a draft is created
  /// for a brand new order, which is exactly when deletes *should* be applied
  /// straight away.
  bool isEditingExistingOrder = false;

  /// Hands out the negative ids that mark a line as existing only on screen.
  int _nextLocalLineId = -1;

  /// Lines whose taxes the user has chosen themselves.
  ///
  /// An empty tax list means two different things: "the server has not told
  /// us yet" on a line just added, and "the user cleared them" on one they
  /// have edited. Sending null for both made clearing every tax impossible —
  /// Odoo simply recomputed the product's defaults and handed them back.
  final Set<int> _userSetTaxLines = {};

  final RentalOrderOnchangeService _pricing =
      const RentalOrderOnchangeService();

  /// True while the server is being asked what the unsaved order costs.
  bool pricingLines = false;

  bool isCreatingRental = false;
  bool editRentalLoading = false;

  List<ProductVariantModel> variants = [];
  bool variantsLoading = false;

  /// Returns a human-readable duration string for the rental period.
  String get duration {
    final days = toDate.difference(fromDate).inDays;
    if (days <= 1) return '$days day';
    return '$days days';
  }

  bool rentalDatesChanged = false;
  bool updatingRentalPrices = false;

  bool get isEditMode => editingOrderId != null;
  // ... existing variables ...

  bool _hasStockModule = false;
  bool get hasStockModule => _hasStockModule;

  /// Checks if the 'stock' module is installed on the Odoo server.
  Future<void> checkStockModuleInstalled() async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'ir.module.module',
        'method': 'search_count',
        'args': [
          [
            ['name', '=', 'stock'],
            ['state', '=', 'installed'],
          ],
        ],
        'kwargs': {},
      });

      _hasStockModule = result is int && result > 0;
      notifyListeners();
    } catch (e) {
      _hasStockModule = false;
    }
  }

  /// Tells the user a customer is needed, and returns false.
  ///
  /// A line cannot be priced without one: the pricelist, and therefore every
  /// price on the order, comes from the customer.
  bool requireCustomer(BuildContext context) {
    if (selectedCustomer != null) return true;

    showDialog(
      context: context,
      builder: (ctx) => CommonDialog(
        title: 'Customer Required',
        message: 'Please select a customer before adding products.',
        icon: HugeIcons.strokeRoundedUser,
        primaryLabel: 'Select Customer',
        onPrimary: () => Navigator.of(ctx).pop(),
        topIconCentered: true,
      ),
    );
    return false;
  }

  /// Adds a product to the order being built, without saving anything.
  ///
  /// A new order is assembled entirely on screen and written once, when the
  /// user presses Create — the same as Odoo's own form, where a quotation
  /// does not exist until it is saved. Adding a product used to create a real
  /// `sale.order` so the server could price the line; [_repriceLocalOrder]
  /// gets those numbers through `onchange` instead, which prices a record
  /// that has not been saved.
  Future<void> addLocalLine({
    required int productId,
    required String fallbackName,
    double qty = 1.0,
    double? priceUnit,
    List<int>? taxIds,
  }) async {
    selectedProducts = [
      ...selectedProducts,
      ProductLine(
        id: _nextLocalLineId--,
        productId: productId,
        name: fallbackName,
        price: priceUnit ?? 0.0,
        quantity: qty.toInt(),
        taxes: taxIds == null
            ? const []
            : taxesList.where((t) => taxIds.contains(t.id)).toList(),
        subtotal: 0.0,
        tax: 0.0,
        lineTotal: 0.0,
      ),
    ];
    notifyListeners();

    await _repriceLocalOrder();
    ReviewService().trackSignificantEvent();
  }

  /// Removes a line that was never saved.
  void removeLocalLine(int lineId) {
    selectedProducts.removeWhere((line) => line.id == lineId);
    notifyListeners();
    _repriceLocalOrder();
  }

  /// Asks Odoo what the unsaved order costs, and adopts the answer.
  ///
  /// Prices, taxes and totals all belong to the server — duration, pricelist
  /// and tax rules are its business, and guessing at them here would produce
  /// an order that changes price the moment it is saved.
  ///
  /// [refreshPrices] drops the prices currently on the lines so Odoo works them
  /// out again — what a change of rental dates needs, since the price of a
  /// rental is a function of its duration.
  Future<void> _repriceLocalOrder({bool refreshPrices = false}) async {
    if (selectedProducts.isEmpty) {
      orderSubtotal = 0.0;
      orderTaxTotal = 0.0;
      orderGrandTotal = 0.0;
      notifyListeners();
      return;
    }
    if (selectedCustomer == null) return;

    // No early return on a missing customer: Odoo prices an empty pricelist
    // by falling back to the product's own price
    // (product.pricelist.item._compute_price is written for exactly that
    // case), so a line can be priced before a customer is chosen. This guard
    // was why Unit Price and Total stayed at 0.00 until one was picked.
    pricingLines = true;
    notifyListeners();

    try {
      final priced = await _pricing.price(
        partnerId: selectedCustomer!.id,
        fromDate: fromDate,
        toDate: toDate,
        pricelistId: selectedPricelist?.id,
        paymentTermId: selectedPaymentTerm?.id,
        lines: [
          for (final line in selectedProducts)
            RentalDraftLine(
              productId: line.productId,
              quantity: line.quantity.toDouble(),
              // A line the user has priced by hand keeps that price; one the
              // server has never seen lets it decide.
              priceUnit: !refreshPrices && line.isUnsaved && line.price > 0
                  ? line.price
                  : null,
              // Explicit once the user has touched them, even when empty;
              // null otherwise, which lets Odoo apply the product's defaults.
              taxIds: _userSetTaxLines.contains(line.id)
                  ? line.taxes.map((t) => t.id).toList()
                  : (line.taxes.isEmpty
                        ? null
                        : line.taxes.map((t) => t.id).toList()),
            ),
        ],
      );

      if (priced == null) {
        if (refreshPrices) throw StateError('Odoo could not price the order');
        return;
      }

      selectedProducts = [
        for (var i = 0; i < selectedProducts.length; i++)
          if (i < priced.lines.length)
            ProductLine(
              id: selectedProducts[i].id,
              productId: priced.lines[i].productId,
              name: priced.lines[i].name.isEmpty
                  ? selectedProducts[i].name
                  : priced.lines[i].name,
              price: priced.lines[i].priceUnit,
              quantity: priced.lines[i].quantity.toInt(),
              // The user's choice wins over the server's. `tax_ids` is a
              // computed field on sale.order.line (depends on product_id),
              // so an onchange recomputes the product's default taxes and
              // returns those — adopting them threw away the selection
              // before it was ever written.
              taxes: _userSetTaxLines.contains(selectedProducts[i].id)
                  ? selectedProducts[i].taxes
                  : taxesList
                        .where((t) => priced.lines[i].taxIds.contains(t.id))
                        .toList(),
              subtotal: priced.lines[i].subtotal,
              tax: priced.lines[i].tax,
              lineTotal: priced.lines[i].total,
            )
          else
            selectedProducts[i],
      ];

      orderSubtotal = priced.amountUntaxed;
      orderTaxTotal = priced.amountTax;
      orderGrandTotal = priced.amountTotal;
    } finally {
      pricingLines = false;
      notifyListeners();
    }
  }

  /// Recomputes the totals from the lines currently on screen.
  ///
  /// The server's `amount_*` fields still count a line that is only staged for
  /// deletion, so the totals have to be derived locally until Update applies
  /// the removals.
  void _recomputeTotalsFromLines() {
    orderSubtotal = selectedProducts.fold(0.0, (sum, l) => sum + l.subtotal);
    orderTaxTotal = selectedProducts.fold(0.0, (sum, l) => sum + l.tax);
    orderGrandTotal = selectedProducts.fold(0.0, (sum, l) => sum + l.lineTotal);
  }

  /// Reloads all order lines and totals from the current Odoo order.
  Future<void> reloadOrderLines() async {
    if (editingOrderId == null) return;

    final order = await OdooSessionManager.callKwWithCompany({
      'model': 'sale.order',
      'method': 'read',
      'args': [
        [editingOrderId],
        ['order_line', 'amount_untaxed', 'amount_tax', 'amount_total'],
      ],
      'kwargs': {},
    });

    orderSubtotal = (order[0]['amount_untaxed'] as num).toDouble();
    orderTaxTotal = (order[0]['amount_tax'] as num).toDouble();
    orderGrandTotal = (order[0]['amount_total'] as num).toDouble();

    final lineIds = order[0]['order_line'] as List;
    if (lineIds.isEmpty) {
      selectedProducts.clear();
      notifyListeners();
      return;
    }

    final compat = await OdooCompat.current();
    final String taxField = compat.saleLineTaxField;
    // `name` up to Odoo 19; on 20 it is only the description, and the text a
    // line is shown by — product name included — is `label`.
    final String textField = compat.saleLineTextField;

    final lines = await OdooSessionManager.callKwWithCompany({
      'model': 'sale.order.line',
      'method': 'read',
      'args': [
        lineIds,
        [
          'product_id',
          textField,
          'price_unit',
          'product_uom_qty',
          taxField,
          'price_subtotal',
          'price_tax',
          'price_total',
        ],
      ],
      'kwargs': {},
    });

    selectedProducts = (lines as List)
        // A confirmed order's line cannot be deleted, only zeroed, so a
        // removed line comes back from Odoo with a quantity of 0. Keeping it
        // in the list would mean the delete looked like it had done nothing.
        .where((line) => ((line['product_uom_qty'] as num?) ?? 0) > 0)
        // Staged deletions must not come back from the server on every
        // reload — to the user that line is already gone.
        .where((line) => !_pendingLineDeletions.contains(line['id']))
        .map<ProductLine>((line) {
          final product = line['product_id'] as List?;
          final int productId = product != null && product.isNotEmpty
              ? product[0]
              : 0;

          final rawTaxes = line[taxField];

          List<int> taxIds = [];
          if (rawTaxes is List) {
            taxIds = List<int>.from(rawTaxes);
          } else if (rawTaxes is int) {
            taxIds = [rawTaxes];
          }
          return ProductLine(
            id: line['id'],
            productId: productId,
            name: line[textField] ?? '',
            price: (line['price_unit'] as num?)?.toDouble() ?? 0.0,
            quantity: (line['product_uom_qty'] as num?)?.toInt() ?? 0,
            taxes: taxesList.where((t) => taxIds.contains(t.id)).toList(),
            subtotal: (line['price_subtotal'] as num?)?.toDouble() ?? 0.0,
            tax: (line['price_tax'] as num?)?.toDouble() ?? 0.0,
            lineTotal: (line['price_total'] as num?)?.toDouble() ?? 0.0,
          );
        })
        .toList();

    if (_pendingLineDeletions.isNotEmpty) _recomputeTotalsFromLines();

    notifyListeners();
  }

  bool creatingDraftOrder = false;

  // Update this method signature
  /// Creates a new sale order line for a given product.
  ///
  /// Returns the ID of the newly created line.
  /// Adds a product to the order being built.
  ///
  /// Nothing is written. The line is added on screen and priced through
  /// `onchange`, for an edit as much as for a new order — the server sees it
  /// only when Create or Update is pressed. No customer is needed either:
  /// Odoo prices against an empty pricelist by falling back to the product's
  /// own price, and repricing happens again once one is chosen.
  ///
  /// Returns the new line's local id, or null if the product is unknown.
  Future<int?> createOrderLine({
    required BuildContext context,
    required int productId,
    double qty = 1.0,
    bool showGlobalLoader = true,
    String? productName,
  }) async {
    // Named by the caller. [productId] is a `product.product` variant, while
    // `prductsList` holds `product.template` records, so looking the name up
    // there by this id never matched and every new line came through
    // unnamed.
    await addLocalLine(
      productId: productId,
      fallbackName: productName ?? '',
      qty: qty,
    );
    return selectedProducts.isEmpty ? null : selectedProducts.last.id;
  }

  /// Updates the quantity of a specific order line.
  Future<void> updateLineQty(int qty) async {
    final lineId = editingOrderLineId;
    if (lineId == null) return;

    // Local, then repriced through `onchange`. The server is written once,
    // on Create or Update.
    selectedProducts = [
      for (final line in selectedProducts)
        if (line.id == lineId)
          ProductLine(
            id: line.id,
            productId: line.productId,
            name: line.name,
            price: line.price,
            quantity: qty,
            taxes: line.taxes,
            subtotal: line.subtotal,
            tax: line.tax,
            lineTotal: line.lineTotal,
          )
        else
          line,
    ];
    notifyListeners();
    await _repriceLocalOrder();
  }

  /// Updates the unit price and taxes for the currently editing line.
  Future<void> updateLinePrice(double price, List<int> taxIds) async {
    final editedId = editingOrderLineId;
    if (editedId == null) return;

    // Local, then repriced. Nothing reaches the server until the user saves.
    selectedProducts = [
      for (final line in selectedProducts)
        if (line.id == editedId)
          ProductLine(
            id: line.id,
            productId: line.productId,
            name: line.name,
            price: price,
            quantity: line.quantity,
            taxes: taxesList.where((t) => taxIds.contains(t.id)).toList(),
            subtotal: line.subtotal,
            tax: line.tax,
            lineTotal: line.lineTotal,
          )
        else
          line,
    ];
    notifyListeners();
    await _repriceLocalOrder();
  }

  /// Replaces the taxes on the line being edited.
  ///
  /// Local, then repriced — the tax change reaches Odoo with everything else
  /// when the order is saved.
  Future<void> updateLineTaxes(List<int> taxIds) async {
    final editedId = editingOrderLineId;
    if (editedId == null) return;

    // From here on this line's taxes are the user's, not the product's.
    _userSetTaxLines.add(editedId);

    selectedProducts = [
      for (final line in selectedProducts)
        if (line.id == editedId)
          ProductLine(
            id: line.id,
            productId: line.productId,
            name: line.name,
            price: line.price,
            quantity: line.quantity,
            taxes: taxesList.where((t) => taxIds.contains(t.id)).toList(),
            subtotal: line.subtotal,
            tax: line.tax,
            lineTotal: line.lineTotal,
          )
        else
          line,
    ];
    notifyListeners();
    await _repriceLocalOrder();
  }

  /// Removes the line currently being edited.
  ///
  /// While editing an existing order this only stages the removal — the server
  /// is not touched until [updateRentalOrder]. Deleting outright, as this used
  /// to, meant backing out of an edit still left the line gone from a real
  /// order. In create mode the order is a draft this screen owns, so the
  /// delete is applied immediately.
  ///
  /// Returns whether it succeeded and, on failure, a sentence to show.
  Future<({bool ok, String? message})> cancelEditingLine() async {
    final lineId = editingOrderLineId;
    if (lineId == null) return (ok: true, message: null);

    // Never written, so there is nothing to delete — it just goes.
    if (lineId < 0) {
      editingOrderLineId = null;
      removeLocalLine(lineId);
      return (ok: true, message: null);
    }

    // Staged, not deleted. The removal is written with everything else when
    // the user presses Update — so backing out of an edit leaves the order
    // exactly as they found it.
    _pendingLineDeletions.add(lineId);
    selectedProducts.removeWhere((line) => line.id == lineId);
    editingOrderLineId = null;
    _recomputeTotalsFromLines();
    notifyListeners();
    return (ok: true, message: null);
  }

  /// Writes the lines as the user left them.
  ///
  /// New lines are `(0, 0, ...)`, edited ones `(1, id, ...)` and removals
  /// `(2, id, 0)` — the same commands Odoo's own client sends when a form is
  /// saved. Nothing on this screen touches `sale.order.line` before this runs.
  ///
  /// A confirmed order is the exception: Odoo refuses to unlink its lines, so
  /// those are zeroed instead, which is what its web client does too.
  Future<void> _writeLineChanges() async {
    if (editingOrderId == null) return;

    final taxField = (await OdooCompat.current()).saleLineTaxField;
    final isConfirmed = editingOrderState == 'sale';

    final commands = <List<dynamic>>[
      for (final line in selectedProducts)
        if (line.isUnsaved)
          [
            0,
            0,
            {
              'product_id': line.productId,
              'product_uom_qty': line.quantity,
              'price_unit': line.price,
              if (line.taxes.isNotEmpty)
                taxField: [
                  [6, 0, line.taxes.map((t) => t.id).toList()],
                ],
            },
          ]
        else
          [
            1,
            line.id,
            {
              'product_uom_qty': line.quantity,
              'price_unit': line.price,
              taxField: [
                [6, 0, line.taxes.map((t) => t.id).toList()],
              ],
            },
          ],
      for (final lineId in _pendingLineDeletions)
        if (isConfirmed)
          [
            1,
            lineId,
            {'product_uom_qty': 0},
          ]
        else
          [2, lineId, 0],
    ];

    if (commands.isEmpty) return;

    await OdooSessionManager.callKwWithCompany({
      'model': 'sale.order',
      'method': 'write',
      'args': [
        [editingOrderId],
        {'order_line': commands},
      ],
      'kwargs': {
        'context': {'in_rental_app': true},
      },
    });

    _pendingLineDeletions.clear();
  }

  /// The readable part of an Odoo error.
  ///
  /// A raw `OdooException.toString()` is the whole error map with the server
  /// traceback in it, which is not something to put in front of a user.
  String _orderLineErrorMessage(Object error) {
    final text = error.toString();
    final match = RegExp(r'message: (.+?)(?:, arguments:|\n)').firstMatch(text);
    final message = match?.group(1)?.trim();
    if (message != null && message.isNotEmpty && message.length < 200) {
      return message;
    }
    return 'Could not remove this line. Please try again.';
  }

  /// Loads data from an existing Odoo order into the provider for editing.
  Future<void> loadFromExistingOrder({
    required BuildContext context,
    required RentalOrderItem order,
    required List<FetchedOrderLineModel> orderLines,
  }) async {
    editRentalLoading = true;
    notifyListeners();

    selectedProducts.clear();
    editingOrderId = order.id;
    editingOrderName = order.code;
    editingOrderState = order.orderState;
    isEditingExistingOrder = true;
    rentalDatesChanged = false;
    _pendingLineDeletions.clear();

    final companyProvider = Provider.of<CompanyProvider>(
      context,
      listen: false,
    );

    final partnerResponse = await OdooSessionManager.callKwWithCompany({
      'model': 'res.partner',
      'method': 'read',
      'args': [
        [order.customerId],
        ['id', 'name', 'email', 'phone', 'image_1920'],
      ],
      'kwargs': {},
    });

    if (partnerResponse is List && partnerResponse.isNotEmpty) {
      selectedCustomer = Customer.fromJson(partnerResponse.first);
      customerController.text = selectedCustomer!.name;
      customerIsSelected = true;
    }

    quotationDate = order.orderDate ?? DateTime.now();
    expirationDate = quotationDate;

    fromDate = DateTime.tryParse(order.startDate) ?? DateTime.now();
    toDate = DateTime.tryParse(order.endDate) ?? DateTime.now();

    selectedPaymentTerm = null;
    paymentTermController.text = order.paymentTerm ?? '';
    await _loadOrderHeader(order);

    await reloadOrderLines();
    captureLoadedState();

    editRentalLoading = false;
    notifyListeners();
  }

  /// Reads what [RentalOrderItem] does not carry: the order's expiry date, and
  /// its payment term as a record rather than a name.
  ///
  /// Without this the form opened with an empty payment term and an expiry
  /// copied from the order date, and Update — which writes only what changed —
  /// could not tell a change the user made from a default it had invented.
  /// A failed read leaves those defaults, as before.
  Future<void> _loadOrderHeader(RentalOrderItem order) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'read',
        'args': [
          [order.id],
          ['validity_date', 'payment_term_id'],
        ],
        'kwargs': {},
      });
      if (result is! List || result.isEmpty) return;
      final header = result.first as Map;

      final validity = header['validity_date'];
      if (validity is String && validity.isNotEmpty) {
        final date = DateTime.tryParse(validity);
        if (date != null) expirationDate = date;
      }

      final term = header['payment_term_id'];
      if (term is List && term.length >= 2 && term[0] is int) {
        selectedPaymentTerm = PaymentTerm(
          id: term[0] as int,
          name: term[1].toString(),
        );
        paymentTermController.text = selectedPaymentTerm!.name;
      }
    } catch (e) {
    }
  }

  /// Selects a specific product variant and adds it to the order.
  Future<void> selectVariant(
    BuildContext context,
    ProductVariantModel variant,
  ) async {
    final lineId = await createOrderLine(
      context: context,
      productId: variant.id,
    );

    if (lineId == null) return;

    editingOrderLineId = lineId;
    notifyListeners();
  }

  /// Subtotal of the current rental order.
  double get subtotal => orderSubtotal;

  /// Total tax amount for the current rental order.
  double get totalTax => orderTaxTotal;

  /// Grand total for the current rental order.
  double get grandTotal => orderGrandTotal;
  bool productLoading = false;
  bool isFetchingMoreProduct = false;
  bool hasMoreProduct = true;

  int productOffset = 0;
  static const int pageSize = 10;

  /// Fetches a list of rentable products based on the search [query].
  Future<void> fetchProducts(
    BuildContext context,
    String query, {
    bool isLoadMore = false,
  }) async {
    final companyProvider = Provider.of<CompanyProvider>(
      context,
      listen: false,
    );

    if (isLoadMore) {
      if (isFetchingMoreProduct || !hasMoreProduct) return;
      isFetchingMoreProduct = true;
    } else {
      productLoading = true;
      productOffset = 0;
      hasMoreProduct = true;
      prductsList.clear();
      // Ensure we check for the module before the first fetch
      if (prductsList.isEmpty) {
        await checkStockModuleInstalled();
      }
    }

    notifyListeners();

    // Dynamically build fields list
    final List<String> fields = [
      'name',
      'display_price',
      'product_variant_count',
      // Odoo's internal reference, shown as the SKU in the picker.
      'default_code',
      // The picker draws a thumbnail; without this every row fell back to a
      // generic package glyph.
      'image_128',
    ];

    if (_hasStockModule) {
      fields.add('qty_available');
    }

    try {
      // Which products count as rentable depends on the server's rental model
      // (`rent_ok` before Odoo 20, `rent_periodicity` on it), so the server is
      // asked before the domain is built.
      final compat = await OdooCompat.current();

      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'product.template',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            // Odoo's own product search matches the reference as well as the
            // name, which is what makes typing a SKU find anything.
            '|',
            ['name', 'ilike', query],
            ['default_code', 'ilike', query],
            ...compat.rentableProductDomain,
            [
              'company_id',
              'in',
              [companyProvider.selectedCompanyId, false],
            ],
          ],
          'fields': fields,
          'limit': pageSize,
          'offset': productOffset,
        },
      });

      final fetched = (response as List)
          .map((e) => ProductModel.fromJson(e))
          .toList();

      prductsList.addAll(fetched);
      productOffset += pageSize;
      hasMoreProduct = fetched.length == pageSize;
    } catch (e) {
    } finally {
      productLoading = false;
      isFetchingMoreProduct = false;
      notifyListeners();
    }
  }

  /// Fetches variants for a product template and opens the variant selection dialog.
  Future<void> fetchVariantsAndOpenDialog(
    BuildContext context, {
    required int templateId,
    required String templateName,
  }) async {
    variantsLoading = true;
    variants.clear();
    notifyListeners();

    // Dynamically build fields list
    final List<String> fields = [
      'id',
      'display_name',
      'list_price',
      'taxes_id',
    ];

    if (_hasStockModule) {
      fields.add('qty_available');
    }

    try {
      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['product_tmpl_id', '=', templateId],
            ['active', '=', true],
          ],
          'fields': fields,
        },
      });

      variants = (response as List)
          .map((e) => ProductVariantModel.fromJson(e))
          .toList();

      openVariantDialog(context, templateName);
    } catch (e) {
    } finally {
      variantsLoading = false;
      notifyListeners();
    }
  }

  /// Fetches a single variant ID for a product template.
  Future<int> fetchSingleVariantId({required int templateId}) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'product.product',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['product_tmpl_id', '=', templateId],
          ['active', '=', true],
        ],
        'fields': ['id'],
        'limit': 1,
      },
    });

    if (result.isEmpty) {
      throw Exception('No variant found for template $templateId');
    }

    return result.first['id'] as int;
  }

  /// Opens the variant selection dialog.
  void openVariantDialog(BuildContext context, String templateName) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (_) =>
          VariantDialog(templateName: templateName, parentContext: context),
    );
  }

  /// Confirms the current draft order as a sale/rental order in Odoo.
  /// Writes the order the user has built, as a quotation.
  ///
  /// One `create` carrying every line as an Odoo command, the way the web
  /// client saves a form — rather than a draft written when the first product
  /// was added and patched from then on. Nothing reaches the database until
  /// this runs, so abandoning the screen leaves nothing behind.
  Future<bool> createRentalOrder(BuildContext context) async {
    if (selectedCustomer == null) return false;

    isCreatingRental = true;
    notifyListeners();

    final companyId = Provider.of<CompanyProvider>(
      context,
      listen: false,
    ).selectedCompanyId;

    final compat = await OdooCompat.current();
    final taxField = compat.saleLineTaxField;

    try {
      // An order created by this screen earlier in the session — if the user
      // came back to it — is reused rather than duplicated.
      if (editingOrderId == null) {
        final orderId = await OdooSessionManager.callKwWithCompany({
          'model': 'sale.order',
          'method': 'create',
          'args': [
            {
              'partner_id': selectedCustomer!.id,
              'company_id': companyId,
              // Computed from the dates on Odoo 20, which ignores it.
              if (!compat.usesRentPeriodicity) 'is_rental_order': true,
              if (selectedPaymentTerm != null)
                'payment_term_id': selectedPaymentTerm!.id,
              'rental_start_date': DateFormat(
                'yyyy-MM-dd HH:mm:ss',
              ).format(fromDate.toUtc()),
              'rental_return_date': DateFormat(
                'yyyy-MM-dd HH:mm:ss',
              ).format(toDate.toUtc()),
              'validity_date': DateFormat('yyyy-MM-dd').format(expirationDate),
              'order_line': [
                for (final line in selectedProducts)
                  [
                    0,
                    0,
                    {
                      'product_id': line.productId,
                      'product_uom_qty': line.quantity,
                      'price_unit': line.price,
                      // Sent whenever the user has touched the taxes, even to
                      // clear them — otherwise clearing on a new order left
                      // Odoo free to reapply the product's defaults.
                      if (line.taxes.isNotEmpty ||
                          _userSetTaxLines.contains(line.id))
                        taxField: [
                          [6, 0, line.taxes.map((t) => t.id).toList()],
                        ],
                    },
                  ],
              ],
            },
          ],
          'kwargs': {
            'context': {'in_rental_app': true},
          },
        });

        editingOrderId = orderId as int;
      }

      // Deliberately not confirmed. A new order is a quotation — `draft` —
      // exactly as it is in Odoo, where Confirm is a separate action on the
      // order itself. This used to confirm immediately (originally by
      // writing `state: 'sale'` outright, which also skipped Odoo's own
      // confirmation logic), so a new rental could never be seen, edited or
      // cancelled as a quotation.
      ReviewService().trackSignificantEvent();
      return true;
    } catch (e) {
      return false;
    } finally {
      isCreatingRental = false;
      notifyListeners();
    }
  }

  /// Deletes a draft this screen created, when it is abandoned.
  ///
  /// A new order no longer writes anything before Create, so there is usually
  /// nothing to clean up. This still runs for the case where Create partly
  /// succeeded — the order was written but confirming it failed — leaving an
  /// unconfirmed order the user never saw.
  Future<void> discardDraftOrderIfAbandoned() async {
    final draftId = editingOrderId;
    if (draftId == null) return;
    if (isEditingExistingOrder) return;

    try {
      await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'unlink',
        'args': [
          [draftId],
        ],
        'kwargs': {},
      });
    } catch (e) {
      // The user is on their way out; an order that outlives them is untidy
      // rather than harmful.
    }

    editingOrderId = null;
    editingOrderName = null;
  }

  /// Opens the customer selection dropdown.
  void openCustomerDropdown() {
    showCustomerDropdown = true;
    notifyListeners();
  }

  /// Closes the customer selection dropdown.
  void closeCustomerDropdown() {
    showCustomerDropdown = false;
    notifyListeners();
  }

  /// Sets the selected [customer] and updates the UI.
  void setCustomer(Customer customer) {
    selectedCustomer = customer;
    customerController.text = customer.name;
    customerIsSelected = true;
    customerList.clear();
    showCustomerDropdown = false;
    notifyListeners();
  }

  /// Removes the currently selected customer.
  void removeCustomer() {
    selectedCustomer = null;
    customerIsSelected = false;
    customerController.clear();
    notifyListeners();
  }

  /// Searches for customers matching the [query].
  Future<void> searchCustomers(BuildContext context, String query) async {
    try {
      isCustomerloading = true;
      notifyListeners();

      final companyProvider = Provider.of<CompanyProvider>(
        context,
        listen: false,
      );
      final mainId = companyProvider.selectedCompanyId;

      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['name', 'ilike', query],
            [
              'company_id',
              'in',
              [mainId, false],
            ],
          ],
          'fields': ['id', 'name', 'email', 'phone', 'image_1920'],
          'limit': 5,
        },
      });

      customerList = (result as List).map((e) => Customer.fromJson(e)).toList();
    } finally {
      isCustomerloading = false;
      notifyListeners();
    }
  }

  /// Sets the expiration date for the quotation.
  void setExpirationDate(DateTime date) {
    expirationDate = date;
    notifyListeners();
  }

  /// Sets the quotation date.
  void setQuotationDate(DateTime date) {
    quotationDate = date;
    notifyListeners();
  }

  /// Updates the starting date for the rental period.
  Future<void> setFromDate(DateTime date, BuildContext context) async {
    fromDate = date;

    if (toDate.isBefore(fromDate)) {
      toDate = fromDate.add(const Duration(hours: 1));
    }
    rentalDatesChanged = true;
    notifyListeners();
  }

  /// Updates the return date for the rental period.
  Future<void> setToDate(DateTime date, BuildContext context) async {
    toDate = date;

    if (toDate.isBefore(fromDate)) {
      toDate = fromDate.add(const Duration(hours: 1));
    }
    rentalDatesChanged = true;
    notifyListeners();
  }

  /// True when the order loaded for editing may still be written to.
  ///
  /// Mirrors [RentalOrderItem.isEditable]: a quotation only.
  bool get canEditLoadedOrder =>
      editingOrderState == null ||
      editingOrderState == 'draft' ||
      editingOrderState == 'sent';

  Future<bool> updateRentalOrder(BuildContext context) async {
    // Belt and braces: the edit action is hidden for a confirmed or
    // cancelled order, so reaching here with one means something routed
    // around that — and writing to it would be worse than refusing.
    if (!canEditLoadedOrder) {
      return false;
    }

    // Start Loading
    isUpdatingRental = true;
    notifyListeners();

    try {
      final compat = await OdooCompat.current();

      // Every line change the user made — added, edited, removed — written
      // in one go as Odoo commands, before anything else. A failure here
      // stops the update rather than leaving it half applied.
      await _writeLineChanges();

      // ... [Keep all your existing logic inside this try block] ...
      // 1. Snapshot Tax Preferences
      final Map<int, List<int>> userTaxPreferences = {
        for (var line in selectedProducts)
          line.id: line.taxes.map((t) => t.id).toList(),
      };

      final companyProvider = Provider.of<CompanyProvider>(
        context,
        listen: false,
      );
      final mainId = companyProvider.selectedCompanyId;

      // 2. Write Header
      await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'write',
        'args': [
          [editingOrderId],
          {
            'partner_id': selectedCustomer?.id,
            'company_id': mainId,
            'state': 'draft',
            // Computed from the dates on Odoo 20, which ignores it.
            if (!compat.usesRentPeriodicity) 'is_rental_order': true,
            'rental_start_date': DateFormat(
              'yyyy-MM-dd HH:mm:ss',
            ).format(fromDate.toUtc()),
            'rental_return_date': DateFormat(
              'yyyy-MM-dd HH:mm:ss',
            ).format(toDate.toUtc()),
            ..._changedHeaderValues(),
          },
        ],
        'kwargs': {},
      });

      // 3. Re-apply Tax Preferences (Logic from your code)
      final String taxField = compat.saleLineTaxField;

      final List<int> lineIds = selectedProducts.map((e) => e.id).toList();
      final dynamic freshLinesResult =
          await OdooSessionManager.callKwWithCompany({
            'model': 'sale.order.line',
            'method': 'read',
            'args': [
              lineIds,
              ['id', 'price_unit', 'price_subtotal', taxField],
            ],
            'kwargs': {},
          });

      final List<dynamic> freshLines = freshLinesResult as List<dynamic>;

      for (final freshLine in freshLines) {
        final int lineId = freshLine['id'];
        final List<int> preferredTaxIds = userTaxPreferences[lineId] ?? [];
        double? newUnitPrice;

        if (preferredTaxIds.isEmpty) {
          final double subtotal = (freshLine['price_subtotal'] as num)
              .toDouble();
          final double currentUnit = (freshLine['price_unit'] as num)
              .toDouble();

          if (subtotal != currentUnit) {
            newUnitPrice = subtotal;
          }
        }

        final List<List<dynamic>> taxCommand = [
          [6, 0, preferredTaxIds],
        ];
        final Map<String, dynamic> writeValues = {taxField: taxCommand};

        if (newUnitPrice != null) {
          writeValues['price_unit'] = newUnitPrice;
        }

        await OdooSessionManager.callKwWithCompany({
          'model': 'sale.order.line',
          'method': 'write',
          'args': [
            [lineId],
            writeValues,
          ],
          'kwargs': {
            'context': {'in_rental_app': true},
          },
        });
      }

      await reloadOrderLines();
      captureLoadedState();
      if (context.mounted) {
        await Provider.of<RentalOrderProvider>(
          context,
          listen: false,
        ).searchRentalOrders(context, searchQuery: null);
      }
      return true;
    } catch (e) {
      return false;
    } finally {
      // Stop Loading regardless of success or failure
      isUpdatingRental = false;
      notifyListeners();
    }
  }

  /// Whether leaving now would throw away something the user did.
  ///
  /// An existing order always has a customer, lines and an id, so for one the
  /// answer is whether it differs from how it was opened — otherwise backing
  /// out of an order they never touched warned about changes that do not
  /// exist. A new order has nothing until the user has put something in it.
  /// The header fields the user changed since the order loaded: expiry,
  /// quotation date and payment terms. Only those — rewriting the rest would
  /// replace what the server holds with whatever the form happened to show.
  Map<String, dynamic> _changedHeaderValues() {
    final loadedExpiry = _loadedExpirationDate ?? expirationDate;
    final loadedQuotation = _loadedQuotationDate ?? quotationDate;

    return {
      if (_day(expirationDate) != _day(loadedExpiry))
        'validity_date': DateFormat('yyyy-MM-dd').format(expirationDate),
      if (_day(quotationDate) != _day(loadedQuotation))
        // The picker chooses a day; the order keeps its own time of day.
        'date_order': DateFormat('yyyy-MM-dd HH:mm:ss').format(
          DateTime(
            quotationDate.year,
            quotationDate.month,
            quotationDate.day,
            loadedQuotation.hour,
            loadedQuotation.minute,
            loadedQuotation.second,
          ).toUtc(),
        ),
      if (selectedPaymentTerm?.id != _loadedPaymentTermId)
        // `false` is how Odoo is told to empty a many2one.
        'payment_term_id': selectedPaymentTerm?.id ?? false,
    };
  }

  bool get hasUnsavedChanges {
    if (isEditingExistingOrder) return hasOrderChanges;
    return selectedCustomer != null ||
        selectedProducts.isNotEmpty ||
        editingOrderId != null;
  }

  void closePaymentDropdown() {
    showPaymentDropdown = false;
    notifyListeners();
  }

  Future<List<PaymentTerm>> fetchPaymentTerms(
    BuildContext context,
    String query, {
    int? currentCompanyId,
  }) async {
    try {
      paymentTermLoading = true;
      // Without this the flag was only ever read after the fetch had already
      // finished, so the spinner it drives never appeared.
      notifyListeners();

      final companyProvider = Provider.of<CompanyProvider>(
        context,
        listen: false,
      );
      final mainId = companyProvider.selectedCompanyId;

      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'account.payment.term',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['name', 'ilike', query],
            [
              'company_id',
              'in',
              [mainId, false],
            ],
          ],
          'fields': ['id', 'name'],
          'limit': 3,
        },
      });

      paymentTermLoading = false;

      if (result != null && result is List) {
        paymentTermsList = result
            .map((item) => PaymentTerm.fromJson(item as Map<String, dynamic>))
            .toList();
        notifyListeners();
        return paymentTermsList;
      }

      paymentTermsList = [];
      notifyListeners();
      return [];
    } catch (e) {
      paymentTermLoading = false;
      paymentTermsList = [];
      notifyListeners();
      return [];
    }
  }

  void setPaymentTerm(PaymentTerm term) {
    selectedPaymentTerm = term;
    paymentTermController.text = term.name;
    closePaymentDropdown();
    notifyListeners();
  }

  /// Unsets the payment term — the order then falls back to the customer's own,
  /// which is what Odoo does with an empty field.
  void clearPaymentTerm() {
    selectedPaymentTerm = null;
    paymentTermController.clear();
    closePaymentDropdown();
    notifyListeners();
  }

  void openPaymentDropdown() {
    showPaymentDropdown = true;
    notifyListeners();
  }

  Future<void> fetchTaxes(BuildContext context, {int? currentCompanyId}) async {
    final companyProvider = Provider.of<CompanyProvider>(
      context,
      listen: false,
    );

    final mainId = companyProvider.selectedCompanyId;

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'account.tax',
      'method': 'search_read',
      'args': [],
      'kwargs': {
        'domain': [
          ['type_tax_use', '=', 'sale'],
          ['company_id', '=', mainId],
        ],
        'fields': ['id', 'display_name', 'amount'],
      },
    });

    taxesList = (result as List).map((tax) => TaxModel.fromJson(tax)).toList();

    notifyListeners();
  }

  void clearRentalQutationStates() {
    showCustomerDropdown = false;
    customerIsSelected = false;
    showPricelistDropdown = false;
    showPaymentDropdown = false;
    isCustomerloading = false;
    paymentTermLoading = false;

    selectedCustomer = null;
    selectedPaymentTerm = null;
    selectedPricelist = null;

    customerList.clear();
    pricelistsList.clear();
    paymentTermsList.clear();
    prductsList.clear();
    selectedProducts.clear();
    taxesList.clear();
    variants.clear();

    customerController.clear();
    pricelistController.clear();
    paymentTermController.clear();

    quotationDate = DateTime.now();
    expirationDate = DateTime.now().add(const Duration(days: 365));
    fromDate = DateTime.now();
    toDate = DateTime.now().add(const Duration(days: 1));

    orderSubtotal = 0.0;
    orderTaxTotal = 0.0;
    orderGrandTotal = 0.0;

    // Staged removals belong to the edit that is being abandoned.
    _pendingLineDeletions.clear();
    _userSetTaxLines.clear();
    _nextLocalLineId = -1;
    rentalDatesChanged = false;
    updatingRentalPrices = false;
    isEditingExistingOrder = false;
    _loadedSignature = null;
    _loadedLineCount = 0;
    _loadedQuotationDate = null;
    _loadedExpirationDate = null;
    _loadedPaymentTermId = null;
    editingOrderState = null;

    editingOrderId = null;
    editingOrderLineId = null;
    editingOrderName = null;

    isCreatingRental = false;
    editRentalLoading = false;

    productOffset = 0;
    productLoading = false;
    isFetchingMoreProduct = false;
    hasMoreProduct = true;

    variantsLoading = false;

    notifyListeners();
  }

  void restEdittoCreate() {
    editingOrderId = null;
    editingOrderName = null;
    notifyListeners();
  }

  Future<void> actionUpdateRentalPrices(BuildContext context) async {
    if (selectedProducts.isEmpty || !rentalDatesChanged) return;

    updatingRentalPrices = true;
    notifyListeners();

    try {
      // Priced through `onchange`, the same as every other change on this
      // screen. The lines only exist on screen until Create/Update, so asking
      // the server to reprice the saved order and reloading it (what this used
      // to do) threw away every unsaved line, plus any quantity, price or
      // removal not yet written.
      await _repriceLocalOrder(refreshPrices: true);
      rentalDatesChanged = false;
      if (context.mounted) {
        CustomSnackbar.showSuccess(context, 'Rental prices updated');
      }
    } catch (e) {
      // Keep the flag so the button stays and the user can retry.
      if (context.mounted) {
        CustomSnackbar.showError(
          context,
          'Could not update rental prices. Please try again.',
        );
      }
    } finally {
      updatingRentalPrices = false;
      notifyListeners();
    }
  }
}

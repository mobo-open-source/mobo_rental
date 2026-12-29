import 'package:intl/intl.dart';

import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';

/// One line of an order that has not been saved.
///
/// [serverId] is null for a line the user has just added; an existing line
/// keeps its id so the same draft can describe an edit as well as a creation.
class RentalDraftLine {
  const RentalDraftLine({
    required this.productId,
    required this.quantity,
    this.serverId,
    this.priceUnit,
    this.taxIds,
  });

  final int productId;
  final double quantity;
  final int? serverId;

  /// Set only when the user typed a price, which must survive the server's
  /// own pricing. Null lets Odoo compute it from the pricelist and duration.
  final double? priceUnit;

  /// Likewise for taxes: null means "whatever Odoo picks".
  final List<int>? taxIds;
}

/// What Odoo computed for one line.
class RentalPricedLine {
  const RentalPricedLine({
    required this.productId,
    required this.name,
    required this.quantity,
    required this.priceUnit,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.taxIds,
    this.serverId,
  });

  final int productId;
  final String name;
  final double quantity;
  final double priceUnit;
  final double subtotal;
  final double tax;
  final double total;
  final List<int> taxIds;
  final int? serverId;
}

/// An order's lines and totals as Odoo has priced them.
class RentalPricedOrder {
  const RentalPricedOrder({
    required this.lines,
    required this.amountUntaxed,
    required this.amountTax,
    required this.amountTotal,
  });

  final List<RentalPricedLine> lines;
  final double amountUntaxed;
  final double amountTax;
  final double amountTotal;
}

/// Prices an order that does not exist yet.
///
/// This is how Odoo's own web client fills in a form before it is saved: it
/// hands the server the current state of the form and asks what the computed
/// fields would be. Without it, the app has to create a real `sale.order` just
/// to find out what a line costs — which is why adding a product used to
/// produce an order in the database before the user had pressed anything.
///
/// `onchange(values, field_names, fields_spec)` has the same signature in
/// Odoo 17 through 20. Passing an empty `field_names` is the documented way to
/// price a record built from scratch: the server fills in defaults, runs the
/// computes and the onchange methods, and returns everything named in
/// `fields_spec`.
class RentalOrderOnchangeService {
  const RentalOrderOnchangeService();

  static final DateFormat _odooDateTime = DateFormat('yyyy-MM-dd HH:mm:ss');

  /// Asks the server what this order would cost.
  ///
  /// [orderId] prices an existing order's pending state; null prices a new
  /// one. Returns null when the server could not be reached or answered with
  /// something unusable — the caller decides whether that is fatal.
  /// A null [partnerId] is allowed. Odoo prices against an empty pricelist by
  /// falling back to the product's own price — `product.pricelist.item.
  /// _compute_price` is written for exactly that case — so products can be
  /// added before a customer is chosen, and repriced when one is.
  Future<RentalPricedOrder?> price({
    int? orderId,
    required int? partnerId,
    required DateTime fromDate,
    required DateTime toDate,
    required List<RentalDraftLine> lines,
    int? companyId,
    int? pricelistId,
    int? paymentTermId,
  }) async {
    final compat = await OdooCompat.current();
    final taxField = compat.saleLineTaxField;
    // What the line is shown by: `name` up to Odoo 19, `label` on 20, where
    // `name` no longer carries the product's own name.
    final textField = compat.saleLineTextField;

    final values = <String, dynamic>{
      if (partnerId != null) 'partner_id': partnerId,
      // Odoo 20 computes this from the dates below, and ignores a value sent
      // for it.
      if (!compat.usesRentPeriodicity) 'is_rental_order': true,
      'rental_start_date': _odooDateTime.format(fromDate.toUtc()),
      'rental_return_date': _odooDateTime.format(toDate.toUtc()),
      if (companyId != null) 'company_id': companyId,
      if (pricelistId != null) 'pricelist_id': pricelistId,
      if (paymentTermId != null) 'payment_term_id': paymentTermId,
      'order_line': [for (final line in lines) _commandFor(line, taxField)],
    };

    final fieldsSpec = <String, dynamic>{
      'amount_untaxed': <String, dynamic>{},
      'amount_tax': <String, dynamic>{},
      'amount_total': <String, dynamic>{},
      'order_line': {
        'fields': {
          'product_id': <String, dynamic>{},
          textField: <String, dynamic>{},
          'product_uom_qty': <String, dynamic>{},
          'price_unit': <String, dynamic>{},
          'price_subtotal': <String, dynamic>{},
          'price_tax': <String, dynamic>{},
          'price_total': <String, dynamic>{},
          taxField: <String, dynamic>{},
        },
      },
    };

    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'onchange',
        'args': [
          orderId == null ? <int>[] : [orderId],
          values,
          // Empty: the documented way to ask for a record computed from
          // scratch rather than reacting to one edited field.
          <String>[],
          fieldsSpec,
        ],
        'kwargs': {
          'context': {'in_rental_app': true},
        },
      });

      if (result is! Map) {
        return null;
      }
      final value = result['value'];
      if (value is! Map) {
        return null;
      }

      final parsed = _parse(value, taxField, textField, lines);
      return parsed;
    } catch (e) {
      // Swallowing this is what turned a failed price request into a silent
      // 0.00 on every line, with nothing to explain it.
      return null;
    }
  }

  /// The Odoo command describing one line.
  ///
  /// A new line is `(0, 0, values)`; an existing one is `(1, id, values)`, so
  /// the server prices it against the record it already has rather than
  /// treating it as an addition.
  List<dynamic> _commandFor(RentalDraftLine line, String taxField) {
    final lineValues = <String, dynamic>{
      'product_id': line.productId,
      'product_uom_qty': line.quantity,
      if (line.priceUnit != null) 'price_unit': line.priceUnit,
      if (line.taxIds != null)
        taxField: [
          [6, 0, line.taxIds],
        ],
    };

    return line.serverId == null
        ? [0, 0, lineValues]
        : [1, line.serverId, lineValues];
  }

  RentalPricedOrder? _parse(
    Map<dynamic, dynamic> value,
    String taxField,
    String textField,
    List<RentalDraftLine> sent,
  ) {
    final rawLines = value['order_line'];
    final priced = <RentalPricedLine>[];

    if (rawLines is List) {
      var index = 0;
      for (final command in rawLines) {
        if (command is! List || command.length < 3) continue;
        final code = command[0];
        // 0 = create, 1 = update. Anything else carries no line values.
        if (code != 0 && code != 1) continue;

        final fields = command[2];
        if (fields is! Map) continue;

        // The server answers in the order it was asked, so the sent line at
        // the same position is what this describes — used only to carry the
        // server id across, never to override what Odoo computed.
        final sentLine = index < sent.length ? sent[index] : null;
        index++;

        priced.add(
          RentalPricedLine(
            productId: _idOf(fields['product_id']) ?? sentLine?.productId ?? 0,
            name: fields[textField]?.toString() ?? '',
            quantity: _toDouble(fields['product_uom_qty']),
            priceUnit: _toDouble(fields['price_unit']),
            subtotal: _toDouble(fields['price_subtotal']),
            tax: _toDouble(fields['price_tax']),
            total: _toDouble(fields['price_total']),
            taxIds: _idsOf(fields[taxField]),
            serverId:
                sentLine?.serverId ?? (code == 1 ? command[1] as int? : null),
          ),
        );
      }
    }

    return RentalPricedOrder(
      lines: priced,
      amountUntaxed: _toDouble(value['amount_untaxed']),
      amountTax: _toDouble(value['amount_tax']),
      amountTotal: _toDouble(value['amount_total']),
    );
  }

  static double _toDouble(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0;

  /// A many2one arrives as `[id, name]` when read, or a bare id when written.
  static int? _idOf(dynamic v) {
    if (v is int) return v;
    if (v is List && v.isNotEmpty && v.first is int) return v.first as int;
    if (v is Map && v['id'] is int) return v['id'] as int;
    return null;
  }

  /// A many2many arrives as a list of ids, or as commands after an onchange.
  ///
  /// An onchange answers with *link* commands — `[4, id, {id: id}]` — for a
  /// many2many that did not change, and a set (`[6, 0, ids]`) when it did, so
  /// both have to be read: taking only the set, as this once did, came back
  /// empty for every line whose taxes were simply the product's defaults.
  static List<int> _idsOf(dynamic v) {
    if (v is! List) return const [];
    final ids = <int>[];
    for (final entry in v) {
      if (entry is int) {
        ids.add(entry);
      } else if (entry is List && entry.isNotEmpty) {
        switch (entry[0]) {
          case 4: // link
            if (entry.length > 1 && entry[1] is int) ids.add(entry[1] as int);
          case 6: // set
            if (entry.length > 2 && entry[2] is List) {
              ids
                ..clear()
                ..addAll((entry[2] as List).whereType<int>());
            }
          case 3: // unlink
            if (entry.length > 1) ids.remove(entry[1]);
          case 5: // clear
            ids.clear();
        }
      } else if (entry is Map && entry['id'] is int) {
        ids.add(entry['id'] as int);
      }
    }
    return ids;
  }
}

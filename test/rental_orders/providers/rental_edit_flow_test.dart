import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/features/rental_orders/models/customer_model.dart';
import 'package:mobo_rental/features/rental_orders/models/order_line_model.dart';
import 'package:mobo_rental/features/rental_orders/models/payment_term_model.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_odoo.dart';

/// These run the real `loadFromExistingOrder` against a scripted server — the
/// path the Edit button takes — rather than setting provider fields by hand, so
/// they cover what the screen actually receives.

Map<String, dynamic> _serverLine(int id, {double qty = 2, double price = 10}) =>
    {
      'id': id,
      'product_id': [7, 'Camera'],
      'name': 'Camera',
      'price_unit': price,
      'product_uom_qty': qty,
      'tax_id': <int>[],
      'price_subtotal': qty * price,
      'price_tax': 0.0,
      'price_total': qty * price,
    };

Future<FakeOdoo> _serve({required List<Map<String, dynamic>> lines}) async {
  final server = FakeOdoo(serverVersion: '17.0');
  server.on('product.template.fields_get', fieldsGetAnswering({'rent_ok'}));
  server.on('res.partner.fields_get', fieldsGetAnswering({}));
  server.on('sale.order.line.fields_get', fieldsGetAnswering({}));
  server.on(
    'res.partner.read',
    (_) => [
      {
        'id': 3,
        'name': 'Ada',
        'email': false,
        'phone': false,
        'image_1920': false,
      },
    ],
  );
  server.on('sale.order.read', (call) {
    final fields = call.args[1] as List;
    // The order's header: what the model the screen is given does not carry.
    if (fields.contains('validity_date')) {
      return [
        {
          'validity_date': '2026-11-01',
          'payment_term_id': [5, '30 Days'],
        },
      ];
    }
    return [
      {
        'order_line': [for (final l in lines) l['id']],
        'amount_untaxed': 20.0,
        'amount_tax': 0.0,
        'amount_total': 20.0,
      },
    ];
  });
  server.on('sale.order.line.read', (_) => lines);
  server.on('sale.order.write', (_) => true);
  server.on('sale.order.line.write', (_) => true);
  await server.install();
  return server;
}

RentalOrderItem _order() => RentalOrderItem.fromJson({
  'id': 92,
  'name': 'S00092',
  'partner_id': [3, 'Ada'],
  'state': 'draft',
  'date_order': '2026-10-10 08:30:00',
  'rental_start_date': '2026-10-14 10:00:00',
  'rental_return_date': '2026-10-15 10:00:00',
  'amount_total': 20.0,
});

typedef _Opened = ({
  CreateRentalProvider provider,
  BuildContext context,
  FakeOdoo server,
});

/// Opens order S00092 the way the Edit button does.
Future<_Opened> _open(
  WidgetTester tester, {
  required List<Map<String, dynamic>> lines,
}) async {
  final server = await _serve(lines: lines);
  late BuildContext context;
  final provider = CreateRentalProvider();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => CompanyProvider()),
        ChangeNotifierProvider.value(value: provider),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  await tester.runAsync(
    () => provider.loadFromExistingOrder(
      context: context,
      order: _order(),
      orderLines: const [],
    ),
  );
  return (provider: provider, context: context, server: server);
}

ProductLine _extraLine() => ProductLine(
  id: -1,
  productId: 8,
  name: 'Tripod',
  price: 5,
  quantity: 1,
  taxes: const [],
  subtotal: 5,
  tax: 0,
  lineTotal: 5,
);

void main() {
  group('an order that has products', () {
    testWidgets('opens with Update off and nothing to lose', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);

      expect(o.provider.selectedProducts, hasLength(1));
      expect(o.provider.canSubmitOrder, isFalse);
      expect(o.provider.hasUnsavedChanges, isFalse);
    });

    testWidgets('changing the rental date turns Update on', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);

      await o.provider.setFromDate(DateTime(2026, 10, 16, 9), o.context);

      expect(o.provider.canSubmitOrder, isTrue);
      expect(o.provider.hasUnsavedChanges, isTrue);
    });

    testWidgets('putting both dates back turns it off again', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      await o.provider.setFromDate(DateTime(2026, 10, 16, 9), o.context);
      expect(o.provider.canSubmitOrder, isTrue);

      await o.provider.setFromDate(DateTime(2026, 10, 14, 10), o.context);
      await o.provider.setToDate(DateTime(2026, 10, 15, 10), o.context);

      expect(o.provider.canSubmitOrder, isFalse);
    });

    testWidgets('changing the customer turns Update on', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);

      o.provider.setCustomer(Customer(id: 4, name: 'Grace', phone: null));

      expect(o.provider.canSubmitOrder, isTrue);
    });

    testWidgets('may not be saved emptied of its products', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);

      o.provider.selectedProducts = [];
      await o.provider.setFromDate(DateTime(2026, 10, 16, 9), o.context);

      expect(o.provider.hasOrderChanges, isTrue);
      expect(o.provider.canSubmitOrder, isFalse);
    });
  });

  group('an order that has no products', () {
    // The case that looked broken: Update stayed off whatever was changed,
    // because the form insisted on a product that the order never had.
    testWidgets('opens with Update off and nothing to lose', (tester) async {
      final o = await _open(tester, lines: []);

      expect(o.provider.selectedProducts, isEmpty);
      expect(o.provider.canSubmitOrder, isFalse);
      expect(o.provider.hasUnsavedChanges, isFalse);
    });

    testWidgets('changing the rental date turns Update on', (tester) async {
      final o = await _open(tester, lines: []);

      await o.provider.setFromDate(DateTime(2026, 10, 16, 9), o.context);

      expect(o.provider.canSubmitOrder, isTrue);
    });

    testWidgets('changing the return date turns Update on', (tester) async {
      final o = await _open(tester, lines: []);

      await o.provider.setToDate(DateTime(2026, 10, 20, 9), o.context);

      expect(o.provider.canSubmitOrder, isTrue);
    });

    testWidgets('changing the customer turns Update on', (tester) async {
      final o = await _open(tester, lines: []);

      o.provider.setCustomer(Customer(id: 4, name: 'Grace', phone: null));

      expect(o.provider.canSubmitOrder, isTrue);
    });

    testWidgets('adding a product turns Update on', (tester) async {
      final o = await _open(tester, lines: []);

      o.provider.selectedProducts = [_extraLine()];

      expect(o.provider.canSubmitOrder, isTrue);
    });

    testWidgets('undoing the change turns it off again', (tester) async {
      // Moving the start date forward drags the return date with it, so
      // undoing it means putting both back.
      final o = await _open(tester, lines: []);
      await o.provider.setFromDate(DateTime(2026, 10, 16, 9), o.context);
      expect(o.provider.canSubmitOrder, isTrue);

      await o.provider.setFromDate(DateTime(2026, 10, 14, 10), o.context);
      await o.provider.setToDate(DateTime(2026, 10, 15, 10), o.context);

      expect(o.provider.canSubmitOrder, isFalse);
    });
  });

  for (final withLines in [true, false]) {
    group('the quotation header of an order '
        '${withLines ? 'with' : 'without'} products', () {
      Future<_Opened> open(WidgetTester tester) =>
          _open(tester, lines: withLines ? [_serverLine(11)] : []);

      testWidgets('opens with the order\'s own expiry and payment terms', (
        tester,
      ) async {
        final o = await open(tester);

        expect(o.provider.expirationDate, DateTime(2026, 11, 1));
        expect(o.provider.selectedPaymentTerm?.id, 5);
        expect(o.provider.selectedPaymentTerm?.name, '30 Days');
        expect(o.provider.canSubmitOrder, isFalse);
        expect(o.provider.hasUnsavedChanges, isFalse);
      });

      testWidgets('changing the expiration date turns Update on, and back '
          'off', (tester) async {
        final o = await open(tester);

        o.provider.setExpirationDate(DateTime(2026, 12, 24));
        expect(o.provider.canSubmitOrder, isTrue);
        expect(o.provider.hasUnsavedChanges, isTrue);

        o.provider.setExpirationDate(DateTime(2026, 11, 1));
        expect(o.provider.canSubmitOrder, isFalse);
      });

      testWidgets('changing the quotation date turns Update on, and back '
          'off', (tester) async {
        final o = await open(tester);
        final original = o.provider.quotationDate;

        o.provider.setQuotationDate(DateTime(2026, 10, 20));
        expect(o.provider.canSubmitOrder, isTrue);

        o.provider.setQuotationDate(original);
        expect(o.provider.canSubmitOrder, isFalse);
      });

      testWidgets('choosing another payment term turns Update on, and the '
          'original one back off', (tester) async {
        final o = await open(tester);

        o.provider.setPaymentTerm(PaymentTerm(id: 9, name: 'Immediate'));
        expect(o.provider.canSubmitOrder, isTrue);

        o.provider.setPaymentTerm(PaymentTerm(id: 5, name: '30 Days'));
        expect(o.provider.canSubmitOrder, isFalse);
      });

      testWidgets('clearing the payment term turns Update on', (tester) async {
        final o = await open(tester);

        o.provider.clearPaymentTerm();

        expect(o.provider.canSubmitOrder, isTrue);
      });

      testWidgets('a time of day on the quotation date is not a change', (
        tester,
      ) async {
        final o = await open(tester);
        final original = o.provider.quotationDate;

        o.provider.setQuotationDate(
          DateTime(original.year, original.month, original.day, 23, 59),
        );

        expect(o.provider.canSubmitOrder, isFalse);
      });
    });
  }

  group('what Update writes to the order', () {
    Map<dynamic, dynamic> header(FakeOdoo server) => server
        .callsTo('sale.order.write')
        .map((c) => c.args[1] as Map)
        .firstWhere((values) => values.containsKey('partner_id'));

    Future<Map<dynamic, dynamic>> update(WidgetTester tester, _Opened o) async {
      await tester.runAsync(() => o.provider.updateRentalOrder(o.context));
      return header(o.server);
    }

    testWidgets('the expiry alone, when only the expiry changed', (
      tester,
    ) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      o.provider.setExpirationDate(DateTime(2026, 12, 24));

      final values = await update(tester, o);

      expect(values['validity_date'], '2026-12-24');
      expect(values.containsKey('date_order'), isFalse);
      expect(values.containsKey('payment_term_id'), isFalse);
    });

    testWidgets('the quotation date, keeping the order\'s own time of day', (
      tester,
    ) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      final loaded = o.provider.quotationDate;
      o.provider.setQuotationDate(DateTime(2026, 10, 20));

      final values = await update(tester, o);

      final expected = DateFormat('yyyy-MM-dd HH:mm:ss').format(
        DateTime(
          2026,
          10,
          20,
          loaded.hour,
          loaded.minute,
          loaded.second,
        ).toUtc(),
      );
      expect(values['date_order'], expected);
      expect(values.containsKey('validity_date'), isFalse);
      expect(values.containsKey('payment_term_id'), isFalse);
    });

    testWidgets('a new payment term, by id', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      o.provider.setPaymentTerm(PaymentTerm(id: 9, name: 'Immediate'));

      final values = await update(tester, o);

      expect(values['payment_term_id'], 9);
      expect(values.containsKey('validity_date'), isFalse);
      expect(values.containsKey('date_order'), isFalse);
    });

    testWidgets('an emptied payment term, as false', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      o.provider.clearPaymentTerm();

      final values = await update(tester, o);

      expect(values['payment_term_id'], false);
    });

    testWidgets('none of the three when only the rental period changed', (
      tester,
    ) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      await o.provider.setFromDate(DateTime(2026, 10, 16, 9), o.context);

      final values = await update(tester, o);

      expect(values.containsKey('rental_start_date'), isTrue);
      expect(values.containsKey('validity_date'), isFalse);
      expect(values.containsKey('date_order'), isFalse);
      expect(values.containsKey('payment_term_id'), isFalse);
    });

    testWidgets('all three together when all three changed', (tester) async {
      final o = await _open(tester, lines: []);
      o.provider.setExpirationDate(DateTime(2026, 12, 24));
      o.provider.setQuotationDate(DateTime(2026, 10, 20));
      o.provider.setPaymentTerm(PaymentTerm(id: 9, name: 'Immediate'));

      final values = await update(tester, o);

      expect(values['validity_date'], '2026-12-24');
      expect(values['date_order'], isNotNull);
      expect(values['payment_term_id'], 9);
    });

    testWidgets('a saved order becomes the new starting point', (tester) async {
      final o = await _open(tester, lines: [_serverLine(11)]);
      o.provider.setExpirationDate(DateTime(2026, 12, 24));
      expect(o.provider.canSubmitOrder, isTrue);

      await update(tester, o);

      expect(o.provider.canSubmitOrder, isFalse);
    });
  });

  group('a new order', () {
    test('still needs a customer and a product, and no change', () {
      final provider = CreateRentalProvider();
      expect(provider.canSubmitOrder, isFalse);

      provider.setCustomer(Customer(id: 4, name: 'Grace', phone: null));
      expect(provider.canSubmitOrder, isFalse);

      provider.selectedProducts = [_extraLine()];
      expect(provider.canSubmitOrder, isTrue);
    });
  });
}

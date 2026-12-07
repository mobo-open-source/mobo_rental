import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/rental_orders/service/rental_order_onchange_service.dart';

import '../../helpers/fake_odoo.dart';

/// What `sale.order.onchange` answers for one priced line.
Map<String, dynamic> onchangeAnswer({
  required String textField,
  required String taxField,
  required String text,
  List<dynamic> taxes = const [
    [4, 1, {'id': 1}],
  ],
}) {
  return {
    'value': {
      'amount_untaxed': 100.0,
      'amount_tax': 15.0,
      'amount_total': 115.0,
      'order_line': [
        [
          0,
          0,
          {
            'product_id': 62,
            textField: text,
            'product_uom_qty': 2.0,
            'price_unit': 50.0,
            'price_subtotal': 100.0,
            'price_tax': 15.0,
            'price_total': 115.0,
            taxField: taxes,
          },
        ],
      ],
    },
  };
}

Future<FakeOdoo> serverWith(
  String version, {
  required Set<String> fields,
  required Map<String, dynamic> answer,
}) async {
  final server = FakeOdoo(serverVersion: version);
  server.on('product.template.fields_get', fieldsGetAnswering(fields));
  server.on('res.partner.fields_get', fieldsGetAnswering(fields));
  server.on('sale.order.line.fields_get', fieldsGetAnswering(fields));
  server.on('sale.order.onchange', (_) => answer);
  await server.install();
  return server;
}

Future<RentalPricedOrder?> price({int? partnerId = 5}) {
  return const RentalOrderOnchangeService().price(
    partnerId: partnerId,
    fromDate: DateTime.utc(2026, 10, 20, 9),
    toDate: DateTime.utc(2026, 10, 22, 18),
    lines: [RentalDraftLine(productId: 62, quantity: 2)],
  );
}

void main() {
  group('on Odoo 20', () {
    late FakeOdoo server;

    setUp(() async {
      server = await serverWith(
        '19.5a1+e',
        fields: {'rent_periodicity', 'label'},
        answer: onchangeAnswer(
          textField: 'label',
          taxField: 'tax_ids',
          text: '[RENT-HOUR] Projector\n57 Hours',
        ),
      );
    });

    test('asks for `label`, not `name`, and sends no is_rental_order', () async {
      await price();

      final call = server.callsTo('sale.order.onchange').single;
      final values = call.args[1] as Map;
      // Computed from the dates there; a value sent for it is ignored.
      expect(values, isNot(contains('is_rental_order')));
      expect(values['rental_start_date'], '2026-10-20 09:00:00');
      expect(values['rental_return_date'], '2026-10-22 18:00:00');

      final spec = (call.args[3] as Map)['order_line']['fields'] as Map;
      expect(spec, contains('label'));
      expect(spec, isNot(contains('name')));
      expect(spec, contains('tax_ids'));
    });

    test('reads the line text from `label`, which carries the product name',
        () async {
      final priced = await price();
      expect(priced!.lines.single.name, '[RENT-HOUR] Projector\n57 Hours');
    });

    test('reads taxes returned as link commands', () async {
      final priced = await price();
      expect(priced!.lines.single.taxIds, [1]);
    });

    test('carries the totals', () async {
      final priced = await price();
      expect(priced!.amountUntaxed, 100.0);
      expect(priced.amountTax, 15.0);
      expect(priced.amountTotal, 115.0);
      expect(priced.lines.single.priceUnit, 50.0);
    });
  });

  group('on Odoo 19', () {
    late FakeOdoo server;

    setUp(() async {
      server = await serverWith(
        '19.0+e',
        fields: {'rent_ok'},
        answer: onchangeAnswer(
          textField: 'name',
          taxField: 'tax_ids',
          text: '[RENT-HOUR] Projector\n10/14/2026 10:00 AM to 10/15/2026 10:00 AM',
        ),
      );
    });

    test('still asks for `name` and still sends is_rental_order', () async {
      await price();
      final call = server.callsTo('sale.order.onchange').single;
      expect((call.args[1] as Map)['is_rental_order'], isTrue);
      final spec = (call.args[3] as Map)['order_line']['fields'] as Map;
      expect(spec, contains('name'));
      expect(spec, isNot(contains('label')));
    });

    test('reads the same link-command taxes', () async {
      final priced = await price();
      expect(priced!.lines.single.taxIds, [1]);
      expect(priced.lines.single.name, contains('Projector'));
    });
  });

  group('on Odoo 18', () {
    test('uses tax_id for the line taxes', () async {
      final server = await serverWith(
        '18.0',
        fields: {'rent_ok'},
        answer: onchangeAnswer(
          textField: 'name',
          taxField: 'tax_id',
          text: 'Projector',
        ),
      );
      final priced = await const RentalOrderOnchangeService().price(
        partnerId: 5,
        fromDate: DateTime.utc(2026, 10, 20),
        toDate: DateTime.utc(2026, 10, 21),
        lines: [
          const RentalDraftLine(productId: 62, quantity: 1, taxIds: [3]),
        ],
      );

      final call = server.callsTo('sale.order.onchange').single;
      final line = ((call.args[1] as Map)['order_line'] as List).single as List;
      expect((line[2] as Map).containsKey('tax_id'), isTrue);
      expect(priced!.lines.single.taxIds, [1]);
    });
  });

  group('many2many values as an onchange can return them', () {
    Future<List<int>> taxesFrom(List<dynamic> raw) async {
      await serverWith(
        '19.5a1+e',
        fields: {'rent_periodicity', 'label'},
        answer: onchangeAnswer(
          textField: 'label',
          taxField: 'tax_ids',
          text: 'x',
          taxes: raw,
        ),
      );
      return (await price())!.lines.single.taxIds;
    }

    test('links, a set, plain ids and records', () async {
      expect(await taxesFrom([[4, 1, {'id': 1}], [4, 17, {'id': 17}]]), [1, 17]);
      expect(await taxesFrom([[6, 0, [3, 4]]]), [3, 4]);
      expect(await taxesFrom([5, 6]), [5, 6]);
      expect(await taxesFrom([{'id': 9}]), [9]);
    });

    test('a set replaces what came before it; unlink and clear remove', () async {
      expect(await taxesFrom([[4, 1, {}], [6, 0, [2]]]), [2]);
      expect(await taxesFrom([[4, 1, {}], [4, 2, {}], [3, 1, 0]]), [2]);
      expect(await taxesFrom([[4, 1, {}], [5, 0, 0]]), isEmpty);
    });

    test('an empty or odd value is no taxes, not an error', () async {
      expect(await taxesFrom(const []), isEmpty);
      expect(await taxesFrom([[99, 0, 0]]), isEmpty);
    });
  });

  test('no partner is allowed: the product\'s own price is used', () async {
    final server = await serverWith(
      '19.5a1+e',
      fields: {'rent_periodicity', 'label'},
      answer: onchangeAnswer(
        textField: 'label',
        taxField: 'tax_ids',
        text: 'x',
      ),
    );
    final priced = await price(partnerId: null);
    expect(priced, isNotNull);
    final values = server.callsTo('sale.order.onchange').single.args[1] as Map;
    expect(values, isNot(contains('partner_id')));
  });

  test('an answer the server never gave is reported as null, not as a price',
      () async {
    final server = FakeOdoo(serverVersion: '19.5a1+e');
    server.on('sale.order.onchange', (_) => throw Exception('server error'));
    await server.install();
    expect(await price(), isNull);
  });
}

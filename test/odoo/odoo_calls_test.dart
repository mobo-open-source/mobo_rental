import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_calls.dart';

import '../helpers/fake_odoo.dart';

/// What an Odoo server answers for a method it does not have.
Exception missingMethod(String model, String method) =>
    Exception("The method '$model.$method' does not exist");

void main() {
  group('OdooCalls.readGroups', () {
    test('on 19 and later it calls formatted_read_group', () async {
      final server = FakeOdoo(serverVersion: '19.5a1+e');
      server.on('res.partner.formatted_read_group', (call) {
        return [
          {
            'country_id': [233, 'United States'],
            '__count': 3,
            '__extra_domain': [
              ['country_id', '=', 233],
            ],
          },
          {
            'country_id': false,
            '__count': 4,
            '__extra_domain': [
              ['country_id', '=', false],
            ],
          },
        ];
      });
      await server.install();

      final base = [
        ['customer_rank', '>', 0],
      ];
      final groups = await OdooCalls.readGroups(
        model: 'res.partner',
        domain: base,
        groupBy: 'country_id',
      );

      expect(groups, hasLength(2));
      expect(groups.first.value, [233, 'United States']);
      expect(groups.first.count, 3);
      // The caller's domain is carried into each group's own.
      expect(groups.first.domain, [
        ['customer_rank', '>', 0],
        ['country_id', '=', 233],
      ]);
      expect(groups.last.value, false);
      expect(groups.last.count, 4);

      final call = server.callsTo('res.partner.formatted_read_group').single;
      expect(call.args, [base]);
      expect(call.kwargs['groupby'], ['country_id']);
      expect(call.kwargs['aggregates'], ['__count']);
      // Never sent to a server that would reject it.
      expect(call.kwargs, isNot(contains('fields')));
      expect(server.callsTo('res.partner.read_group'), isEmpty);
    });

    test('on 18 and earlier it calls read_group the old way', () async {
      final server = FakeOdoo(serverVersion: '17.0');
      server.on('sale.order.read_group', (call) {
        return [
          {
            'rental_status': 'pickup',
            'rental_status_count': 2,
            '__domain': [
              ['rental_status', '=', 'pickup'],
            ],
          },
        ];
      });
      await server.install();

      final groups = await OdooCalls.readGroups(
        model: 'sale.order',
        domain: const [],
        groupBy: 'rental_status',
      );

      expect(groups.single.value, 'pickup');
      expect(groups.single.count, 2);
      expect(groups.single.domain, [
        ['rental_status', '=', 'pickup'],
      ]);

      final call = server.callsTo('sale.order.read_group').single;
      expect(call.kwargs['fields'], ['rental_status']);
      expect(call.kwargs['groupby'], ['rental_status']);
      expect(server.callsTo('sale.order.formatted_read_group'), isEmpty);
    });

    test('"top N" is ordered and limited in each dialect', () async {
      final modern = FakeOdoo(serverVersion: '20.0');
      modern.on('sale.order.line.formatted_read_group', (_) => []);
      await modern.install();
      await OdooCalls.readGroups(
        model: 'sale.order.line',
        domain: const [],
        groupBy: 'order_partner_id',
        largestFirst: true,
        limit: 5,
      );
      final m = modern.callsTo('sale.order.line.formatted_read_group').single;
      expect(m.kwargs['order'], '__count desc');
      expect(m.kwargs['limit'], 5);

      final legacy = FakeOdoo(serverVersion: '16.0');
      legacy.on('sale.order.line.read_group', (_) => []);
      await legacy.install();
      await OdooCalls.readGroups(
        model: 'sale.order.line',
        domain: const [],
        groupBy: 'order_partner_id',
        largestFirst: true,
        limit: 5,
      );
      final l = legacy.callsTo('sale.order.line.read_group').single;
      expect(l.kwargs['orderby'], 'order_partner_id_count desc');
      expect(l.kwargs['limit'], 5);
    });

    test('a legacy row without __domain still gets a working group domain',
        () async {
      final server = FakeOdoo(serverVersion: '18.0');
      server.on('res.partner.read_group', (_) {
        return [
          {
            'parent_id': [9, 'Acme'],
            'parent_id_count': 1,
          },
          {
            'parent_id': false,
            'parent_id_count': 2,
          },
        ];
      });
      await server.install();

      final groups = await OdooCalls.readGroups(
        model: 'res.partner',
        domain: const [],
        groupBy: 'parent_id',
      );
      // A many2one compares the id, not the `[id, name]` pair.
      expect(groups.first.domain, [
        ['parent_id', '=', 9],
      ]);
      expect(groups.last.domain, [
        ['parent_id', '=', false],
      ]);
    });

    test('a 19+ session on a server without formatted_read_group falls back',
        () async {
      final server = FakeOdoo(serverVersion: '19.0+e');
      server.on(
        'res.partner.formatted_read_group',
        (_) => throw missingMethod('res.partner', 'formatted_read_group'),
      );
      server.on('res.partner.read_group', (_) => []);
      await server.install();

      await OdooCalls.readGroups(
        model: 'res.partner',
        domain: const [],
        groupBy: 'user_id',
      );
      expect(server.callsTo('res.partner.read_group'), hasLength(1));
    });

    test('an older stored version on an Odoo 20 server falls forward', () async {
      // A session opened before the server was upgraded still says 17.0; the
      // old call is now refused as an unexpected keyword.
      final server = FakeOdoo(serverVersion: '17.0');
      server.on(
        'res.partner.read_group',
        (_) => throw Exception(
          'BaseModel.read_group() got an unexpected keyword argument "fields"',
        ),
      );
      server.on('res.partner.formatted_read_group', (_) => []);
      await server.install();

      final groups = await OdooCalls.readGroups(
        model: 'res.partner',
        domain: const [],
        groupBy: 'user_id',
      );
      expect(groups, isEmpty);
      expect(server.callsTo('res.partner.formatted_read_group'), hasLength(1));
    });

    test('an unrelated failure is not swallowed by the fallback', () async {
      final server = FakeOdoo(serverVersion: '20.0');
      server.on(
        'res.partner.formatted_read_group',
        (_) => throw Exception('AccessError: not allowed'),
      );
      server.on('res.partner.read_group', (_) => []);
      await server.install();

      await expectLater(
        OdooCalls.readGroups(
          model: 'res.partner',
          domain: const [],
          groupBy: 'user_id',
        ),
        throwsA(predicate((e) => e.toString().contains('AccessError'))),
      );
      // …and it did not quietly retry with another method either.
      expect(server.callsTo('res.partner.read_group'), isEmpty);
    });
  });

  group('OdooCalls.canAccess', () {
    test('on 18 and later it asks has_access of no records', () async {
      final server = FakeOdoo(serverVersion: '19.5a1+e');
      server.on('product.product.has_access', (_) => true);
      await server.install();

      expect(await OdooCalls.canAccess('product.product', 'create'), isTrue);
      final call = server.callsTo('product.product.has_access').single;
      // A record method, asked of an empty recordset.
      expect(call.args, [<int>[], 'create']);
      expect(server.callsTo('product.product.check_access_rights'), isEmpty);
    });

    test('before 18 it asks check_access_rights, which cannot raise', () async {
      final server = FakeOdoo(serverVersion: '17.0');
      server.on('product.product.check_access_rights', (_) => false);
      await server.install();

      expect(await OdooCalls.canAccess('product.product', 'create'), isFalse);
      final call = server.callsTo('product.product.check_access_rights').single;
      expect(call.args, ['create']);
      expect(call.kwargs['raise_exception'], false);
    });

    test('Odoo 20 removed check_access_rights; has_access still answers',
        () async {
      final server = FakeOdoo(serverVersion: '19.5a1+e');
      server.on(
        'product.product.check_access_rights',
        (_) => throw missingMethod('product.product', 'check_access_rights'),
      );
      server.on('product.product.has_access', (_) => false);
      await server.install();

      expect(await OdooCalls.canAccess('product.product', 'write'), isFalse);
      expect(server.callsTo('product.product.check_access_rights'), isEmpty);
    });

    test('a stale 17 session on a server that dropped the old method', () async {
      final server = FakeOdoo(serverVersion: '17.0');
      server.on(
        'product.product.check_access_rights',
        (_) => throw missingMethod('product.product', 'check_access_rights'),
      );
      server.on('product.product.has_access', (_) => true);
      await server.install();

      expect(await OdooCalls.canAccess('product.product', 'create'), isTrue);
    });

    test('a server error other than "no such method" is not hidden', () async {
      final server = FakeOdoo(serverVersion: '19.0+e');
      server.on(
        'product.product.has_access',
        (_) => throw Exception('connection reset'),
      );
      server.on('product.product.check_access_rights', (_) => true);
      await server.install();

      await expectLater(
        OdooCalls.canAccess('product.product', 'create'),
        throwsA(anything),
      );
      expect(server.callsTo('product.product.check_access_rights'), isEmpty);
    });
  });
}

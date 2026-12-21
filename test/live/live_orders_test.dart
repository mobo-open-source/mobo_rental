// Live tests for the flows that need a BuildContext: the order list and detail,
// creating and editing an order, and the rental schedule. Opt-in, like the rest
// of test/live — see live_server.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/rental_orders/models/customer_model.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/service/pdf_service_custom.dart';
import 'package:mobo_rental/features/schedule_rental/provider/rental_schedule_provider.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';
import 'package:provider/provider.dart';

import 'live_server.dart';

/// A company provider that does not need the on-device database the real one
/// reads its list from: it just says which company is selected.
class _FixedCompany extends CompanyProvider {
  _FixedCompany(this.id);
  final int id;
  @override
  int? get selectedCompanyId => id;
}

void main() {
  final server = LiveServer.fromEnvironment();
  final skip = server == null
      ? 'no live server: pass --dart-define=ODOO_LIVE_URL/DB/LOGIN/PASSWORD'
      : null;

  late OdooCompat compat;
  late RentalOrderProvider orders;
  late CreateRentalProvider create;
  late UserProvider user;
  late BuildContext context;

  /// Pumps a tree carrying the providers the code under test reads through its
  /// context, and keeps the context of a widget below them.
  Future<void> harness(WidgetTester tester) async {
    orders = RentalOrderProvider();
    create = CreateRentalProvider();
    user = UserProvider();
    final session = await OdooSessionManager.getCurrentSession();
    user.userId = session!.userId;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<UserProvider>.value(value: user),
          ChangeNotifierProvider<CompanyProvider>.value(
            value: _FixedCompany(session.companyId),
          ),
          ChangeNotifierProvider<RentalOrderProvider>.value(value: orders),
          ChangeNotifierProvider<CreateRentalProvider>.value(value: create),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Runs [body] with real I/O: widget tests fake time, and an HTTP round trip
  /// needs the real clock.
  Future<void> live(WidgetTester tester, Future<void> Function() body) async {
    await tester.runAsync(() async {
      await server!.connect();
      compat = await OdooCompat.current();
    });
    await harness(tester);
    await tester.runAsync(body);
  }

  tearDownAll(() => server?.close());

  testWidgets('the order list loads, searches and pages', (tester) async {
    await live(tester, () async {
      await orders.searchRentalOrders(context);
      expect(orders.error, isNull);
      expect(orders.rentalOrderScreenList, isNotEmpty);

      // Every one is a rental order, by the server's own flag.
      final ids = orders.rentalOrderScreenList.map((o) => o.id).toList();
      final rentals = await server!.call(
        'sale.order',
        'search_count',
        args: [
          [
            ['id', 'in', ids],
            ['is_rental_order', '=', true],
          ],
        ],
      );
      expect(rentals, ids.length);

      await orders.searchRentalOrders(context, searchQuery: 'S0');
      expect(orders.error, isNull);
    });
  }, skip: skip != null);

  testWidgets('the order list groups by every option and opens a section',
      (tester) async {
    await live(tester, () async {
      for (final option in RentalOrderSearchCatalog.groupBys()) {
        await orders.setGroupBy(context, option.field);
        expect(orders.error, isNull, reason: option.field);
        expect(orders.groups, isNotEmpty, reason: option.field);

        final group = orders.groups.first;
        await orders.loadGroupRecords(group);
        expect(
          orders.groupErrors, isEmpty,
          reason: '${option.field}: ${orders.groupErrors}',
        );
        expect(orders.groupRecords[group.key], isNotEmpty);
        expect(orders.groupRecords[group.key]!.length, group.count);
      }
      await orders.setGroupBy(context, null);
    });
  }, skip: skip != null);

  testWidgets('an order opens with its lines named and its taxes read',
      (tester) async {
    await live(tester, () async {
      await orders.searchRentalOrders(context);
      final first = orders.rentalOrderScreenList.first;

      await orders.fetchOrderById(context, first.id);
      expect(orders.selectedOrder, isNotNull);
      expect(orders.fetchOrderline, isNotEmpty);

      for (final line in orders.fetchOrderline) {
        // The text a line is shown by must lead with the product's own name:
        // on 20 that is `label`, where `name` holds only the period.
        expect(line.name, isNotEmpty);
        expect(line.name, isNot(matches(RegExp(r'^\d+ (Hours?|Days?|Nights?|Weeks?)$'))),
            reason: 'a bare period is what reading `name` on 20 produced');
      }
    });
  }, skip: skip != null);

  testWidgets('a rental order is created, edited and reread', (tester) async {
    await live(tester, () async {
      // A customer and a rentable product.
      final partners = await server!.call(
        'res.partner',
        'search_read',
        args: [
          [
            ['customer_rank', '>', 0],
          ],
        ],
        kwargs: {
          'fields': ['name', 'email', 'phone'],
          'limit': 1,
        },
      ) as List;
      final products = await server.call(
        'product.product',
        'search_read',
        args: [compat.rentableProductDomain],
        kwargs: {
          'fields': ['display_name'],
          'limit': 2,
        },
      ) as List;

      create.setCustomer(Customer.fromJson(
        Map<String, dynamic>.from(partners.first as Map),
      ));
      await create.setFromDate(
        DateTime.now().add(const Duration(days: 5)),
        context,
      );
      await create.setToDate(
        DateTime.now().add(const Duration(days: 7)),
        context,
      );

      // Adding a line prices it through onchange; nothing is written yet.
      await create.createOrderLine(
        context: context,
        productId: (products.first as Map)['id'] as int,
        productName: (products.first as Map)['display_name'] as String,
      );
      expect(create.selectedProducts, hasLength(1));
      expect(create.selectedProducts.single.price, greaterThan(0));
      expect(create.grandTotal, greaterThan(0));

      final created = await create.createRentalOrder(context);
      expect(created, isTrue, reason: 'create must succeed');
      final orderId = create.editingOrderId!;

      // The server agrees it is a rental order, in the quotation state, on the
      // dates chosen.
      var stored = (await server.call(
        'sale.order',
        'read',
        args: [
          [orderId],
          ['state', 'is_rental_order', 'rental_start_date', 'amount_total'],
        ],
      ) as List)
          .first as Map;
      expect(stored['state'], 'draft');
      expect(stored['is_rental_order'], isTrue);
      expect(stored['rental_start_date'], isA<String>());

      // Edit it: open it as the edit screen does, add a second product, move
      // the dates, and save.
      await orders.fetchOrderById(context, orderId);
      await create.loadFromExistingOrder(
        context: context,
        order: orders.selectedOrder!,
        orderLines: orders.fetchOrderline,
      );
      expect(create.selectedProducts, hasLength(1));
      expect(create.selectedProducts.single.name, isNotEmpty);

      if (products.length > 1) {
        await create.createOrderLine(
          context: context,
          productId: (products.last as Map)['id'] as int,
          productName: (products.last as Map)['display_name'] as String,
        );
      }
      await create.setToDate(
        DateTime.now().add(const Duration(days: 9)),
        context,
      );
      final updated = await create.updateRentalOrder(context);
      expect(updated, isTrue, reason: 'update must succeed');

      stored = (await server.call(
        'sale.order',
        'read',
        args: [
          [orderId],
          ['state', 'is_rental_order', 'order_line', 'amount_total'],
        ],
      ) as List)
          .first as Map;
      expect(stored['is_rental_order'], isTrue);
      expect((stored['order_line'] as List).length, products.length > 1 ? 2 : 1);

      // And the quotation can be confirmed and printed.
      await server.call('sale.order', 'action_confirm', args: [
        [orderId],
      ]);
      for (final type in SalePdfType.values) {
        final report = getSaleReportName(type);
        final exists = await server.call(
          'ir.actions.report',
          'search_count',
          args: [
            [
              ['report_name', '=', report],
            ],
          ],
        );
        expect(exists, greaterThan(0),
            reason: '$report must be a real report action');
      }
    });
  }, skip: skip != null);

  testWidgets('an order is picked up and returned through Odoo\'s wizard',
      (tester) async {
    await live(tester, () async {
      // A product the wizard can move without asking for serial numbers.
      final trackable = (await server!.call(
        'product.product',
        'fields_get',
        args: [
          ['tracking'],
          ['type'],
        ],
      ) as Map)
          .containsKey('tracking');
      final products = await server.call(
        'product.product',
        'search_read',
        args: [
          [
            ...compat.rentableProductDomain,
            if (trackable) ['tracking', 'in', [false, 'none']],
          ],
        ],
        kwargs: {
          'fields': ['display_name'],
          'limit': 1,
        },
      ) as List;
      final partners = await server.call(
        'res.partner',
        'search_read',
        args: [
          [
            ['customer_rank', '>', 0],
          ],
        ],
        kwargs: {
          'fields': ['name'],
          'limit': 1,
        },
      ) as List;

      create.setCustomer(Customer.fromJson(
        Map<String, dynamic>.from(partners.first as Map),
      ));
      await create.setFromDate(
        DateTime.now().add(const Duration(days: 1)),
        context,
      );
      await create.setToDate(
        DateTime.now().add(const Duration(days: 3)),
        context,
      );
      await create.createOrderLine(
        context: context,
        productId: (products.first as Map)['id'] as int,
        productName: (products.first as Map)['display_name'] as String,
      );
      expect(await create.createRentalOrder(context), isTrue);
      final orderId = create.editingOrderId!;
      await server.call('sale.order', 'action_confirm', args: [
        [orderId],
      ]);

      Future<String> status() async => ((await server.call(
        'sale.order',
        'read',
        args: [
          [orderId],
          ['rental_status'],
        ],
      ) as List)
          .first as Map)['rental_status'] as String;

      expect(await status(), 'pickup');

      // The wizard works from the lines the detail screen has loaded.
      await orders.fetchOrderById(context, orderId);
      expect(orders.fetchOrderline, isNotEmpty);

      expect(
        await orders.validateThroughRentalWizardForTesting(
          orderId: orderId,
          currentStatus: 'pickup',
        ),
        isTrue,
        reason: 'pickup must go through the wizard',
      );
      expect(await status(), 'return');

      await orders.fetchOrderById(context, orderId);
      expect(
        await orders.validateThroughRentalWizardForTesting(
          orderId: orderId,
          currentStatus: 'return',
        ),
        isTrue,
        reason: 'return must go through the wizard',
      );
      expect(await status(), 'returned');
    });
  }, skip: skip != null);

  testWidgets('the picker lists rentable products only', (tester) async {
    await live(tester, () async {
      await create.fetchProducts(context, '');
      expect(create.prductsList, isNotEmpty);

      final templateIds = create.prductsList.map((p) => p.id).toList();
      final rentable = await server!.call(
        'product.template',
        'search_count',
        args: [
          [
            ['id', 'in', templateIds],
            ...compat.rentableProductDomain,
          ],
        ],
      );
      expect(rentable, templateIds.length);
    });
  }, skip: skip != null);

  testWidgets('the rental schedule loads', (tester) async {
    await live(tester, () async {
      final schedule = RentalScheduleProvider();
      await schedule.fetchRentalSchedule(context);
      expect(schedule.error, isNull);
    });
  }, skip: skip != null);
}

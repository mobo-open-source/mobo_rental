// Live tests: the app's own code against a real Odoo server.
//
// Opt-in — see test/live/live_server.dart. Run once per server version:
//
//     flutter test test/live/live_core_test.dart \
//       --dart-define=ODOO_LIVE_URL=http://127.0.0.1:8099 \
//       --dart-define=ODOO_LIVE_DB=<db> --dart-define=ODOO_LIVE_LOGIN=<login> \
//       --dart-define=ODOO_LIVE_PASSWORD=<password>
//
// Every assertion is written to hold on any supported release, branching on
// what the *server* reports (never on a number written into the test), so the
// same file verifies 19 and 20.
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_calls.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/rental_orders/service/rental_order_onchange_service.dart';
import 'package:mobo_rental/shared/search/customer_search_catalog.dart';
import 'package:mobo_rental/shared/search/mobo_search_catalog.dart';
import 'package:mobo_rental/shared/search/product_search_catalog.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';

import 'live_server.dart';

void main() {
  // ReviewService and a few providers touch the widgets binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  final server = LiveServer.fromEnvironment();
  final skip = server == null
      ? 'no live server: pass --dart-define=ODOO_LIVE_URL/DB/LOGIN/PASSWORD'
      : null;

  late OdooCompat compat;

  setUpAll(() async {
    if (server == null) return;
    await server.connect();
    compat = await OdooCompat.current();
  });

  tearDownAll(() => server?.close());

  /// The domain a set of filters produces, the way the providers build it.
  List<dynamic> domainFor(
    List<MoboSearchFilter> available,
    Set<String> selected,
    List<List<dynamic>> base,
  ) {
    return MoboDomainBuilder.build(
      available: available,
      selectedIds: selected,
      ctx: MoboFilterContext(
        uid: OdooSessionManager.currentUid,
        now: DateTime.now(),
      ),
      extra: base,
    );
  }

  group('OdooCompat against the live server', () {
    test('agrees with what the server actually defines', () async {
      final fields = await server!.call(
        'product.template',
        'fields_get',
        args: [
          ['rent_periodicity', 'rent_ok'],
          ['type'],
        ],
      ) as Map;
      expect(
        compat.usesRentPeriodicity,
        fields.containsKey('rent_periodicity'),
        reason: 'server version ${server.session.serverVersion}',
      );
      expect(fields.containsKey('rent_ok'), !compat.usesRentPeriodicity);

      final partner = await server.call(
        'res.partner',
        'fields_get',
        args: [
          ['company_name', 'company_type'],
          ['type'],
        ],
      ) as Map;
      expect(compat.partnerHasCompanyFields, partner.containsKey('company_name'));

      final line = await server.call(
        'sale.order.line',
        'fields_get',
        args: [
          ['label'],
          ['type'],
        ],
      ) as Map;
      expect(compat.saleLineHasLabel, line.containsKey('label'));
    });

    test('names a tax field the order line really has', () async {
      final fields = await server!.call(
        'sale.order.line',
        'fields_get',
        args: [
          [compat.saleLineTaxField, compat.saleLineTextField],
          ['type'],
        ],
      ) as Map;
      expect(fields.keys, containsAll([compat.saleLineTaxField, compat.saleLineTextField]));
    });
  }, skip: skip);

  group('search catalogs produce domains the server accepts', () {
    test('every product filter, alone and with the rental base domain', () async {
      final filters = ProductSearchCatalog.filters(compat);
      final base = ProductSearchCatalog.baseDomain(compat);
      for (final filter in filters) {
        final domain = domainFor(filters, {filter.id}, base);
        final count = await server!.call(
          'product.product',
          'search_count',
          args: [domain],
        );
        expect(count, isA<int>(), reason: 'product filter ${filter.id}');
      }
      // The search box.
      await server!.call(
        'product.product',
        'search_count',
        args: [
          [...base, ...ProductSearchCatalog.searchDomain('a')],
        ],
      );
    });

    test('every customer filter, and the search box', () async {
      final filters = CustomerSearchCatalog.filters(compat);
      for (final filter in filters) {
        final domain = domainFor(filters, {filter.id}, [
          ...CustomerSearchCatalog.baseDomain,
        ]);
        final count = await server!.call(
          'res.partner',
          'search_count',
          args: [domain],
        );
        expect(count, isA<int>(), reason: 'customer filter ${filter.id}');
      }
      // This is the search that failed outright on 20 before: it named
      // `company_registry`, which no longer exists there.
      final found = await server!.call(
        'res.partner',
        'search_count',
        args: [
          [
            ...CustomerSearchCatalog.baseDomain,
            ...CustomerSearchCatalog.searchDomain(compat, 'a'),
          ],
        ],
      );
      expect(found, isA<int>());
    });

    test('every rental order filter', () async {
      final filters = RentalOrderSearchCatalog.filters(compat);
      for (final filter in filters) {
        final domain = domainFor(filters, {filter.id}, [
          ...RentalOrderSearchCatalog.baseDomain,
        ]);
        final count = await server!.call(
          'sale.order',
          'search_count',
          args: [domain],
        );
        expect(count, isA<int>(), reason: 'order filter ${filter.id}');
      }
    });
  }, skip: skip);

  group('OdooCalls.readGroups', () {
    test('groups every option the catalogs offer, and the counts add up', () async {
      final cases = <(String, List<dynamic>, List<MoboGroupByOption>)>[
        (
          'product.product',
          ProductSearchCatalog.baseDomain(compat),
          ProductSearchCatalog.groupBys(compat),
        ),
        (
          'res.partner',
          CustomerSearchCatalog.baseDomain,
          CustomerSearchCatalog.groupBys(),
        ),
        (
          'sale.order',
          RentalOrderSearchCatalog.baseDomain,
          RentalOrderSearchCatalog.groupBys(),
        ),
      ];

      for (final (model, domain, options) in cases) {
        final total = await server!.call(model, 'search_count', args: [domain]);
        for (final option in options) {
          final groups = await OdooCalls.readGroups(
            model: model,
            domain: domain,
            groupBy: option.field,
          );
          expect(
            groups.fold<int>(0, (sum, g) => sum + g.count),
            total,
            reason: '$model grouped by ${option.field}',
          );

          // Each group's domain must select exactly its own records — this is
          // what the grouped lists open a section with.
          for (final group in groups.take(3)) {
            final inGroup = await server.call(
              model,
              'search_count',
              args: [group.domain],
            );
            expect(
              inGroup,
              group.count,
              reason: '$model / ${option.field} / ${group.value}',
            );
          }
        }
      }
    });

    test('"top N" returns the largest groups first', () async {
      final top = await OdooCalls.readGroups(
        model: 'sale.order.line',
        domain: [
          ['is_rental', '=', true],
          ['order_partner_id', '!=', false],
        ],
        groupBy: 'order_partner_id',
        largestFirst: true,
        limit: 2,
      );
      expect(top.length, lessThanOrEqualTo(2));
      for (var i = 1; i < top.length; i++) {
        expect(top[i - 1].count, greaterThanOrEqualTo(top[i].count));
      }
    });
  }, skip: skip);

  group('OdooCalls.canAccess', () {
    test('answers for the signed-in user on the live release', () async {
      // The admin the live server signs in as can create products and cannot
      // do the impossible; a model it has no write access to is not asserted.
      expect(await OdooCalls.canAccess('product.product', 'create'), isTrue);
      expect(await OdooCalls.canAccess('product.product', 'read'), isTrue);
      expect(await OdooCalls.canAccess('sale.order', 'write'), isTrue);
    });
  }, skip: skip);

  group('onchange pricing', () {
    test('prices a draft order the way the create screen needs', () async {
      final templates = await server!.call(
        'product.product',
        'search_read',
        args: [ProductSearchCatalog.baseDomain(compat)],
        kwargs: {
          'fields': ['id', 'display_name', 'taxes_id'],
          'limit': 1,
        },
      ) as List;
      final partners = await server.call(
        'res.partner',
        'search_read',
        args: [CustomerSearchCatalog.baseDomain],
        kwargs: {
          'fields': ['id'],
          'limit': 1,
        },
      ) as List;
      expect(templates, isNotEmpty);
      expect(partners, isNotEmpty);
      final product = templates.first as Map;

      final from = DateTime.now().toUtc().add(const Duration(days: 2));
      final priced = await const RentalOrderOnchangeService().price(
        partnerId: (partners.first as Map)['id'] as int,
        fromDate: from,
        toDate: from.add(const Duration(days: 2)),
        lines: [
          RentalDraftLine(productId: product['id'] as int, quantity: 1),
        ],
      );

      expect(priced, isNotNull, reason: 'onchange must answer');
      expect(priced!.lines, hasLength(1));
      final line = priced.lines.single;
      expect(line.priceUnit, greaterThan(0));
      expect(priced.amountTotal, greaterThan(0));

      // On 20 `name` is only the period ("48 Hours"); the line is shown by its
      // `label`, which leads with the product's own name. Reading `name` there
      // was what lost the product name from every new line.
      final productName = (product['display_name'] as String)
          .replaceFirst(RegExp(r'^\[[^\]]*\]\s*'), '');
      expect(
        line.name,
        contains(productName),
        reason: 'the line text must carry the product name',
      );

      // The product's taxes come back as link commands; reading them as such is
      // what shows the right chips on a line nobody has touched yet.
      if ((product['taxes_id'] as List).isNotEmpty) {
        expect(line.taxIds, isNotEmpty);
      }
    });
  }, skip: skip);

  group('providers', () {
    test('ProductProvider loads the rentable products, groups and permissions',
        () async {
      final provider = ProductProvider();
      await provider.loadPermissions();
      expect(provider.canCreateProduct, isTrue);

      await provider.loadProducts();
      expect(provider.error, isNull);
      expect(provider.products, isNotEmpty);

      // Everything listed really is rentable, by the server's own definition.
      final ids = provider.products.map((p) => p['id']).toList();
      final rentable = await server!.call(
        'product.product',
        'search_count',
        args: [
          [
            ['id', 'in', ids],
            ...compat.rentableProductDomain,
          ],
        ],
      );
      expect(rentable, ids.length);

      await provider.setGroupBy('categ_id');
      expect(provider.error, isNull);
      expect(provider.groupSummary, isNotEmpty);
      expect(
        provider.groupSummary.values.fold<int>(0, (a, b) => a + b),
        provider.totalCount,
      );
      provider.dispose();
    });

    test('CustomerProvider lists, searches and groups customers', () async {
      final provider = CustomerProvider();
      await provider.loadCustomers();
      expect(provider.error, isNull, reason: 'the customer list must load');
      expect(provider.customers, isNotEmpty);

      // The employer comes from the field this release has: the free-text
      // `company_name` up to 19, the linked `parent_id` on 20.
      final row = provider.customers.first as Map;
      expect(row.containsKey('company_name'), compat.partnerHasCompanyFields);
      expect(row.containsKey('parent_id'), !compat.partnerHasCompanyFields);

      final first = row['name'] as String;
      await provider.loadCustomers(search: first.split(' ').first);
      expect(provider.error, isNull);
      expect(provider.customers, isNotEmpty);

      provider.setGroupBy('country_id');
      for (var i = 0; i < 50 && provider.isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(provider.error, isNull);
      provider.dispose();
    });

    test('CustomerProvider creates and updates a customer', () async {
      final provider = CustomerProvider();
      final name = 'Live Test ${DateTime.now().microsecondsSinceEpoch}';

      // What the customer form sends. `company_name` and `is_company` do not
      // exist (as writable fields) on 20; the provider must cope either way.
      final id = await provider.createCustomer({
        'name': name,
        'is_company': false,
        'customer_rank': 1,
        'type': 'contact',
        'email': 'live-test@example.com',
        if (compat.partnerHasCompanyFields) 'company_name': 'Live Test Inc',
      });
      expect(id, greaterThan(0));

      final ok = await provider.updateCustomer(id, {
        'name': '$name (edited)',
        'phone': '+1 555 0199',
      });
      expect(ok, isTrue);

      final read = await server!.call(
        'res.partner',
        'read',
        args: [
          [id],
          ['name', 'phone'],
        ],
      ) as List;
      expect((read.first as Map)['name'], '$name (edited)');
      provider.dispose();
    });

    test('DashboardProvider fills every panel without an error', () async {
      final provider = DashboardProvider();
      await provider.fetchTotalProducts();
      expect(provider.errorMessage, isEmpty);
      expect(provider.rentableProductsCount, greaterThan(0));

      await provider.fetchRentalOrders();
      expect(provider.errorMessage, isEmpty);
      expect(provider.rentalOrders, isNotEmpty);

      await provider.fetchTopRentalCustomers();
      await provider.fetchActiveCustomersCount();
      await provider.fetchCustomersWithOverduesCount();
      await provider.fetchTodaysPickup();
      await provider.fetchTodaysDropOff();
      await provider.fetchRecentlyCreatedRentalOrders(limit: 1);
      await provider.fetchRecentlyReturnedProducts(limit: 1);
      await provider.fetchRecentlyCancelledRentalOrders(limit: 1);
      expect(provider.errorMessage, isEmpty);
      provider.dispose();
    });
  }, skip: skip);
}

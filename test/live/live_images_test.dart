// Live tests for images and signatures — the binary fields.
//
// Odoo 20 reads a binary field as `{content, size}` instead of a base64 string
// (see OdooBinary). Every place the app draws a picture checked `is String`, so
// on 20 the profile photo, customer and product images and the order signature
// all read as "none". Each test here puts a real picture on a record, reads it
// back through the code that screen uses, and checks a decodable base64 string
// arrives. Opt-in, like the rest of test/live — see live_server.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/profile/providers/profile_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/shared/services/product_search_service.dart';
import 'package:provider/provider.dart';

import 'live_server.dart';

/// A 1×1 PNG.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

/// Whether [value] is base64 that decodes to a PNG, as a picture needs.
void expectPng(Object? value, {String? reason}) {
  expect(value, isA<String>(), reason: reason ?? 'must be a base64 string');
  final bytes = base64Decode(value as String);
  expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: reason);
}

class _FixedCompany extends CompanyProvider {
  _FixedCompany(this.id);
  final int id;
  @override
  int? get selectedCompanyId => id;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final server = LiveServer.fromEnvironment();
  final skip = server == null
      ? 'no live server: pass --dart-define=ODOO_LIVE_URL/DB/LOGIN/PASSWORD'
      : null;

  late OdooCompat compat;

  setUp(() async {
    if (server == null) return;
    await server.connect();
    compat = await OdooCompat.current();
  });

  tearDownAll(() => server?.close());

  test('the profile photo is saved and read back', () async {
    final profile = ProfileProvider();
    await profile.updateProfileImage(_png);
    await profile.fetchUserProfile();

    expect(profile.error, isNull);
    expectPng(profile.userAvatarBase64, reason: 'the profile photo');
    profile.dispose();
  }, skip: skip);

  test('a customer\'s picture reaches the customer list', () async {
    final name = 'Photo ${DateTime.now().microsecondsSinceEpoch}';
    await server!.call('res.partner', 'create', args: [
      {
        'name': name,
        'customer_rank': 1,
        'image_1920': _png,
      },
    ]);

    final provider = CustomerProvider();
    await provider.loadCustomers(search: name);
    expect(provider.error, isNull);
    expect(provider.customers, isNotEmpty);
    expectPng((provider.customers.first as Map)['image_128'],
        reason: 'the customer picture');
    provider.dispose();
  }, skip: skip);

  test('a product\'s picture reaches the product list and the search', () async {
    final name = 'Photo Product ${DateTime.now().microsecondsSinceEpoch}';
    await server!.call('product.product', 'create', args: [
      {
        'name': name,
        'sale_ok': true,
        'image_1920': _png,
        if (compat.usesRentPeriodicity)
          'rent_periodicity': 'days'
        else
          'rent_ok': true,
      },
    ]);

    final products = ProductProvider();
    await products.loadProducts(search: name);
    expect(products.error, isNull);
    expect(products.products, isNotEmpty);
    expectPng((products.products.first as Map)['image_128'],
        reason: 'the product list picture');
    products.dispose();

    // The product search used by the pickers goes through its own client.
    final found = await ProductSearchService().fetchProducts(searchQuery: name);
    expect(found, isNotEmpty);
    expectPng(found.first['image_128'], reason: 'the search picture');
  }, skip: skip);

  testWidgets('the home screen\'s user picture and an order\'s signature',
      (tester) async {
    late BuildContext context;
    late int companyId;
    final user = UserProvider();
    final orders = RentalOrderProvider();

    await tester.runAsync(() async {
      await server!.connect();
      compat = await OdooCompat.current();
      final session = (await OdooSessionManager.getCurrentSession())!;
      user.userId = session.userId;
      companyId = session.companyId;
    });
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<UserProvider>.value(value: user),
          ChangeNotifierProvider<CompanyProvider>.value(
            value: _FixedCompany(companyId),
          ),
          ChangeNotifierProvider<RentalOrderProvider>.value(value: orders),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(builder: (c) {
              context = c;
              return const SizedBox();
            }),
          ),
        ),
      ),
    );

    await tester.runAsync(() async {
      // The user's picture, as the greeting card reads it.
      await server!.call('res.users', 'write', args: [
        [user.userId],
        {'image_1920': _png},
      ]);
      await user.getCurrentUserDetails(context);
      expectPng(user.userImage, reason: 'the signed-in user\'s picture');

      // An order's signature, written the way the signature screen writes it
      // and read the way the order screen reads it.
      await orders.searchRentalOrders(context);
      final order = orders.rentalOrderScreenList.first;
      await orders.saveSignature(
        context,
        order.id,
        base64Decode(_png),
        'Live Tester',
        DateTime.now(),
      );
      await orders.fetchOrderById(context, order.id);
      expectPng(orders.selectedOrder!.signatureBytes,
          reason: 'the order signature');
      expect(orders.selectedOrder!.signedBy, 'Live Tester');
    });
  }, skip: skip != null);
}

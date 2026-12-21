// Live tests for the rest of the app's server traffic: companies, settings, the
// profile (with real, non-admin permissions) and creating/editing rental
// products. Opt-in, like the rest of test/live — see live_server.dart.
//
// The profile test signs in as a second, ordinary internal user, `staff`, who
// must exist on the server with the same password as the main login.
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_calls.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/products/model/rental_periodicity.dart';
import 'package:mobo_rental/features/profile/providers/profile_provider.dart';
import 'package:mobo_rental/features/settings/providers/settings_provider.dart';

import 'live_server.dart';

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

  test('the allowed companies load', () async {
    final companies = await OdooSessionManager.getAllowedCompaniesList();
    expect(companies, isNotEmpty);
    expect(companies.first['id'], isA<int>());
    expect(companies.first['name'], isA<String>());

    final dropdown = await OdooSessionManager.getCompaniesForDropdown();
    expect(dropdown, isNotEmpty);
  }, skip: skip);

  test('settings read languages, currencies and timezones from the server',
      () async {
    final settings = SettingsProvider();
    await settings.fetchAllLanguageRegionData();

    // The provider quietly falls back to a built-in list when a request fails,
    // so what is checked is a column only the server's answer carries.
    expect(settings.availableLanguages, isNotEmpty);
    expect(settings.availableLanguages.first, contains('iso_code'));
    expect(settings.availableCurrencies, isNotEmpty);
    expect(settings.availableCurrencies.first, contains('full_name'));
    expect(settings.availableTimezones, isNotEmpty);
    settings.dispose();
  }, skip: skip);

  group('the profile', () {
    test('loads for the signed-in user', () async {
      final profile = ProfileProvider();
      await profile.fetchUserProfile();
      expect(profile.error, isNull);
      expect(profile.userData, isNotNull);
      expect(profile.userData!['name'], isNotEmpty);
    });

    test('an ordinary user can edit their own details', () async {
      final staff = LiveServer(
        url: server!.url,
        database: server.database,
        login: 'staff',
        password: server.password,
      );
      await staff.connect();
      addTearDown(staff.close);

      final profile = ProfileProvider();
      await profile.fetchUserProfile();
      expect(profile.error, isNull);

      final stamp = DateTime.now().millisecondsSinceEpoch;

      // Odoo 19 and earlier let only partner managers write a contact, so an
      // ordinary user can edit just their own `res.users` fields there; 20
      // opened the partner up. The partner-owned fields are exercised only
      // where the server says this user may write them.
      final canEditPartner = await OdooCalls.canAccess('res.partner', 'write');

      // A mix the routing has to split: `name` and `email` are the user's own,
      // while `function`, `street` and `phone` live on the partner (the profile
      // keeps the phone number there unless `hr` supplies a work phone).
      await profile.saveProfileEdits({
        'name': 'Staff Member $stamp',
        'email': 'staff$stamp@example.com',
        if (canEditPartner) ...{
          'phone': '+1 555 $stamp'.substring(0, 14),
          'function': 'Tester $stamp',
          'street': '$stamp Test Road',
        },
      });

      final read = await staff.call(
        'res.users',
        'read',
        args: [
          [staff.session.userId],
          ['name', 'email', 'function', 'street'],
        ],
      ) as List;
      final row = read.first as Map;
      expect(row['name'], 'Staff Member $stamp');
      expect(row['email'], 'staff$stamp@example.com');
      if (canEditPartner) {
        expect(row['function'], 'Tester $stamp');
        expect(row['street'], '$stamp Test Road');
      }
    });
  }, skip: skip);

  group('rental products', () {
    test('a product is created with the rental terms the form sends', () async {
      final name = 'Live Rental ${DateTime.now().microsecondsSinceEpoch}';

      final Map<String, dynamic> payload;
      if (compat.usesRentPeriodicity) {
        // What the edit screen sends on 20: one periodicity, its times, and the
        // list price as the price of one period.
        payload = {
          'name': name,
          'list_price': 42.0,
          'sale_ok': true,
          'rent_periodicity': RentalPeriodicity.days.value,
          'pickup_time': 9.0,
          'return_time': 18.0,
        };
      } else {
        final recurrences = await server!.call(
          'sale.temporal.recurrence',
          'search_read',
          args: [
            [],
          ],
          kwargs: {
            'fields': ['display_name'],
            'limit': 1,
          },
        ) as List;
        payload = {
          'name': name,
          'list_price': 42.0,
          'sale_ok': true,
          'rent_ok': true,
          'product_pricing_ids': [
            [
              0,
              0,
              {
                'recurrence_id': (recurrences.first as Map)['id'],
                'price': 42.0,
                'currency_id': 1,
              },
            ],
          ],
        };
      }

      final id = await server!.call(
        'product.product',
        'create',
        args: [payload],
      ) as int;

      // What the detail screen reads back (the whole record, as it does).
      final read = ((await server.call(
        'product.product',
        'read',
        args: [
          [id],
          [],
        ],
      )) as List)
          .first as Map;
      if (compat.usesRentPeriodicity) {
        expect(read['rent_periodicity'], 'days');
        expect(read['pickup_time'], 9.0);
        expect(read['return_time'], 18.0);
        expect(read['display_price'], isA<String>());
        expect(read['display_price'], contains('42'));
      } else {
        expect(read['rent_ok'], isTrue);
      }

      // And it is listed by the same domain the Products screen uses.
      final listed = await server.call(
        'product.product',
        'search_count',
        args: [
          [
            ['id', '=', id],
            ...compat.rentableProductDomain,
          ],
        ],
      );
      expect(listed, 1);

      // Taking rental away again, as the form does with the toggle off.
      await server.call(
        'product.product',
        'write',
        args: [
          [id],
          compat.usesRentPeriodicity
              ? {'rent_periodicity': false}
              : {'rent_ok': false},
        ],
      );
      final stillListed = await server.call(
        'product.product',
        'search_count',
        args: [
          [
            ['id', '=', id],
            ...compat.rentableProductDomain,
          ],
        ],
      );
      expect(stillListed, 0);
    });

    test('the form\'s time validation agrees with the server\'s constraints',
        () async {
      if (!compat.usesRentPeriodicity) {
        markTestSkipped('pickup and return times exist only on Odoo 20');
        return;
      }

      Future<bool> accepted(RentalPeriodicity periodicity, double pickup,
          double returned) async {
        try {
          await server!.call(
            'product.template',
            'create',
            args: [
              {
                'name': 'Time check ${DateTime.now().microsecondsSinceEpoch}',
                'rent_periodicity': periodicity.value,
                'pickup_time': pickup,
                'return_time': returned,
              },
            ],
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      const cases = <(RentalPeriodicity, double, double)>[
        (RentalPeriodicity.days, 9, 18),
        (RentalPeriodicity.days, 18, 9),
        (RentalPeriodicity.weeks, 18, 9),
        (RentalPeriodicity.weeks, 9, 18),
        (RentalPeriodicity.nights, 15, 10), // a hotel: let at 15:00, out by 10:00
        (RentalPeriodicity.nights, 9, 18), // refused by Odoo
        (RentalPeriodicity.nights, 12, 12),
        (RentalPeriodicity.days, 23.5, 0),
      ];
      for (final (periodicity, pickup, returned) in cases) {
        final server = await accepted(periodicity, pickup, returned);
        final form = periodicity.validateTimes(pickup, returned) == null;
        expect(
          form,
          server,
          reason: '${periodicity.value} $pickup→$returned: the form says '
              '${form ? "ok" : "no"}, the server says ${server ? "ok" : "no"}',
        );
      }
    });

    test('the detail screen\'s analytics read is accepted', () async {
      // `pickup_date`, which this used to ask for, exists on no release; the
      // whole read was refused, so the screen's figures were always zero.
      final rows = await server!.call(
        'sale.order.line',
        'search_read',
        args: [
          [
            ['state', 'in', ['sale', 'done']],
            ['is_rental', '=', true],
          ],
        ],
        kwargs: {
          'fields': ['product_uom_qty', 'price_subtotal', 'create_date', 'start_date'],
          'order': 'id desc',
          'limit': 100,
        },
      );
      expect(rows, isA<List>());
    });
  }, skip: skip);
}

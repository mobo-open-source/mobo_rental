import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/odoo/odoo_schema.dart';
import 'package:mobo_rental/Core/odoo/odoo_version.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';

import '../helpers/fake_odoo.dart';

void main() {
  group('OdooCompat from the release alone', () {
    test('Odoo 16 through 19.0 use the rent_ok / pricing-rules model', () {
      for (final major in [16, 17, 18, 19]) {
        final compat = OdooCompat.forMajor(major);
        expect(compat.usesRentPeriodicity, isFalse, reason: '$major');
        expect(compat.rentableProductDomain, [
          ['rent_ok', '=', true],
        ]);
        expect(compat.partnerHasCompanyFields, isTrue, reason: '$major');
        expect(compat.saleLineHasLabel, isFalse, reason: '$major');
        expect(compat.saleLineTextField, 'name');
      }
    });

    test('Odoo 20 and its 19.5 series use periodicity', () {
      for (final release in const [OdooRelease(19, 5), OdooRelease(20, 0)]) {
        final compat = OdooCompat(release);
        expect(compat.usesRentPeriodicity, isTrue, reason: '$release');
        expect(compat.rentableProductDomain, [
          ['sale_ok', '=', true],
          ['rent_periodicity', '!=', false],
        ]);
        expect(compat.partnerHasCompanyFields, isFalse, reason: '$release');
        expect(compat.saleLineHasLabel, isTrue, reason: '$release');
        expect(compat.saleLineTextField, 'label');
      }
    });

    test('19.0 is not mistaken for the 19.5 series', () {
      final compat = OdooCompat(const OdooRelease(19, 0));
      expect(compat.usesRentPeriodicity, isFalse);
      expect(compat.usesFormattedReadGroup, isTrue);
    });

    test('the order line tax field was renamed in 19', () {
      expect(OdooCompat.forMajor(18).saleLineTaxField, 'tax_id');
      expect(OdooCompat.forMajor(19).saleLineTaxField, 'tax_ids');
      expect(OdooCompat(const OdooRelease(19, 5)).saleLineTaxField, 'tax_ids');
      expect(OdooCompat.forMajor(20).saleLineTaxField, 'tax_ids');
    });

    test('ORM method availability follows the release that introduced it', () {
      expect(OdooCompat.forMajor(17).hasHasAccess, isFalse);
      expect(OdooCompat.forMajor(18).hasHasAccess, isTrue);
      expect(OdooCompat.forMajor(18).usesFormattedReadGroup, isFalse);
      expect(OdooCompat.forMajor(19).usesFormattedReadGroup, isTrue);
      expect(OdooCompat.forMajor(20).usesFormattedReadGroup, isTrue);
    });

    test('existing members keep their answers', () {
      expect(OdooCompat.forMajor(18).hasMobileField, isTrue);
      expect(OdooCompat.forMajor(19).hasMobileField, isFalse);
      expect(OdooCompat.forMajor(18).userPhoneIsSelfWritable, isFalse);
      expect(OdooCompat.forMajor(19).userPhoneIsSelfWritable, isTrue);
      expect(OdooCompat.forMajor(19).userSelfWritableFields, contains('phone'));
      expect(
        OdooCompat.forMajor(18).userSelfWritableFields,
        isNot(contains('phone')),
      );
    });

    test('isUntested is true only outside 16..20', () {
      expect(OdooCompat.forMajor(15).isUntested, isTrue);
      expect(OdooCompat.forMajor(16).isUntested, isFalse);
      expect(OdooCompat.forMajor(20).isUntested, isFalse);
      expect(OdooCompat.forMajor(21).isUntested, isTrue);
    });
  });

  group('OdooCompat verified against the server', () {
    late FakeOdoo server;

    Future<void> connect(String version, {required Set<String> fields}) async {
      server = FakeOdoo(serverVersion: version);
      server.on('product.template.fields_get', fieldsGetAnswering(fields));
      server.on('res.partner.fields_get', fieldsGetAnswering(fields));
      server.on('sale.order.line.fields_get', fieldsGetAnswering(fields));
      await server.install();
    }

    test('a 20 server is recognised from its fields', () async {
      await connect(
        '19.5a1+e',
        fields: {'rent_periodicity', 'label'}, // and no company_name
      );
      final compat = await OdooCompat.current();
      expect(compat.usesRentPeriodicity, isTrue);
      expect(compat.saleLineHasLabel, isTrue);
      expect(compat.partnerHasCompanyFields, isFalse);
    });

    test('a 19.0 server is recognised from its fields', () async {
      await connect('19.0+e', fields: {'rent_ok', 'company_name'});
      final compat = await OdooCompat.current();
      expect(compat.usesRentPeriodicity, isFalse);
      expect(compat.saleLineHasLabel, isFalse);
      expect(compat.partnerHasCompanyFields, isTrue);
    });

    test('the server outranks the version string it was stored under', () async {
      // A session opened on 19.0 that is now talking to a server upgraded to
      // 20: the stored number says 19, the fields say otherwise.
      await connect('19.0+e', fields: {'rent_periodicity', 'label'});
      final compat = await OdooCompat.current();
      expect(compat.usesRentPeriodicity, isTrue);
      expect(compat.rentableProductDomain.last, ['rent_periodicity', '!=', false]);
    });

    test('a SaaS build between releases follows its fields, not its number', () async {
      // saas~19.2 says "19", which would mean legacy; a build whose rentals are
      // already periodic must not be sent `rent_ok`.
      await connect('saas~19.2', fields: {'rent_periodicity'});
      expect((await OdooCompat.current()).usesRentPeriodicity, isTrue);
    });

    test('with neither rental field the release decides', () async {
      // `sale_renting` not installed: no evidence either way.
      await connect('17.0', fields: {});
      expect((await OdooCompat.current()).usesRentPeriodicity, isFalse);
      await connect('19.5a1+e', fields: {});
      expect((await OdooCompat.current()).usesRentPeriodicity, isTrue);
    });

    test('a probe that fails leaves the release in charge', () async {
      server = FakeOdoo(serverVersion: '19.5a1+e');
      server.on('product.template.fields_get', (_) => throw Exception('boom'));
      server.on('res.partner.fields_get', (_) => throw Exception('boom'));
      server.on('sale.order.line.fields_get', (_) => throw Exception('boom'));
      await server.install();

      final compat = await OdooCompat.current();
      expect(compat.usesRentPeriodicity, isTrue);
      expect(compat.partnerHasCompanyFields, isFalse);
    });

    test('a failed probe is retried, not remembered as "absent"', () async {
      server = FakeOdoo(serverVersion: '17.0');
      var calls = 0;
      server.on('product.template.fields_get', (call) {
        if (++calls == 1) throw Exception('network down');
        return fieldsGetAnswering({'rent_ok'})(call);
      });
      server.on('res.partner.fields_get', fieldsGetAnswering({}));
      server.on('sale.order.line.fields_get', fieldsGetAnswering({}));
      await server.install();

      await OdooCompat.current();
      expect(OdooSchema.known('product.template', 'rent_ok'), isNull);

      await OdooCompat.current();
      expect(OdooSchema.known('product.template', 'rent_ok'), isTrue);
    });

    test('the probe asks once per account, not once per call', () async {
      await connect('19.5a1+e', fields: {'rent_periodicity'});
      await OdooCompat.current();
      await OdooCompat.current();
      await OdooCompat.current();
      expect(server.callsTo('product.template.fields_get').length, 1);
      expect(server.callsTo('res.partner.fields_get').length, 1);
    });

    test('probes ask for just the fields in question', () async {
      await connect('19.5a1+e', fields: {'rent_periodicity'});
      await OdooCompat.current();

      final call = server.callsTo('product.template.fields_get').single;
      expect(call.args.first, ['rent_periodicity', 'rent_ok']);
      expect(call.args[1], ['type']);
    });

    test('cached reflects the probe once it has run', () async {
      await connect('saas~19.2', fields: {'rent_periodicity'});
      // Before the probe: the release alone, and `saas~19.2` reads as legacy.
      expect(OdooCompat.cached.usesRentPeriodicity, isFalse);
      await OdooCompat.current();
      expect(OdooCompat.cached.usesRentPeriodicity, isTrue);
    });

    test('cached with no session falls back to the documented default', () {
      OdooVersion.reset();
      OdooSchema.reset();
      OdooSessionManager.resetForTesting();
      // No server installed: nothing to read a version from.
      expect(
        OdooCompat.cached.release,
        const OdooRelease(OdooVersion.fallbackMajor),
      );
    });
  });
}

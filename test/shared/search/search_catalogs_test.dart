import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/odoo/odoo_version.dart';
import 'package:mobo_rental/shared/search/customer_search_catalog.dart';
import 'package:mobo_rental/shared/search/mobo_search_catalog.dart';
import 'package:mobo_rental/shared/search/product_search_catalog.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';

/// The two data models the catalogs have to serve: Odoo 19.0 and the 20 series.
final legacy = OdooCompat(const OdooRelease(19, 0));
final twenty = OdooCompat(const OdooRelease(19, 5));

/// Checks a domain is well-formed Polish notation: every operator has its
/// operands, and exactly one expression remains. A malformed one is what a
/// miscounted '|' prefix produces, and Odoo rejects it outright.
void expectWellFormed(List<dynamic> domain) {
  var open = 1; // expressions still wanted
  for (final term in domain) {
    if (open <= 0) {
      // Top-level terms are implicitly AND-ed: a new expression starts.
      open = 1;
    }
    if (term == '|' || term == '&') {
      open += 1; // an operator consumes the slot and wants two operands
    } else if (term == '!') {
      // wants one operand; the slot stays open
    } else {
      open -= 1;
    }
  }
  expect(open, lessThanOrEqualTo(0), reason: 'dangling operator in $domain');
}

void main() {
  group('ProductSearchCatalog', () {
    test('lists rentable products by the release\'s own rental model', () {
      expect(ProductSearchCatalog.baseDomain(legacy), [
        ['rent_ok', '=', true],
      ]);
      expect(ProductSearchCatalog.baseDomain(twenty), [
        ['sale_ok', '=', true],
        ['rent_periodicity', '!=', false],
      ]);
    });

    test('product types follow the 18 rework, and are unchanged on 20', () {
      final seventeen = ProductSearchCatalog.filters(OdooCompat.forMajor(17));
      expect(seventeen.map((f) => f.id), contains('consumable'));
      expect(seventeen.map((f) => f.id), isNot(contains('combo')));

      for (final compat in [legacy, twenty]) {
        final ids = ProductSearchCatalog.filters(compat).map((f) => f.id);
        expect(ids, containsAll(['goods', 'services', 'combo', 'favorites']));
      }
    });

    test('groups by `type` from 18 and `detailed_type` before', () {
      expect(
        ProductSearchCatalog.groupBys(OdooCompat.forMajor(17)).first.field,
        'detailed_type',
      );
      expect(ProductSearchCatalog.groupBys(twenty).first.field, 'type');
    });

    test('the search box is a well-formed OR over reference, name, barcode', () {
      final domain = ProductSearchCatalog.searchDomain('lamp');
      expectWellFormed(domain);
      expect(domain.where((t) => t == '|'), hasLength(2));
    });
  });

  group('CustomerSearchCatalog', () {
    test('keeps Persons and Companies where the partner has company fields', () {
      final filters = CustomerSearchCatalog.filters(legacy);
      expect(filters.map((f) => f.id), ['type_person', 'type_company', 'inactive']);
      expect(filters.first.label, 'Persons');
    });

    test('before 19 the same filter is called Individuals', () {
      final filters = CustomerSearchCatalog.filters(OdooCompat.forMajor(17));
      expect(filters.first.label, 'Individuals');
    });

    test('on 20 offers "Subject to VAT" instead, as the web client does', () {
      final filters = CustomerSearchCatalog.filters(twenty);
      expect(filters.map((f) => f.id), ['filter_vat_set', 'inactive']);
      final vat = filters.first;
      expect(vat.label, 'Subject to VAT');
      expect(vat.leaves(_ctx), [
        ['has_vat', '=', true],
      ]);
    });

    test('names no field that Odoo 20 removed', () {
      // `is_company` still exists there, but `company_registry` does not, and
      // naming it fails the whole search.
      final domain = CustomerSearchCatalog.searchDomain(twenty, 'acme');
      expect(domain.toString(), isNot(contains('company_registry')));
      expectWellFormed(domain);
      expect(domain.where((t) => t == '|'), hasLength(3));
    });

    test('before 20 still searches the company registry', () {
      final domain = CustomerSearchCatalog.searchDomain(legacy, 'acme');
      expect(domain.toString(), contains('company_registry'));
      expectWellFormed(domain);
      expect(domain.where((t) => t == '|'), hasLength(4));
    });

    test('the section heading says what the filters are about', () {
      expect(CustomerSearchCatalog.sectionLabels(legacy)[0], 'Contact Type');
      expect(CustomerSearchCatalog.sectionLabels(twenty)[0], 'Tax');
      expect(CustomerSearchCatalog.sectionLabels()[0], 'Contact Type');
    });

    test('offers only group-bys the server can actually perform', () {
      final fields = CustomerSearchCatalog.groupBys().map((g) => g.field);
      expect(fields, ['user_id', 'parent_id', 'country_id']);
      // Odoo cannot group by the bare `properties` field on any release.
      expect(fields, isNot(contains('properties')));
    });
  });

  group('RentalOrderSearchCatalog', () {
    test('Odoo 20 shortens "To Do Today" to "Today"; the domain is the same', () {
      final old = RentalOrderSearchCatalog.filters(legacy)
          .firstWhere((f) => f.id == 'filter_today');
      final current = RentalOrderSearchCatalog.filters(twenty)
          .firstWhere((f) => f.id == 'filter_today');
      expect(old.label, 'To Do Today');
      expect(current.label, 'Today');
      expect(current.leaves(_ctx), old.leaves(_ctx));
    });

    test('always restricts to rental orders', () {
      expect(RentalOrderSearchCatalog.baseDomain, [
        ['is_rental_order', '=', true],
      ]);
    });
  });
}

final _ctx = MoboFilterContext(uid: 7, now: DateTime(2026, 10, 13, 12));

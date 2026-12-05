import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_version.dart';

void main() {
  group('OdooVersion.parseRelease', () {
    test('reads every shape a server really reports', () {
      // Each string below was reported by (or is documented for) an Odoo
      // server; the first two come from the 19.0 and 20 development servers
      // this was verified against.
      const cases = <String, OdooRelease>{
        '19.0+e': OdooRelease(19, 0),
        '19.5a1+e': OdooRelease(19, 5),
        '19.5.1.3': OdooRelease(19, 5), // `base`'s latest_version on that server
        '16.0': OdooRelease(16, 0),
        '17.0-20240101': OdooRelease(17, 0),
        'saas~16.3': OdooRelease(16, 3),
        'saas~18.2+e': OdooRelease(18, 2),
        '20.0': OdooRelease(20, 0),
        '20': OdooRelease(20, 0),
      };
      cases.forEach((raw, expected) {
        expect(OdooVersion.parseRelease(raw), expected, reason: raw);
      });
    });

    test('says nothing for strings that carry no version', () {
      for (final raw in <String?>[null, '', 'null', 'abc', '0.0', 'saas~']) {
        expect(OdooVersion.parseRelease(raw), isNull, reason: '$raw');
      }
    });

    test('parseMajor survives what splitting on the first dot did not', () {
      // `'saas~19.5'.split('.').first` is `saas~19`, which int.parse rejects.
      expect(OdooVersion.parseMajor('saas~19.5'), 19);
      expect(OdooVersion.parseMajor('19.5a1+e'), 19);
      expect(OdooVersion.parseMajor('17.0'), 17);
      expect(OdooVersion.parseMajor(null), isNull);
    });
  });

  group('OdooRelease', () {
    test('orders by major, then minor', () {
      expect(const OdooRelease(19, 5).compareTo(const OdooRelease(19, 0)), 1);
      expect(const OdooRelease(19, 5).compareTo(const OdooRelease(20, 0)), -1);
      expect(const OdooRelease(18, 9).isAtLeast(19), isFalse);
      expect(const OdooRelease(19, 0).isAtLeast(19), isTrue);
      expect(const OdooRelease(19, 0).isAtLeast(19, 5), isFalse);
    });

    test('files the 19.5 pre-release series with Odoo 20, not with 19.0', () {
      // The Odoo 20 development server reports itself as 19.5 and already has
      // the 20 data model. Comparing the major alone would call it 19.
      expect(const OdooRelease(19, 5).isTwentyOrLater, isTrue);
      expect(const OdooRelease(20, 0).isTwentyOrLater, isTrue);
      expect(const OdooRelease(19, 0).isTwentyOrLater, isFalse);
      expect(const OdooRelease(18, 0).isTwentyOrLater, isFalse);
    });

    test('is a value type', () {
      expect(const OdooRelease(19, 5), const OdooRelease(19, 5));
      expect(
        const OdooRelease(19, 5).hashCode,
        const OdooRelease(19, 5).hashCode,
      );
      expect(const OdooRelease(19, 5).toString(), '19.5');
    });
  });

  test('the supported range covers 16 through 20', () {
    expect(OdooVersion.minSupported, 16);
    expect(OdooVersion.maxSupported, 20);
  });
}

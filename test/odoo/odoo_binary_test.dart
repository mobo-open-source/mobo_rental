import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/odoo/odoo_binary.dart';

import '../helpers/fake_odoo.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';

void main() {
  const png = 'iVBORw0KGgo=';

  group('OdooBinary.isBinaryObject', () {
    test('matches exactly the object Odoo 20 reads a binary field as', () {
      expect(OdooBinary.isBinaryObject({'content': png, 'size': 70}), isTrue);
      expect(
        OdooBinary.isBinaryObject({
          'content': png,
          'size': 70,
          'filename': 'logo.png',
        }),
        isTrue,
      );
    });

    test('leaves everything else alone', () {
      expect(OdooBinary.isBinaryObject(png), isFalse);
      expect(OdooBinary.isBinaryObject(false), isFalse);
      expect(OdooBinary.isBinaryObject(null), isFalse);
      expect(OdooBinary.isBinaryObject([png]), isFalse);
      // `web_read` describes a binary without its content.
      expect(
        OdooBinary.isBinaryObject({'size': 70, 'checksum': 'abc'}),
        isFalse,
      );
      // A map that merely has a `content` key is somebody else's data.
      expect(
        OdooBinary.isBinaryObject({'content': 'hi', 'size': 2, 'author': 'x'}),
        isFalse,
      );
      expect(OdooBinary.isBinaryObject({'content': 5, 'size': 70}), isFalse);
      expect(OdooBinary.isBinaryObject({'content': png}), isFalse);
    });
  });

  group('OdooBinary.flatten', () {
    test('turns a read result into the base64 strings callers expect', () {
      final result = <dynamic>[
        <String, dynamic>{
          'id': 1,
          'name': 'Acme',
          'image_128': {'content': png, 'size': 70},
          'image_1920': false, // an empty binary stays false
        },
      ];
      final flat = OdooBinary.flatten(result) as List;
      expect(flat.first['image_128'], png);
      expect(flat.first['image_1920'], false);
      expect(flat.first['name'], 'Acme');
    });

    test('is a no-op on the plain strings every earlier release sends', () {
      final result = [
        {'id': 1, 'image_128': png, 'signature': 'abc', 'tax_ids': [1, 2]},
      ];
      final before = result.toString();
      expect(OdooBinary.flatten(result).toString(), before);
    });

    test('reaches into nested lists and maps', () {
      final result = <String, dynamic>{
        'records': <dynamic>[
          <String, dynamic>{
            'product_id': <String, dynamic>{
              'display_name': 'Bike',
              'image_128': {'content': png, 'size': 3},
            },
          },
        ],
      };
      final flat = OdooBinary.flatten(result) as Map;
      expect(flat['records'][0]['product_id']['image_128'], png);
    });

    test('replaces in place, without copying the image', () {
      final row = <String, dynamic>{
        'image_128': {'content': png, 'size': 70},
      };
      final result = <dynamic>[row];
      OdooBinary.flatten(result);
      expect(identical(result.first, row), isTrue);
      expect(row['image_128'], png);
    });

    test('an object with no content is "no picture", as false', () {
      // The record says it has a file (size > 0) that the server could not
      // supply. Before 20 an absent binary was `false`, never `''`.
      final result = <dynamic>[
        <String, dynamic>{'image_128': {'content': '', 'size': 10692}},
      ];
      expect((OdooBinary.flatten(result) as List).first['image_128'], false);
      expect(OdooBinary.flatten({'content': '', 'size': 1}), false);
    });

    test('a bare binary object is flattened too', () {
      expect(OdooBinary.flatten({'content': png, 'size': 70}), png);
    });

    test('passes scalars and null straight through', () {
      expect(OdooBinary.flatten(true), true);
      expect(OdooBinary.flatten(42), 42);
      expect(OdooBinary.flatten(null), isNull);
      expect(OdooBinary.flatten('text'), 'text');
    });

    test('an unmodifiable result is returned as it came, not thrown at', () {
      final frozen = List<dynamic>.unmodifiable([
        {'content': png, 'size': 70},
      ]);
      expect(() => OdooBinary.flatten(frozen), returnsNormally);
    });

    test('a narrowly typed collection is returned as it came, not thrown at', () {
      final typed = [
        {'image': {'content': png, 'size': 70}},
      ];
      expect(() => OdooBinary.flatten(typed), returnsNormally);
    });
  });

  group('at the session manager boundary', () {
    test('callKwWithCompany hands every caller the string form', () async {
      final server = FakeOdoo(serverVersion: '19.5a1+e');
      server.on('res.users.read', (_) => <dynamic>[
        <String, dynamic>{
          'id': 7,
          'name': 'Tester',
          'image_1920': {'content': png, 'size': 70},
        },
      ]);
      await server.install();

      final rows = await OdooSessionManager.callKwWithCompany({
        'model': 'res.users',
        'method': 'read',
        'args': [
          [7],
          ['name', 'image_1920'],
        ],
        'kwargs': {},
      }) as List;
      expect(rows.first['image_1920'], png);
    });

    test('so does the call made without a company', () async {
      final server = FakeOdoo(serverVersion: '19.5a1+e');
      server.on('res.partner.search_read', (_) => <dynamic>[
        <String, dynamic>{'image_128': {'content': png, 'size': 70}},
      ]);
      await server.install();

      final rows = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'res.partner',
        'method': 'search_read',
        'args': [[]],
        'kwargs': {},
      }) as List;
      expect(rows.first['image_128'], png);
    });
  });
}

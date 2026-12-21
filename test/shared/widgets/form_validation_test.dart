import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/shared/widgets/forms/form_validation.dart';

/// 40 fields, only [invalidIndex] fails — far taller than the test surface, so
/// most of them are off-screen at any one time.
Widget _form(
  GlobalKey<FormState> key, {
  required int? invalidIndex,
  required bool lazy,
}) {
  final fields = [
    for (var i = 0; i < 40; i++)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          key: ValueKey('field$i'),
          validator: (_) => i == invalidIndex ? 'invalid $i' : null,
        ),
      ),
  ];
  return MaterialApp(
    home: Scaffold(
      body: Form(
        key: key,
        child: lazy
            ? ListView(padding: const EdgeInsets.all(20), children: fields)
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(children: fields),
              ),
      ),
    ),
  );
}

Future<void> _scrollTo(WidgetTester tester, double dy) async {
  await tester.drag(find.byType(Scrollable).first, Offset(0, dy));
  await tester.pumpAndSettle();
}

void main() {
  group('why the forms are not lazy lists', () {
    // This documents the Flutter behaviour the forms are built around: if it
    // ever stops being true, the Column workaround can go.
    testWidgets('Form.validate() skips fields a ListView has unmounted', (
      tester,
    ) async {
      final key = GlobalKey<FormState>();
      await tester.pumpWidget(_form(key, invalidIndex: 1, lazy: true));
      await _scrollTo(tester, -5000);

      expect(key.currentState!.validate(), isTrue);
    });

    testWidgets('in a Column every field is validated wherever you scrolled', (
      tester,
    ) async {
      final key = GlobalKey<FormState>();
      await tester.pumpWidget(_form(key, invalidIndex: 1, lazy: false));
      await _scrollTo(tester, -5000);

      expect(key.currentState!.validate(), isFalse);
    });
  });

  group('validateAndReveal', () {
    testWidgets('returns true and scrolls nowhere when everything is valid', (
      tester,
    ) async {
      final key = GlobalKey<FormState>();
      await tester.pumpWidget(_form(key, invalidIndex: null, lazy: false));
      await _scrollTo(tester, -5000);
      final before = tester.getTopLeft(find.byKey(const ValueKey('field39')));

      expect(validateAndReveal(key), isTrue);
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(find.byKey(const ValueKey('field39'))), before);
    });

    testWidgets('returns false and brings an off-screen invalid field into '
        'view', (tester) async {
      final key = GlobalKey<FormState>();
      await tester.pumpWidget(_form(key, invalidIndex: 1, lazy: false));
      // Down at the bottom, field 1 is far above the viewport.
      await _scrollTo(tester, -5000);
      expect(find.byKey(const ValueKey('field1')).hitTestable(), findsNothing);

      expect(validateAndReveal(key), isFalse);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('field1')).hitTestable(),
        findsOneWidget,
      );
      expect(find.text('invalid 1'), findsOneWidget);
    });

    testWidgets('reveals the first of several invalid fields, top to bottom', (
      tester,
    ) async {
      final key = GlobalKey<FormState>();
      final fields = [
        for (var i = 0; i < 40; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              key: ValueKey('field$i'),
              validator: (_) => (i == 12 || i == 30) ? 'invalid $i' : null,
            ),
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: key,
              child: SingleChildScrollView(child: Column(children: fields)),
            ),
          ),
        ),
      );
      await _scrollTo(tester, -5000);

      expect(validateAndReveal(key), isFalse);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('field12')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('field30')).hitTestable(), findsNothing);
    });

    testWidgets('returns false rather than throwing when the form is gone', (
      tester,
    ) async {
      final key = GlobalKey<FormState>();
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));

      expect(validateAndReveal(key), isFalse);
    });
  });
}

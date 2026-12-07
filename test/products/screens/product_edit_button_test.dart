import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/shared/widgets/toggles/mobo_checkbox.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/features/products/screen/product_edit_screen.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_bottom_action_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The screen fetches its dropdown options from Odoo on open. With empty
/// preferences there is no session, so those calls fail fast — which the screen
/// survives by showing the form without options, and is all these tests need.
Future<void> _pump(WidgetTester tester, {Map<String, dynamic>? product}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        primaryColor: const Color(0xFFC03355),
        splashFactory: NoSplash.splashFactory,
      ),
      home: ProductEditScreen(product: product, isEditing: product != null),
    ),
  );
  // Past the failed fetches and their error snackbar.
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 5));
  // Each failed fetch queues an error snackbar, and they float over the lower
  // part of the form — where a tap would land on one instead of the control.
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .clearSnackBars();
  await tester.pumpAndSettle();
}

Finder get _submit => find.descendant(
  of: find.byType(MoboBottomActionBar),
  matching: find.byType(ElevatedButton),
);

bool _enabled(WidgetTester tester) =>
    tester.widget<ElevatedButton>(_submit).onPressed != null;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Create is pinned in the bottom bar, not in the form', (
    tester,
  ) async {
    await _pump(tester);

    expect(_submit, findsOneWidget);
    expect(
      find.descendant(of: _submit, matching: find.text('Create Product')),
      findsOneWidget,
    );
    expect(find.byType(ElevatedButton), findsOneWidget);
  });

  testWidgets('it is disabled until a product name is typed', (tester) async {
    await _pump(tester);
    expect(_enabled(tester), isFalse);

    await tester.enterText(find.byType(TextField).first, 'Tripod');
    await tester.pump();

    expect(_enabled(tester), isTrue);
  });

  testWidgets('clearing the name disables it again', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Tripod');
    await tester.pump();
    expect(_enabled(tester), isTrue);

    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  testWidgets('a name of only spaces does not enable it', (tester) async {
    await _pump(tester);

    await tester.enterText(find.byType(TextField).first, '   ');
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  group('editing an existing product', () {
    final drone = <String, dynamic>{
      'id': 9,
      'name': 'Drone',
      'default_code': 'DR-1',
      'rent_ok': true,
    };

    Finder field(int index) => find.byType(TextField).at(index);

    testWidgets('says Save Changes, but starts disabled: nothing changed', (
      tester,
    ) async {
      await _pump(tester, product: drone);

      expect(
        find.descendant(of: _submit, matching: find.text('Save Changes')),
        findsOneWidget,
      );
      expect(_enabled(tester), isFalse);
    });

    testWidgets('changing a field enables it', (tester) async {
      await _pump(tester, product: drone);

      await tester.enterText(field(1), 'DR-2');
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('putting the original value back disables it again', (
      tester,
    ) async {
      await _pump(tester, product: drone);
      await tester.enterText(field(1), 'DR-2');
      await tester.pump();
      expect(_enabled(tester), isTrue);

      await tester.enterText(field(1), 'DR-1');
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('spaces around a value are not a change', (tester) async {
      await _pump(tester, product: drone);

      await tester.enterText(field(1), '  DR-1 ');
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('a change is not enough while the required name is empty', (
      tester,
    ) async {
      await _pump(tester, product: drone);
      await tester.enterText(field(1), 'DR-2');
      await tester.pump();
      expect(_enabled(tester), isTrue);

      await tester.enterText(field(0), '');
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('flipping a switch enables it, and flipping back disables it', (
      tester,
    ) async {
      await _pump(tester, product: drone);
      final canBeSold = find.byType(MoboCheckbox).at(1);
      await tester.ensureVisible(canBeSold);
      await tester.pump();

      await tester.tap(canBeSold);
      await tester.pump();
      expect(_enabled(tester), isTrue);

      await tester.tap(canBeSold);
      await tester.pump();
      expect(_enabled(tester), isFalse);
    });

    testWidgets('adding a pricing rule enables it', (tester) async {
      await _pump(tester, product: drone);
      final addRule = find.text('+ Add Rule');
      await tester.ensureVisible(addRule);
      await tester.pump();

      await tester.tap(addRule);
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });
  });

  testWidgets('every field stays mounted however far the form is scrolled, '
      'so validation reaches all of them', (tester) async {
    await _pump(tester);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -4000));
    await tester.pumpAndSettle();

    // Scrolled well clear of the name field, yet it is still mounted — which
    // is what lets Form.validate() reach it from the pinned button.
    expect(find.text('Product Name').hitTestable(), findsNothing);
    expect(find.text('Product Name', skipOffstage: false), findsWidgets);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/shared/widgets/toggles/mobo_checkbox.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/features/products/screen/product_edit_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _drone = <String, dynamic>{
  'id': 9,
  'name': 'Drone',
  'default_code': 'DR-1',
  'rent_ok': true,
};

/// The screen on top of another route, so there is somewhere to go back to.
Future<void> _open(WidgetTester tester, {Map<String, dynamic>? product}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        primaryColor: const Color(0xFFC03355),
        splashFactory: NoSplash.splashFactory,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProductEditScreen(
                    product: product,
                    isEditing: product != null,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(seconds: 5));
  // The failed option fetches queue error snackbars over the form.
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .clearSnackBars();
  await tester.pumpAndSettle();
}

Future<void> _systemBack(WidgetTester tester) async {
  await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
  await tester.pumpAndSettle();
}

Future<void> _tapArrow(WidgetTester tester) async {
  await tester.tap(
    find.descendant(of: find.byType(AppBar), matching: find.byType(IconButton)),
  );
  await tester.pumpAndSettle();
}

Finder get _screen => find.byType(ProductEditScreen);
Finder get _dialog => find.text('Unsaved Changes');

Future<void> _type(WidgetTester tester, int field, String text) async {
  await tester.enterText(find.byType(TextField).at(field), text);
  await tester.pump();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('an existing product', () {
    testWidgets('goes back without asking when nothing changed', (
      tester,
    ) async {
      await _open(tester, product: _drone);
      expect(_screen, findsOneWidget);

      await _systemBack(tester);

      expect(_dialog, findsNothing);
      expect(_screen, findsNothing);
    });

    testWidgets('asks before going back once a field has changed', (
      tester,
    ) async {
      await _open(tester, product: _drone);
      await _type(tester, 1, 'DR-2');

      await _systemBack(tester);

      expect(_dialog, findsOneWidget);
      expect(_screen, findsOneWidget);
    });

    testWidgets('Stay keeps the form and the change', (tester) async {
      await _open(tester, product: _drone);
      await _type(tester, 1, 'DR-2');
      await _systemBack(tester);

      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();

      expect(_dialog, findsNothing);
      expect(_screen, findsOneWidget);
      expect(find.text('DR-2'), findsOneWidget);
    });

    testWidgets('Leave goes back', (tester) async {
      await _open(tester, product: _drone);
      await _type(tester, 1, 'DR-2');
      await _systemBack(tester);

      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();

      expect(_screen, findsNothing);
    });

    testWidgets('does not ask when the change was put back', (tester) async {
      await _open(tester, product: _drone);
      await _type(tester, 1, 'DR-2');
      await _type(tester, 1, 'DR-1');

      await _systemBack(tester);

      expect(_dialog, findsNothing);
      expect(_screen, findsNothing);
    });

    testWidgets('asks after a switch is flipped', (tester) async {
      await _open(tester, product: _drone);
      final canBeSold = find.byType(MoboCheckbox).at(1);
      await tester.ensureVisible(canBeSold);
      await tester.pump();
      await tester.tap(canBeSold);
      await tester.pump();

      await _systemBack(tester);

      expect(_dialog, findsOneWidget);
    });

    testWidgets('asks after a pricing rule is added', (tester) async {
      await _open(tester, product: _drone);
      final addRule = find.text('+ Add Rule');
      await tester.ensureVisible(addRule);
      await tester.pump();
      await tester.tap(addRule);
      await tester.pump();

      await _systemBack(tester);

      expect(_dialog, findsOneWidget);
    });

    testWidgets('the app bar arrow goes back at once when nothing changed', (
      tester,
    ) async {
      await _open(tester, product: _drone);

      await _tapArrow(tester);

      expect(_dialog, findsNothing);
      expect(_screen, findsNothing);
    });

    testWidgets('the app bar arrow asks once something has changed', (
      tester,
    ) async {
      await _open(tester, product: _drone);
      await _type(tester, 1, 'DR-2');

      await _tapArrow(tester);

      expect(_dialog, findsOneWidget);
      expect(_screen, findsOneWidget);
    });
  });

  group('a new product', () {
    testWidgets('goes back without asking when nothing was entered', (
      tester,
    ) async {
      // It opens with a pricing rule already in it; that is how it started,
      // not something the user did.
      await _open(tester);

      await _systemBack(tester);

      expect(_dialog, findsNothing);
      expect(_screen, findsNothing);
    });

    testWidgets('asks once anything has been entered', (tester) async {
      await _open(tester);
      await _type(tester, 0, 'Tripod');

      await _systemBack(tester);

      expect(_dialog, findsOneWidget);
      expect(_screen, findsOneWidget);
    });

    testWidgets('a name of only spaces is not worth asking about', (
      tester,
    ) async {
      await _open(tester);
      await _type(tester, 0, '   ');

      await _systemBack(tester);

      expect(_dialog, findsNothing);
    });

    testWidgets('the app bar arrow asks too', (tester) async {
      await _open(tester);
      await _type(tester, 0, 'Tripod');

      await _tapArrow(tester);

      expect(_dialog, findsOneWidget);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/features/rental_orders/models/customer_model.dart';
import 'package:mobo_rental/features/rental_orders/models/order_line_model.dart';
import 'package:mobo_rental/features/rental_orders/models/payment_term_model.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/features/rental_orders/screens/create_rental_order.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_bottom_action_bar.dart';
import 'package:provider/provider.dart';

ProductLine _line() => ProductLine(
  id: -1,
  productId: 7,
  name: 'Camera',
  price: 10,
  quantity: 1,
  taxes: const [],
  subtotal: 10,
  tax: 0,
  lineTotal: 10,
);

Customer _customer() => Customer(id: 3, name: 'Ada', phone: null);

Future<CreateRentalProvider> _pump(WidgetTester tester) async {
  final provider = CreateRentalProvider();
  await tester.pumpWidget(
    ChangeNotifierProvider<CreateRentalProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: ThemeData(
          primaryColor: const Color(0xFFC03355),
          splashFactory: NoSplash.splashFactory,
        ),
        home: const CreateRentalOrder(),
      ),
    ),
  );
  await tester.pump();
  return provider;
}

/// The pinned button, found by what it is rather than by its text.
Finder get _submit => find.descendant(
  of: find.byType(MoboBottomActionBar),
  matching: find.byType(ElevatedButton),
);

bool _enabled(WidgetTester tester) =>
    tester.widget<ElevatedButton>(_submit).onPressed != null;

/// The screen on top of another route, so there is somewhere to go back to.
Future<CreateRentalProvider> _pumpOpened(
  WidgetTester tester,
  void Function(CreateRentalProvider provider) prepare,
) async {
  final provider = CreateRentalProvider();
  prepare(provider);
  await tester.pumpWidget(
    ChangeNotifierProvider<CreateRentalProvider>.value(
      value: provider,
      child: MaterialApp(
        theme: ThemeData(
          primaryColor: const Color(0xFFC03355),
          splashFactory: NoSplash.splashFactory,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CreateRentalOrder()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return provider;
}

Future<void> _goBack(WidgetTester tester) async {
  await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
  await tester.pumpAndSettle();
}

ProductLine _loadedLine({int quantity = 1}) => ProductLine(
  id: 11,
  productId: 7,
  name: 'Camera',
  price: 10,
  quantity: quantity,
  taxes: const [],
  subtotal: 10,
  tax: 0,
  lineTotal: 10,
);

void _asLoadedOrder(CreateRentalProvider p) {
  p.isEditingExistingOrder = true;
  p.editingOrderId = 42;
  p.editingOrderName = 'S00042';
  p.setCustomer(_customer());
  p.selectedProducts = [_loadedLine()];
  p.captureLoadedState();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('the Create button is pinned in the bottom bar', (tester) async {
    await _pump(tester);

    expect(_submit, findsOneWidget);
    expect(find.text('Create Rental'), findsOneWidget);
  });

  testWidgets('it is disabled on an empty order', (tester) async {
    await _pump(tester);

    expect(_enabled(tester), isFalse);
  });

  testWidgets('a customer alone does not enable it', (tester) async {
    final provider = await _pump(tester);

    provider.setCustomer(_customer());
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  testWidgets('products alone do not enable it', (tester) async {
    final provider = await _pump(tester);

    provider.selectedProducts.add(_line());
    provider.notifyListeners();
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  testWidgets('a customer and a product enable it', (tester) async {
    final provider = await _pump(tester);

    provider.selectedProducts.add(_line());
    provider.setCustomer(_customer());
    await tester.pump();

    expect(_enabled(tester), isTrue);
  });

  testWidgets('removing the customer disables it again', (tester) async {
    final provider = await _pump(tester);
    provider.selectedProducts.add(_line());
    provider.setCustomer(_customer());
    await tester.pump();
    expect(_enabled(tester), isTrue);

    provider.removeCustomer();
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  testWidgets('it blocks a second tap while the order is being created', (
    tester,
  ) async {
    final provider = await _pump(tester);
    provider.selectedProducts.add(_line());
    provider.setCustomer(_customer());

    provider.isCreatingRental = true;
    // ignore: invalid_use_of_protected_member
    provider.notifyListeners();
    await tester.pump();

    expect(tester.widget<ElevatedButton>(_submit).onPressed, isNull);
    expect(
      find.descendant(
        of: find.byType(MoboBottomActionBar),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'StaggeredDotsWave',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _submit,
        matching: find.text('Creating Rental Order'),
      ),
      findsOneWidget,
    );
  });

  group('editing an existing order', () {
    ProductLine line({int quantity = 1, double price = 10}) => ProductLine(
      id: 11,
      productId: 7,
      name: 'Camera',
      price: price,
      quantity: quantity,
      taxes: const [],
      subtotal: 10,
      tax: 0,
      lineTotal: 10,
    );

    /// An order as [loadFromExistingOrder] leaves it: loaded, and then
    /// measured from.
    Future<CreateRentalProvider> openLoaded(WidgetTester tester) async {
      final provider = await _pump(tester);
      provider.isEditingExistingOrder = true;
      provider.editingOrderName = 'S00042';
      provider.setCustomer(_customer());
      provider.selectedProducts = [line()];
      provider.captureLoadedState();
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();
      return provider;
    }

    testWidgets('says Update Rental, but starts disabled: nothing changed', (
      tester,
    ) async {
      await openLoaded(tester);

      expect(
        find.descendant(of: _submit, matching: find.text('Update Rental')),
        findsOneWidget,
      );
      expect(_enabled(tester), isFalse);
    });

    testWidgets('changing a line enables it', (tester) async {
      final provider = await openLoaded(tester);

      provider.selectedProducts = [line(quantity: 3)];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('changing the customer enables it', (tester) async {
      final provider = await openLoaded(tester);

      provider.setCustomer(Customer(id: 4, name: 'Grace', phone: null));
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('changing the rental period enables it', (tester) async {
      final provider = await openLoaded(tester);

      provider.toDate = provider.toDate.add(const Duration(days: 2));
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('undoing the change disables it again', (tester) async {
      final provider = await openLoaded(tester);
      provider.selectedProducts = [line(quantity: 3)];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();
      expect(_enabled(tester), isTrue);

      provider.selectedProducts = [line()];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('changing the expiration date enables it', (tester) async {
      final provider = await openLoaded(tester);

      provider.setExpirationDate(DateTime(2031));
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('changing the quotation date enables it', (tester) async {
      final provider = await openLoaded(tester);

      provider.setQuotationDate(DateTime(2031));
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('changing the payment terms enables it', (tester) async {
      final provider = await openLoaded(tester);

      provider.setPaymentTerm(PaymentTerm(id: 9, name: 'Immediate'));
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('shows the payment terms the order already has', (
      tester,
    ) async {
      final provider = await _pump(tester);
      provider.isEditingExistingOrder = true;
      provider.setCustomer(_customer());
      provider.selectedProducts = [_loadedLine()];
      // As loadFromExistingOrder leaves it: chosen, but in no list of options.
      provider.selectedPaymentTerm = PaymentTerm(id: 5, name: '30 Days');
      provider.captureLoadedState();
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      expect(find.text('30 Days'), findsOneWidget);
    });

    testWidgets('removing a line from an order that has two enables it', (
      tester,
    ) async {
      final provider = await _pump(tester);
      provider.isEditingExistingOrder = true;
      provider.setCustomer(_customer());
      provider.selectedProducts = [
        line(),
        ProductLine(
          id: 12,
          productId: 8,
          name: 'Tripod',
          price: 5,
          quantity: 1,
          taxes: const [],
          subtotal: 5,
          tax: 0,
          lineTotal: 5,
        ),
      ];
      provider.captureLoadedState();
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();
      expect(_enabled(tester), isFalse);

      provider.editingOrderLineId = 12;
      await provider.cancelEditingLine();
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('a change is not enough once the last product is gone', (
      tester,
    ) async {
      final provider = await openLoaded(tester);

      provider.selectedProducts = [];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('a saved order becomes the new starting point', (tester) async {
      final provider = await openLoaded(tester);
      provider.selectedProducts = [line(quantity: 3)];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();
      expect(_enabled(tester), isTrue);

      provider.captureLoadedState();
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });
  });

  group('leaving an existing order', () {
    test('an order nobody touched has nothing to lose', () {
      final provider = CreateRentalProvider();
      _asLoadedOrder(provider);

      expect(provider.hasUnsavedChanges, isFalse);
    });

    test('a changed order does', () {
      final provider = CreateRentalProvider();
      _asLoadedOrder(provider);

      provider.selectedProducts = [_loadedLine(quantity: 4)];

      expect(provider.hasUnsavedChanges, isTrue);
    });

    test('a staged line removal does', () async {
      final provider = CreateRentalProvider();
      _asLoadedOrder(provider);
      provider.selectedProducts = [
        _loadedLine(),
        ProductLine(
          id: 12,
          productId: 8,
          name: 'Tripod',
          price: 5,
          quantity: 1,
          taxes: const [],
          subtotal: 5,
          tax: 0,
          lineTotal: 5,
        ),
      ];
      provider.captureLoadedState();
      expect(provider.hasUnsavedChanges, isFalse);

      provider.editingOrderLineId = 12;
      await provider.cancelEditingLine();

      expect(provider.hasUnsavedChanges, isTrue);
    });

    test('while the order is still loading there is nothing to lose', () {
      final provider = CreateRentalProvider()
        ..isEditingExistingOrder = true
        ..editingOrderId = 42;

      expect(provider.hasUnsavedChanges, isFalse);
    });

    test('a new order with a customer in it still warns', () {
      final provider = CreateRentalProvider()..setCustomer(_customer());

      expect(provider.hasUnsavedChanges, isTrue);
    });

    test('an empty new order does not', () {
      expect(CreateRentalProvider().hasUnsavedChanges, isFalse);
    });

    testWidgets('going back from an untouched order leaves without asking', (
      tester,
    ) async {
      await _pumpOpened(tester, _asLoadedOrder);
      expect(find.byType(CreateRentalOrder), findsOneWidget);

      await _goBack(tester);

      expect(find.text('Unsaved Changes'), findsNothing);
      expect(find.byType(CreateRentalOrder), findsNothing);
    });

    testWidgets('going back from a changed order asks first', (tester) async {
      final provider = await _pumpOpened(tester, _asLoadedOrder);
      provider.selectedProducts = [_loadedLine(quantity: 4)];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      await _goBack(tester);

      expect(find.text('Unsaved Changes'), findsOneWidget);
      expect(find.byType(CreateRentalOrder), findsOneWidget);
    });

    testWidgets('undoing the change lets it go back without asking again', (
      tester,
    ) async {
      final provider = await _pumpOpened(tester, _asLoadedOrder);
      provider.selectedProducts = [_loadedLine(quantity: 4)];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();
      provider.selectedProducts = [_loadedLine()];
      // ignore: invalid_use_of_protected_member
      provider.notifyListeners();
      await tester.pump();

      await _goBack(tester);

      expect(find.text('Unsaved Changes'), findsNothing);
      expect(find.byType(CreateRentalOrder), findsNothing);
    });
  });
}

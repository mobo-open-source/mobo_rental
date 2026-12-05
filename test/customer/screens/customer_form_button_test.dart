import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobo_rental/features/customer/model/customer.dart';
import 'package:mobo_rental/features/customer/providers/customer_form_provider.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/customer/screens/customer_form_screen.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_bottom_action_bar.dart';
import 'package:provider/provider.dart';

/// A form provider with nothing to fetch, so the screen is ready at once.
class _OfflineFormProvider extends CustomerFormProvider {
  @override
  void reset() {}

  @override
  Future<void> loadDropdownData() async {}

  @override
  Future<void> fetchStates(int countryId) async {}

  bool ocr = false;

  @override
  bool get isOcrLoading => ocr;

  void setOcr(bool value) {
    ocr = value;
    notifyListeners();
  }
}

class _FakeCustomerProvider extends ChangeNotifier implements CustomerProvider {
  bool loading = false;

  @override
  bool get isLoading => loading;

  void setLoading(bool value) {
    loading = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<({_OfflineFormProvider form, _FakeCustomerProvider customers})> _pump(
  WidgetTester tester, {
  Customer? customer,
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final form = _OfflineFormProvider();
  final customers = _FakeCustomerProvider();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<CustomerFormProvider>.value(value: form),
        ChangeNotifierProvider<CustomerProvider>.value(value: customers),
      ],
      child: MaterialApp(
        theme: ThemeData(
          primaryColor: const Color(0xFFC03355),
          splashFactory: NoSplash.splashFactory,
        ),
        home: CustomerFormScreen(
          customer: customer,
          isEditing: customer != null,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (form: form, customers: customers);
}

Finder get _submit => find.descendant(
  of: find.byType(MoboBottomActionBar),
  matching: find.byType(ElevatedButton),
);

bool _enabled(WidgetTester tester) =>
    tester.widget<ElevatedButton>(_submit).onPressed != null;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('Create is pinned in the bottom bar, not in the form', (
    tester,
  ) async {
    await _pump(tester);

    expect(_submit, findsOneWidget);
    expect(find.text('Create Customer'), findsWidgets);
    // Not also a second copy at the end of the scrolling form.
    expect(find.byType(ElevatedButton), findsOneWidget);
  });

  testWidgets('it is disabled until a name is typed', (tester) async {
    await _pump(tester);
    expect(_enabled(tester), isFalse);

    await tester.enterText(find.byType(TextField).first, 'Ada Lovelace');
    await tester.pump();

    expect(_enabled(tester), isTrue);
  });

  testWidgets('clearing the name disables it again', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Ada');
    await tester.pump();
    expect(_enabled(tester), isTrue);

    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  testWidgets('a name of only spaces does not enable it', (tester) async {
    await _pump(tester);

    await tester.enterText(find.byType(TextField).first, '    ');
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  group('editing an existing customer', () {
    Customer grace({String? comment}) => Customer(
      id: 5,
      name: 'Grace Hopper',
      email: 'grace@navy.mil',
      comment: comment,
    );

    Finder field(int index) => find.byType(TextField).at(index);

    testWidgets('says Save Changes, but starts disabled: nothing changed', (
      tester,
    ) async {
      await _pump(tester, customer: grace());

      expect(
        find.descendant(of: _submit, matching: find.text('Save Changes')),
        findsOneWidget,
      );
      expect(_enabled(tester), isFalse);
    });

    testWidgets('changing a field enables it', (tester) async {
      await _pump(tester, customer: grace());

      await tester.enterText(field(1), 'grace@example.com');
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });

    testWidgets('putting the original value back disables it again', (
      tester,
    ) async {
      await _pump(tester, customer: grace());
      await tester.enterText(field(1), 'grace@example.com');
      await tester.pump();
      expect(_enabled(tester), isTrue);

      await tester.enterText(field(1), 'grace@navy.mil');
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('spaces around a value are not a change', (tester) async {
      await _pump(tester, customer: grace());

      await tester.enterText(field(1), '  grace@navy.mil  ');
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('a change is not enough while the required name is empty', (
      tester,
    ) async {
      await _pump(tester, customer: grace());

      await tester.enterText(field(0), '');
      await tester.pump();

      expect(_enabled(tester), isFalse);
    });

    testWidgets('renaming enables it, and an emptied name then disables it', (
      tester,
    ) async {
      await _pump(tester, customer: grace());

      await tester.enterText(field(0), 'Grace M. Hopper');
      await tester.pump();
      expect(_enabled(tester), isTrue);

      await tester.enterText(field(0), '   ');
      await tester.pump();
      expect(_enabled(tester), isFalse);
    });

    testWidgets('notes stored as HTML do not count as an edit on open', (
      tester,
    ) async {
      // The form shows the notes with the markup stripped; the baseline must
      // be that same text, or this customer would open already "changed".
      await _pump(tester, customer: grace(comment: '<p>Prefers email</p>'));

      expect(_enabled(tester), isFalse);
    });

    testWidgets('a new customer still needs only a name', (tester) async {
      await _pump(tester);
      expect(_enabled(tester), isFalse);

      await tester.enterText(field(0), 'Ada');
      await tester.pump();

      expect(_enabled(tester), isTrue);
    });
  });

  testWidgets('it is blocked while the customer is saving', (tester) async {
    final p = await _pump(tester, customer: Customer(id: 5, name: 'Grace'));
    await tester.enterText(find.byType(TextField).first, 'Grace Hopper');
    await tester.pump();
    expect(_enabled(tester), isTrue);

    p.customers.setLoading(true);
    await tester.pump();

    expect(_enabled(tester), isFalse);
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
      find.descendant(of: _submit, matching: find.text('Saving Customer')),
      findsOneWidget,
    );
  });

  testWidgets('it is blocked while a business card is being scanned', (
    tester,
  ) async {
    final p = await _pump(tester, customer: Customer(id: 5, name: 'Grace'));
    await tester.enterText(find.byType(TextField).first, 'Grace Hopper');
    await tester.pump();
    expect(_enabled(tester), isTrue);

    p.form.setOcr(true);
    await tester.pump();

    expect(_enabled(tester), isFalse);
  });

  testWidgets('every field stays mounted however far the form is scrolled, '
      'so validation reaches all of them', (tester) async {
    await _pump(tester);
    final fieldsAtTop = find.byType(FormField<String>).evaluate().length;

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -4000));
    await tester.pumpAndSettle();

    expect(
      find.byType(FormField<String>, skipOffstage: false).evaluate().length,
      greaterThanOrEqualTo(fieldsAtTop),
    );
    // Scrolled well clear of the Name field, yet it is still mounted — which
    // is what lets Form.validate() reach it from the pinned button.
    expect(find.text('Name').hitTestable(), findsNothing);
    expect(find.text('Name', skipOffstage: false), findsWidgets);
    expect(find.text('Internal Notes', skipOffstage: false), findsOneWidget);
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/services/connectivity_service.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/rental_orders/models/quote_model.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/widgets/quoute_builder_widget.dart';
import 'package:mobo_rental/features/rental_orders/widgets/signature_tab.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:signature/signature.dart';

import '../../helpers/fake_odoo_server.dart';

/// A 1x1 PNG, as the base64 Odoo hands back for a saved signature.
const _pixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==';

RentalOrderItem _order({
  int id = 1,
  bool? isQuoteAvailable,
  String signedBy = '',
  String signedOn = '',
  String signatureBytes = '',
}) => RentalOrderItem(
  currencyName: 'USD',
  customerId: 1,
  customer: 'Abigail Peterson',
  customerAddress: '',
  street: '',
  street2: '',
  city: '',
  state: '',
  zip: '',
  country: '',
  code: 'S00091',
  amount: 0,
  status: '',
  startDate: '',
  endDate: '',
  id: id,
  orderLine: const [],
  isQuoteAvailable: isQuoteAvailable,
  salesperson: '',
  salesTeam: '',
  onlineSignature: false,
  onlinePayment: false,
  reference: '',
  tagIds: const [],
  fiscalPosition: '',
  incoterm: '',
  warehouse: '',
  deliveryDate: '',
  sourceDocument: '',
  opportunity: '',
  campaign: '',
  source: '',
  medium: '',
  signedBy: signedBy,
  signedOn: signedOn,
  signatureBytes: signatureBytes,
  deliveryCount: 0,
  invoiceCount: 0,
);

void main() {
  group('Quote Builder tab', () {
    testWidgets('offers Headers only — no Footers or Product Document', (
      tester,
    ) async {
      final provider = RentalOrderProvider()
        ..quoteBuilderData = (QuoteBuilderData()
          ..headers = [QuoteDocument(id: 1, name: 'Header A')]
          ..footers = [QuoteDocument(id: 2, name: 'Footer A')]
          ..lines = [
            QuoteLine(
              lineId: 3,
              productName: 'Bike',
              files: [QuoteDocument(id: 4, name: 'Spec.pdf')],
            ),
          ]);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: quoteBuilderContainer(
                order: _order(isQuoteAvailable: true),
                height: 800,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Headers'), findsOneWidget);
      expect(find.text('Header A'), findsOneWidget);

      expect(find.text('Footers'), findsNothing);
      expect(find.text('Footer A'), findsNothing);
      expect(find.text('Product Document'), findsNothing);
      expect(find.text('Spec.pdf'), findsNothing);
      // Nothing is left over to say a removed section is empty.
      expect(find.text('No document Available'), findsNothing);
    });
  });

  group('Signature tab across a tab switch', () {
    Future<void> pumpTabs(
      WidgetTester tester, {
      String signatureBytes = '',
    }) async {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: RentalOrderProvider(),
          child: MaterialApp(
            // Tapping a tab starts an ink splash, and the Android one loads a
            // shader the test engine cannot always decode; ink is not what is
            // under test here.
            theme: ThemeData(splashFactory: NoSplash.splashFactory),
            home: DefaultTabController(
              length: 2,
              child: Scaffold(
                appBar: AppBar(
                  bottom: const TabBar(
                    tabs: [
                      Tab(text: 'Other'),
                      Tab(text: 'Sig'),
                    ],
                  ),
                ),
                body: TabBarView(
                  children: [
                    const Text('other tab body'),
                    SignatureTab(
                      orderID: 1,
                      existingSignedBy: '',
                      existingSignedOn: '',
                      signatureBytes: signatureBytes,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Sig'));
      await tester.pumpAndSettle();
    }

    Future<void> awayAndBack(WidgetTester tester) async {
      await tester.tap(find.text('Other'));
      await tester.pumpAndSettle();
      expect(find.text('other tab body'), findsOneWidget);
      await tester.tap(find.text('Sig'));
      await tester.pumpAndSettle();
    }

    testWidgets('keeps a typed name', (tester) async {
      await pumpTabs(tester);

      await tester.enterText(find.byType(TextFormField), 'Jane Doe');
      // A focused field keeps its page alive on its own; the case that loses
      // the name is the keyboard having been dismissed first.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await awayAndBack(tester);

      expect(find.text('Jane Doe'), findsOneWidget);
    });

    testWidgets('lets go of the name field when anything else is tapped', (
      tester,
    ) async {
      await pumpTabs(tester);
      final field = find.byType(TextFormField);

      await tester.tap(field);
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
        reason: 'tapping the field focuses it',
      );

      // The signature preview is a plain container now (drawing happens in a
      // dialog), so tapping it is the same as tapping any other non-field area.
      await tester.tap(find.text('Not signed yet'));
      await tester.pump();

      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
    });

    testWidgets('keeps a cleared signature cleared', (tester) async {
      await pumpTabs(tester, signatureBytes: _pixelPng);
      expect(find.byType(Image), findsOneWidget, reason: 'the saved signature');

      await tester.tap(find.text('Clear'));
      await tester.pump();
      expect(find.byType(Image), findsNothing);

      await awayAndBack(tester);

      expect(
        find.byType(Image),
        findsNothing,
        reason: 'coming back must not resurrect what was cleared',
      );
    });
  });

  group('Saving a signature', () {
    late FakeOdooServer odoo;
    late ConnectivityService realConnectivity;

    setUp(() async {
      // flutter_test answers every HTTP request with a 400 unless told not to.
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      mockSecureStorage();
      realConnectivity = ConnectivityService.instance;
      ConnectivityService.instance = FakeConnectivity();
      OdooSessionManager.resetForTesting();
      odoo = FakeOdooServer();
      await odoo.start();
    });

    tearDown(() async {
      OdooSessionManager.resetForTesting();
      ConnectivityService.instance = realConnectivity;
      await odoo.stop();
    });

    testWidgets('records it on the loaded order, so a rebuilt tab shows it', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          // saveSignature reports through a snackbar, which needs a Scaffold.
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      final provider = RentalOrderProvider()..selectedOrder = _order(id: 5);
      final bytes = Uint8List.fromList([1, 2, 3]);

      await tester.runAsync(() async {
        await OdooSessionManager.authenticate(
          serverUrl: odoo.url,
          database: 'demo',
          username: 'admin',
          password: 'x',
        );
        await provider.saveSignature(
          context,
          5,
          bytes,
          'Jane Doe',
          DateTime(2026, 10, 13, 9, 30),
        );
      });

      expect(odoo.kwModels, contains('sale.order'), reason: 'it was written');
      final order = provider.selectedOrder!;
      expect(order.signedBy, 'Jane Doe');
      expect(order.signedOn, '2026-10-13 09:30:00');
      expect(order.signatureBytes, base64Encode(bytes));

      // dart:io leaves idle timers on its keep-alive connections.
      await tester.pump(const Duration(minutes: 2));
    });
  });
}

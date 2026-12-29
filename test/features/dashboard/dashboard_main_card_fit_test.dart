import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/dashboard/widgets/dashboard_main_cards.dart';

/// A dashboard card in the cell it got on a Mi A3: 109.4px of height inside
/// its padding, where the old card ran 3.6px over.
Widget _card({double textScale = 1.0}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: Center(
        child: SizedBox(
          width: 164,
          height: 137.4,
          child: Builder(
            builder: (context) => dashBordMainCard(
              title: 'Pickups Today',
              amount: '128',
              subtitle: 'Orders waiting to be picked up by customers',
              icon: const Icon(Icons.local_shipping, size: 18),
              bgColor: Colors.blue,
              ontap: () {},
              ctx: context,
              isdark: false,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a card fits a small phone\'s grid cell', (tester) async {
    await tester.pumpWidget(_card());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a card fits with large system text', (tester) async {
    await tester.pumpWidget(_card(textScale: 1.3));
    expect(tester.takeException(), isNull);
  });
}

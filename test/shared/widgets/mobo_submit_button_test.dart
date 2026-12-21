import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_submit_button.dart';

const _brand = Color(0xFFC03355);

Widget _app(Widget button, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: ThemeData(
      brightness: brightness,
      primaryColor: _brand,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _brand,
        brightness: brightness,
      ).copyWith(secondary: const Color(0xFFF7F7F7)),
      splashFactory: NoSplash.splashFactory,
    ),
    home: Scaffold(
      body: Align(alignment: Alignment.bottomCenter, child: button),
    ),
  );
}

Finder get _dots => find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'StaggeredDotsWave',
);

/// The button's resolved background in its current state.
Color? _background(WidgetTester tester) {
  final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
  final states = button.onPressed == null
      ? {WidgetState.disabled}
      : <WidgetState>{};
  return button.style!.backgroundColor!.resolve(states);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('shows the icon beside the label, on the brand colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(MoboSubmitButton(label: 'Create Rental', onPressed: () {})),
    );

    expect(find.byType(HugeIcon), findsOneWidget);
    expect(find.text('Create Rental'), findsOneWidget);
    expect(_background(tester), _brand);
    // Brand-coloured, with the label in the light "on brand" colour.
    expect(
      tester.widget<Text>(find.text('Create Rental')).style!.color,
      const Color(0xFFF7F7F7),
    );
  });

  testWidgets('is full width and 48pt tall', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(MoboSubmitButton(label: 'Create Rental', onPressed: () {})),
    );

    final size = tester.getSize(find.byType(ElevatedButton));
    expect(size.width, tester.getSize(find.byType(Scaffold)).width);
    expect(size.height, 48);
  });

  testWidgets('goes grey, not faded brand, when it cannot be pressed', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const MoboSubmitButton(label: 'Create Rental', onPressed: null)),
    );

    expect(_background(tester), Colors.grey[400]);
  });

  testWidgets('goes a darker grey in dark mode', (tester) async {
    await tester.pumpWidget(
      _app(
        const MoboSubmitButton(label: 'Create Rental', onPressed: null),
        brightness: Brightness.dark,
      ),
    );

    expect(_background(tester), Colors.grey[700]);
  });

  testWidgets('a tap runs the handler', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(MoboSubmitButton(label: 'Create Rental', onPressed: () => taps++)),
    );

    await tester.tap(find.byType(ElevatedButton));

    expect(taps, 1);
  });

  testWidgets('a null handler ignores taps', (tester) async {
    await tester.pumpWidget(
      _app(const MoboSubmitButton(label: 'Create Rental', onPressed: null)),
    );

    await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);

    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled,
      isFalse,
    );
  });

  group('while saving', () {
    Future<int> pumpSaving(WidgetTester tester, {String? loadingLabel}) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          MoboSubmitButton(
            label: 'Create Rental',
            loadingLabel: loadingLabel,
            isLoading: true,
            onPressed: () => taps++,
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
      return taps;
    }

    testWidgets('swaps the label for the progress message and shows the dots', (
      tester,
    ) async {
      await pumpSaving(tester, loadingLabel: 'Creating Rental Order');

      expect(find.text('Creating Rental Order'), findsOneWidget);
      expect(find.text('Create Rental'), findsNothing);
      expect(_dots, findsOneWidget);
      // The dots take the icon's place rather than sitting beside it.
      expect(find.byType(HugeIcon), findsNothing);
    });

    testWidgets('keeps the label when no progress message is given', (
      tester,
    ) async {
      await pumpSaving(tester);

      expect(find.text('Create Rental'), findsOneWidget);
      expect(_dots, findsOneWidget);
    });

    testWidgets('blocks a second tap', (tester) async {
      expect(await pumpSaving(tester), 0);
    });

    testWidgets('stays on the brand colour rather than going grey', (
      tester,
    ) async {
      await pumpSaving(tester);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(button.onPressed, isNull);
      expect(
        button.style!.backgroundColor!.resolve({WidgetState.disabled}),
        _brand,
      );
    });
  });
}

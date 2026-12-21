import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/features/products/provider/currency_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/products/screen/product_detail_screen.dart';
import 'package:mobo_rental/shared/widgets/loaders/detail_skeleton.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// With empty preferences there is no Odoo session, so the screen's fetches
/// fail fast — the screen then falls back to the product it was opened with.
Future<void> _open(WidgetTester tester, {ThemeData? theme}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider(create: (_) => CurrencyProvider()),
      ],
      child: MaterialApp(
        theme: theme ?? ThemeData(splashFactory: NoSplash.splashFactory),
        home: const ProductDetailsScreen(
          product: {'id': 1, 'name': 'Tripod', 'list_price': 10.0},
        ),
      ),
    ),
  );
}

/// The page's single skeleton, and how many card blocks it is made of.
int _skeletonCards(WidgetTester tester) =>
    tester.widget<DetailSkeleton>(find.byType(DetailSkeleton)).cards.length;

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the page is one skeleton of card blocks, with nothing real inside', (
    tester,
  ) async {
    await _open(tester);

    // The screen is on show at once — no whole-screen loader.
    expect(find.text('Product Details'), findsOneWidget);
    expect(find.byType(LoadingAnimationWidget), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // The header plus Pricing, Rental Pricing, Rental Performance, Rental
    // Status and Inventory: six cards, six blocks.
    expect(find.byType(DetailSkeleton), findsOneWidget);
    expect(_skeletonCards(tester), 6);

    // A card is a block, not a real card with bars in it: no titles or rows.
    for (final title in [
      'Pricing Information',
      'Rental Pricing',
      'Rental Performance',
      'Rental Status',
      'Inventory Information',
      'Sale Price',
    ]) {
      expect(find.text(title), findsNothing, reason: title);
    }

    // Let the failed fetches finish so no timers are left pending.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('menu actions stay inert until the product has loaded', (
    tester,
  ) async {
    await _open(tester);

    final menu = tester.widget<PopupMenuButton<String>>(
      find.byType(PopupMenuButton<String>),
    );
    expect(menu.enabled, isFalse);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();

    final loaded = tester.widget<PopupMenuButton<String>>(
      find.byType(PopupMenuButton<String>),
    );
    expect(loaded.enabled, isTrue);
  });

  testWidgets('the skeleton gives way to the real cards once loaded', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(DetailSkeleton), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    // The skeleton cross-fades out over 300ms.
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(DetailSkeleton), findsNothing);
    expect(find.text('Tripod'), findsWidgets);
    expect(find.text('Sale Price'), findsWidgets);
  });

  testWidgets('blocks build in dark mode without overflow', (tester) async {
    await _open(tester, theme: ThemeData.dark());

    expect(find.byType(DetailSkeleton), findsOneWidget);
    expect(_skeletonCards(tester), 6);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 5));
  });
}

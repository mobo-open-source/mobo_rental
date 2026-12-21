import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/customer/screens/customer_detail_screen.dart';
import 'package:mobo_rental/shared/widgets/loaders/detail_skeleton.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// With empty preferences there is no Odoo session, so the screen's fetches
/// fail fast — the screen then falls back to the customer it was opened with.
Future<void> _open(WidgetTester tester, {ThemeData? theme}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => CustomerProvider(),
      child: MaterialApp(
        theme: theme ?? ThemeData(splashFactory: NoSplash.splashFactory),
        home: CustomerDetailsScreen(
          customer: {'id': 1, 'name': 'Asha Menon', 'active': true},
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

    // The screen body is already mounted — no whole-screen loader.
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.byType(LoadingAnimationWidget), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // Header, statistics and three info tiles: five cards, five blocks.
    expect(find.byType(DetailSkeleton), findsOneWidget);
    expect(_skeletonCards(tester), 5);

    // A card is a block, not a real card with bars in it: no titles.
    for (final title in [
      'Customer Statistics',
      'Contact Information',
      'Business Information',
      'Additional Information',
    ]) {
      expect(find.text(title), findsNothing, reason: title);
    }

    // Let the failed fetches finish so no timers are left pending.
    await tester.pump(const Duration(seconds: 5));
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
    // The real info tiles took their place.
    expect(find.byType(ExpansionTile), findsWidgets);
  });

  testWidgets('blocks build in dark mode without overflow', (tester) async {
    await _open(tester, theme: ThemeData.dark());

    expect(find.byType(DetailSkeleton), findsOneWidget);
    expect(_skeletonCards(tester), 5);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 5));
  });
}

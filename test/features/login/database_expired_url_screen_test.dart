import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/Core/utils/database_expiry.dart';
import 'package:mobo_rental/features/login/pages/login_layout.dart';
import 'package:mobo_rental/features/login/pages/server_setup_screen.dart';
import 'package:mobo_rental/features/login/providers/login_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A [LoginProvider] with no network behind its database list.
class _OfflineLoginProvider extends LoginProvider {
  int fetches = 0;

  @override
  Future<void> fetchDatabaseList() async {
    fetches++;
    // What the real load does first — and what would wipe a message that was
    // only mirrored from [errorMessage].
    errorMessage = null;
    notifyListeners();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LoginErrorDisplay', () {
    // flutter_test does not load the app's fonts, so lines break and measure
    // differently than on a device (a two-line message is taller than 40 here,
    // and is not on a phone). What matters is that the row stays at its
    // minimum for short text and grows, rather than overflows, for long text.
    Future<double> rowHeight(
      WidgetTester tester, {
      required String? error,
      double width = 280,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [LoginErrorDisplay(error: error)],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getSize(find.byType(LoginErrorDisplay)).height;
    }

    testWidgets('stays at its minimum height with no error', (tester) async {
      expect(await rowHeight(tester, error: null), 40);
    });

    testWidgets('stays at its minimum height for a short message', (
      tester,
    ) async {
      expect(await rowHeight(tester, error: 'Database is required'), 40);
      expect(tester.takeException(), isNull);
    });

    testWidgets('grows for the expiry message at 280 px, without overflowing', (
      tester,
    ) async {
      final height = await rowHeight(
        tester,
        error: DatabaseExpiredException.message,
      );

      expect(height, greaterThan(40));
      expect(tester.takeException(), isNull);
      expect(find.text(DatabaseExpiredException.message), findsOneWidget);
      // Grown to fit the text and its 8 px bottom padding, not clipped.
      final textHeight = tester
          .getSize(find.text(DatabaseExpiredException.message))
          .height;
      expect(height, textHeight + 8);
    });
  });

  group('ServerSetupScreen notice', () {
    final message = DatabaseExpiredException.message;

    Future<_OfflineLoginProvider> pumpScreen(
      WidgetTester tester, {
      String? initialError,
      String? initialUrl,
      String? initialDatabase,
    }) async {
      final provider = _OfflineLoginProvider()
        ..urlCheck = true
        ..dropdownItems = ['demo', 'other'];
      if (initialUrl == null) {
        provider.urlController.text = 'demo.example.com';
        provider.database = 'demo';
      }

      await tester.pumpWidget(
        MaterialApp(
          home: ServerSetupScreen(
            provider: provider,
            initialError: initialError,
            initialUrl: initialUrl,
            initialDatabase: initialDatabase,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return provider;
    }

    testWidgets('shows initialError on arrival', (tester) async {
      await pumpScreen(tester, initialError: message);

      expect(find.text(message), findsOneWidget);
    });

    testWidgets('shows nothing when there is no initialError', (tester) async {
      await pumpScreen(tester);

      expect(find.text(message), findsNothing);
    });

    testWidgets('keeps it through the automatic database list load', (
      tester,
    ) async {
      // The last-used server is restored and its database list starts loading
      // by itself — which clears the provider's errorMessage.
      final provider = await pumpScreen(
        tester,
        initialError: message,
        initialUrl: 'https://demo.example.com',
        initialDatabase: 'demo',
      );

      expect(provider.fetches, 1, reason: 'the list did load');
      expect(provider.errorMessage, isNull);
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('a provider error takes precedence over the notice', (
      tester,
    ) async {
      final provider = await pumpScreen(tester, initialError: message);

      provider.errorMessage = 'No databases found on this server.';
      provider.notifyListeners();
      await tester.pumpAndSettle();

      expect(find.text('No databases found on this server.'), findsOneWidget);
      expect(find.text(message), findsNothing);
    });

    testWidgets('drops it when the server URL is edited', (tester) async {
      await pumpScreen(tester, initialError: message);
      expect(find.text(message), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'other.example.com');
      await tester.pumpAndSettle();

      expect(find.text(message), findsNothing);
    });

    testWidgets('drops it when the protocol is changed', (tester) async {
      await pumpScreen(tester, initialError: message);

      await tester.tap(find.text('https://'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('http://'));
      await tester.pumpAndSettle();

      expect(find.text(message), findsNothing);
    });

    testWidgets('drops it when the database is changed', (tester) async {
      await pumpScreen(tester, initialError: message);

      await tester.tap(find.text('demo'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('other'));
      await tester.pumpAndSettle();

      expect(find.text(message), findsNothing);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/login/pages/server_setup_screen.dart';
import 'package:mobo_rental/features/login/providers/login_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A [LoginProvider] with no network behind its database list.
///
/// Unlike the real load, [fetchDatabaseList] leaves [errorMessage] alone, so an
/// error can only go away because the screen cleared it — never because a fetch
/// happened to run.
class _CountingLoginProvider extends LoginProvider {
  int fetches = 0;

  @override
  Future<void> fetchDatabaseList() async {
    fetches++;
  }

  void showError(String message) {
    errorMessage = message;
    notifyListeners();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const error = 'Unable to connect to server.';

  Future<_CountingLoginProvider> pumpScreen(WidgetTester tester) async {
    final provider = _CountingLoginProvider();
    await tester.pumpWidget(
      MaterialApp(home: ServerSetupScreen(provider: provider)),
    );
    await tester.pumpAndSettle();
    return provider;
  }

  Finder urlField() => find.byType(TextFormField).first;

  Future<void> pumpMs(WidgetTester tester, int milliseconds) =>
      tester.pump(Duration(milliseconds: milliseconds));

  group('error line while typing', () {
    testWidgets('clears the provider error and stays gone across keystrokes', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);

      provider.showError(error);
      await pumpMs(tester, 16);
      await pumpMs(tester, 400);
      expect(find.text(error), findsOneWidget);

      await tester.enterText(urlField(), 'd');
      // Past LoginErrorDisplay's 320 ms fade, a frame at a time.
      for (var i = 0; i < 10; i++) {
        await pumpMs(tester, 50);
      }
      expect(find.text(error), findsNothing);
      expect(
        provider.errorMessage,
        isNull,
        reason: 'the source of truth, not only the screen\'s copy',
      );

      await tester.enterText(urlField(), 'de');
      for (var i = 0; i < 10; i++) {
        await pumpMs(tester, 50);
      }
      expect(find.text(error), findsNothing);
      expect(provider.errorMessage, isNull);
    });

    testWidgets('does not flicker back in on the frames after a keystroke', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);
      provider.showError(error);
      await pumpMs(tester, 16);
      await pumpMs(tester, 400);

      await tester.enterText(urlField(), 'd');
      // Let the fade-out finish, then watch for it coming back.
      await pumpMs(tester, 400);
      for (var i = 0; i < 5; i++) {
        await pumpMs(tester, 16);
        expect(find.text(error), findsNothing, reason: 'frame $i');
      }
    });
  });

  group('database list fetch', () {
    testWidgets('waits until the URL has been left alone for 1 second', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);

      await tester.enterText(urlField(), 'demo.example.com');
      expect(provider.fetches, 0, reason: 'not on the keystroke');

      await pumpMs(tester, 999);
      expect(provider.fetches, 0, reason: 'not before the second is up');

      await pumpMs(tester, 1);
      expect(provider.fetches, 1);

      await pumpMs(tester, 5000);
      expect(provider.fetches, 1, reason: 'once, not repeatedly');
    });

    testWidgets('typing again restarts the wait', (tester) async {
      final provider = await pumpScreen(tester);

      await tester.enterText(urlField(), 'demo.example.co');
      await pumpMs(tester, 600);
      await tester.enterText(urlField(), 'demo.example.com');

      await pumpMs(tester, 600);
      expect(
        provider.fetches,
        0,
        reason: '1.2 s after the first keystroke, 0.6 s after the last',
      );

      await pumpMs(tester, 399);
      expect(provider.fetches, 0);

      await pumpMs(tester, 1);
      expect(provider.fetches, 1, reason: 'one fetch, for the final text');
    });

    testWidgets('does not fetch for an empty URL', (tester) async {
      final provider = await pumpScreen(tester);

      await tester.enterText(urlField(), 'demo.example.com');
      await pumpMs(tester, 500);
      await tester.enterText(urlField(), '');
      await pumpMs(tester, 3000);

      expect(provider.fetches, 0);
    });

    testWidgets('does not fetch for a URL that fails validation', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);

      await tester.enterText(urlField(), 'not a url');
      await pumpMs(tester, 3000);

      expect(provider.fetches, 0);
    });

    testWidgets('a pasted URL with a protocol is fetched once, after 1 second', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);

      await tester.enterText(urlField(), 'https://demo.example.com');
      expect(
        provider.urlController.text,
        'demo.example.com',
        reason: 'the protocol moves to the selector',
      );
      expect(provider.fetches, 0, reason: 'paste handling must not fetch');

      await pumpMs(tester, 999);
      expect(provider.fetches, 0);

      await pumpMs(tester, 1);
      expect(provider.fetches, 1);

      await pumpMs(tester, 5000);
      expect(provider.fetches, 1, reason: 'no second fetch from the same paste');
    });

    testWidgets('changing the protocol is fetched once, after 1 second', (
      tester,
    ) async {
      final provider = await pumpScreen(tester);
      await tester.enterText(urlField(), 'demo.example.com');
      await pumpMs(tester, 1000);
      expect(provider.fetches, 1);

      await tester.tap(find.text('https://'));
      await pumpMs(tester, 300);
      await tester.pumpAndSettle();
      await tester.tap(find.text('http://'));
      await tester.pump();

      expect(provider.selectedProtocol, 'http://');
      expect(provider.fetches, 1, reason: 'not on the tap');

      // Well past the old 300 ms, short of the full second.
      await pumpMs(tester, 900);
      expect(provider.fetches, 1);

      await pumpMs(tester, 200);
      expect(provider.fetches, 2);

      await pumpMs(tester, 5000);
      expect(provider.fetches, 2);
    });

    testWidgets('leaving the screen cancels a pending fetch', (tester) async {
      final provider = await pumpScreen(tester);

      await tester.enterText(urlField(), 'demo.example.com');
      await pumpMs(tester, 500);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await pumpMs(tester, 3000);

      expect(provider.fetches, 0);
      expect(tester.takeException(), isNull);
    });
  });
}
